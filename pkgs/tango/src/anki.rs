//! AnkiConnect client with an offline queue: cards made while Anki is closed
//! are stored and sent later.

use crate::config::{AnkiConfig, CardConfig};
use crate::db::{today, Db};
use crate::lookup::Entry;
use anyhow::{anyhow, bail, Context, Result};
use rusqlite::params;
use serde_json::{json, Value};
use std::time::Duration;

#[derive(Debug)]
pub enum Failure {
    /// Couldn't reach Anki at all: worth retrying.
    Offline(String),
    /// Anki answered and said no.
    Rejected(String),
}

impl std::fmt::Display for Failure {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Failure::Offline(e) => write!(f, "can't reach AnkiConnect (is Anki open?): {e}"),
            Failure::Rejected(e) => write!(f, "Anki refused: {e}"),
        }
    }
}

impl std::error::Error for Failure {}

pub fn invoke(url: &str, action: &str, params: Value) -> Result<Value, Failure> {
    let agent = ureq::AgentBuilder::new().timeout_connect(Duration::from_millis(700)).timeout(Duration::from_secs(8)).build();
    let mut body = json!({"action": action, "version": 6});
    if !params.is_null() {
        body["params"] = params;
    }
    let reply: Value = agent
        .post(url)
        .send_json(body)
        .map_err(|e| Failure::Offline(e.to_string()))?
        .into_json()
        .map_err(|e| Failure::Offline(e.to_string()))?;
    match reply.get("error") {
        Some(Value::Null) | None => Ok(reply.get("result").cloned().unwrap_or(Value::Null)),
        Some(e) => Err(Failure::Rejected(e.as_str().map(String::from).unwrap_or_else(|| e.to_string()))),
    }
}

fn escape(s: &str) -> String {
    s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('\n', "<br>")
}

/// Single pass, so braces inside dictionary text are never re-expanded.
fn render(template: &str, vars: &[(&str, String)]) -> String {
    let mut out = String::new();
    let mut rest = template;
    while let Some(i) = rest.find('{') {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        match vars.iter().find(|(k, _)| rest[1..].starts_with(k) && rest[1 + k.len()..].starts_with('}')) {
            Some((k, v)) => {
                out.push_str(v);
                rest = &rest[k.len() + 2..];
            }
            None => {
                out.push('{');
                rest = &rest[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

pub fn build_note(card: &CardConfig, language: &str, entry: &Entry, sentence: &str) -> Value {
    let definition =
        entry.senses.iter().map(|(d, g)| format!("<div><small>{}</small><br>{}</div>", escape(d), escape(g))).collect::<String>();
    let dicts: Vec<&str> = entry.senses.iter().map(|(d, _)| d.as_str()).collect();
    let vars = [
        ("term", escape(&entry.term)),
        ("reading", escape(&entry.reading)),
        ("definition", definition),
        ("sentence", escape(sentence)),
        ("dictionary", escape(&dicts.join(", "))),
        ("language", escape(language)),
        ("pronunciation", escape(&entry.notes.join(", "))),
        ("frequency", entry.frequency.map(|f| format!("{f}")).unwrap_or_default()),
    ];
    let fields: serde_json::Map<String, Value> =
        card.fields.iter().map(|(name, t)| (name.clone(), Value::String(render(t, &vars)))).collect();
    json!({
        "deckName": card.deck,
        "modelName": card.model,
        "fields": fields,
        "tags": card.tags,
        "options": {"allowDuplicate": false, "duplicateScope": "deck"}
    })
}

fn send(url: &str, note: &Value) -> Result<(), Failure> {
    let deck = note.get("deckName").cloned().unwrap_or(Value::Null);
    // createDeck is a no-op for existing decks.
    invoke(url, "createDeck", json!({"deck": deck}))?;
    invoke(url, "addNote", json!({"note": note}))?;
    Ok(())
}

#[derive(Debug, PartialEq, Eq)]
pub enum Outcome {
    Added,
    Queued,
}

pub fn mine(db: &Db, cfg: &AnkiConfig, language: &str, entry: &Entry, sentence: &str) -> Result<Outcome> {
    let note = build_note(cfg.card_for(language), language, entry, sentence);
    let (sent, error) = match send(&cfg.url, &note) {
        Ok(()) => (true, String::new()),
        Err(Failure::Offline(e)) => (false, e),
        Err(e @ Failure::Rejected(_)) => return Err(anyhow!(e)),
    };
    if !sent {
        let waiting: i64 = db.conn.query_row(
            "SELECT COUNT(*) FROM cards WHERE sent=0 AND lang=?1 AND term=?2",
            params![language, entry.term],
            |r| r.get(0),
        )?;
        if waiting > 0 {
            bail!("{} is already waiting in the queue", entry.term);
        }
    }
    db.conn.execute(
        "INSERT INTO cards(lang,term,day,note,sent,error) VALUES(?1,?2,?3,?4,?5,?6)",
        params![language, entry.term, today().to_string(), note.to_string(), sent, error],
    )?;
    Ok(if sent { Outcome::Added } else { Outcome::Queued })
}

pub fn queued(db: &Db) -> Result<usize> {
    Ok(db.conn.query_row("SELECT COUNT(*) FROM cards WHERE sent=0", [], |r| r.get::<_, i64>(0))? as usize)
}

/// Sends queued cards. Returns (sent, rejected with reasons).
pub fn flush(db: &Db, url: &str) -> Result<(usize, Vec<String>)> {
    let pending: Vec<(i64, String, String)> = {
        let mut st = db.conn.prepare("SELECT id,term,note FROM cards WHERE sent=0 ORDER BY id")?;
        let r = st.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
        r.collect::<rusqlite::Result<_>>()?
    };
    let (mut ok, mut bad) = (0, Vec::new());
    for (id, term, note) in pending {
        let note: Value = serde_json::from_str(&note).context("corrupt queued card")?;
        match send(url, &note) {
            Ok(()) => {
                db.conn.execute("UPDATE cards SET sent=1, error='' WHERE id=?1", [id])?;
                ok += 1;
            }
            Err(e @ Failure::Offline(_)) => return Err(anyhow!(e)),
            Err(Failure::Rejected(e)) if e.contains("duplicate") => {
                db.conn.execute("DELETE FROM cards WHERE id=?1", [id])?;
                bad.push(format!("{term}: already in Anki, dropped"));
            }
            Err(Failure::Rejected(e)) => {
                db.conn.execute("UPDATE cards SET error=?2 WHERE id=?1", params![id, e])?;
                bad.push(format!("{term}: {e}"));
            }
        }
    }
    Ok((ok, bad))
}

/// Drops cards still waiting to be sent.
pub fn clear_queue(db: &Db) -> Result<usize> {
    Ok(db.conn.execute("DELETE FROM cards WHERE sent=0", [])?)
}

#[derive(Debug, Clone, Default)]
pub struct ReviewStats {
    pub today: i64,
    pub due: usize,
    /// (day, reviews), newest first.
    pub history: Vec<(String, i64)>,
}

pub fn review_stats(url: &str) -> Result<ReviewStats, Failure> {
    let today = invoke(url, "getNumCardsReviewedToday", Value::Null)?.as_i64().unwrap_or(0);
    let due = invoke(url, "findCards", json!({"query": "is:due"}))?.as_array().map_or(0, Vec::len);
    let history = invoke(url, "getNumCardsReviewedByDay", Value::Null)?
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|p| Some((p.get(0)?.as_str()?.to_string(), p.get(1)?.as_i64()?)))
        .take(14)
        .collect();
    Ok(ReviewStats { today, due, history })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn templates_do_not_recurse() {
        let vars = [("term", "{reading}".to_string()), ("reading", "x".to_string())];
        assert_eq!(render("{term}/{reading}/{nope}/{", &vars), "{reading}/x/{nope}/{");
    }
}
