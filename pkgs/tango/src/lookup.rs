use crate::db::Db;
use crate::lang::{self, Expander};
use anyhow::Result;
use rusqlite::{params, OptionalExtension};
use std::collections::HashMap;

#[derive(Debug, Clone)]
pub struct Entry {
    pub term: String,
    pub reading: String,
    /// (dictionary title, glossary text)
    pub senses: Vec<(String, String)>,
    pub frequency: Option<f64>,
    /// Pitch accent or IPA from metadata dictionaries.
    pub notes: Vec<String>,
    /// What part of the query this entry matched, and how.
    pub matched: usize,
    pub inflected_from: Option<String>,
    pub exact: bool,
    score: f64,
}

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
pub struct Kanji {
    pub ch: String,
    pub onyomi: String,
    pub kunyomi: String,
    pub meanings: String,
}

struct Row {
    term: String,
    reading: String,
    rules: String,
    score: f64,
    gloss: String,
    base: String,
    dict: String,
    key: String,
}

fn rows(db: &Db, lang: &str, cond: &str, a: &str, b: &str, limit: usize) -> Result<Vec<Row>> {
    let sql = format!(
        "SELECT t.term,t.reading,t.rules,t.score,t.gloss,t.base,d.title,t.key
         FROM terms t CROSS JOIN dictionaries d ON d.id=t.dict
         WHERE d.lang=?1 AND ({cond}) ORDER BY d.id, t.score DESC LIMIT {limit}"
    );
    let mut st = db.conn.prepare_cached(&sql)?;
    let map = |r: &rusqlite::Row| {
        Ok(Row {
            term: r.get(0)?,
            reading: r.get(1)?,
            rules: r.get(2)?,
            score: r.get(3)?,
            gloss: r.get(4)?,
            base: r.get(5)?,
            dict: r.get(6)?,
            key: r.get(7)?,
        })
    };
    let found = if cond.contains("?3") {
        st.query_map(params![lang, a, b], map)?.collect::<rusqlite::Result<Vec<_>>>()?
    } else {
        st.query_map(params![lang, a], map)?.collect::<rusqlite::Result<Vec<_>>>()?
    };
    Ok(found)
}

const EXACT: &str = "t.key=?2 OR t.rkey=?2";

pub fn frequency(db: &Db, lang: &str, term: &str, reading: &str) -> Result<Option<f64>> {
    let mut st = db.conn.prepare_cached(
        "SELECT MIN(f.value) FROM freqs f JOIN dictionaries d ON d.id=f.dict
         WHERE d.lang=?1 AND f.term=?2 AND (f.reading='' OR f.reading=?3)",
    )?;
    Ok(st.query_row(params![lang, term, reading], |r| r.get(0))?)
}

struct Collector {
    entries: Vec<Entry>,
    index: HashMap<(String, String), usize>,
}

impl Collector {
    fn add(&mut self, r: Row, matched: usize, from: Option<String>, exact: bool) {
        let k = (r.term.clone(), r.reading.clone());
        let i = *self.index.entry(k).or_insert_with(|| {
            self.entries.push(Entry {
                term: r.term.clone(),
                reading: r.reading.clone(),
                senses: Vec::new(),
                frequency: None,
                notes: Vec::new(),
                matched,
                inflected_from: from,
                exact,
                score: r.score,
            });
            self.entries.len() - 1
        });
        let sense = (r.dict, r.gloss);
        if !self.entries[i].senses.contains(&sense) {
            self.entries[i].senses.push(sense);
        }
    }
}

/// Looks up a word, an inflected form, or the start of a sentence. Falls back to
/// shorter prefixes of the input, and offers completions of what was typed.
pub fn search(db: &Db, ex: &Expander, language: &str, query: &str) -> Result<Vec<Entry>> {
    let chars: Vec<char> = query.trim().chars().take(24).collect();
    let mut out = Collector { entries: Vec::new(), index: HashMap::new() };
    if chars.is_empty() {
        return Ok(Vec::new());
    }
    let spaced = chars.contains(&' ');
    for len in (1..=chars.len()).rev() {
        let piece: String = chars[..len].iter().collect();
        // In spaced languages only cut at word boundaries.
        let japanese = language == "ja" && !piece.is_ascii();
        if len < chars.len() && !japanese && !(spaced && chars[len] == ' ') {
            continue;
        }
        for c in ex.candidates(language, &piece) {
            for r in rows(db, language, EXACT, &c.word, "", 60)? {
                if !lang::rules_allow(&r.rules, c.class) {
                    continue;
                }
                let changed = c.word != lang::key_for(language, &piece);
                let from = changed.then(|| piece.trim().to_string());
                if !r.base.is_empty() {
                    for b in rows(db, language, EXACT, &lang::key_for(language, &r.base), "", 20)? {
                        if b.base.is_empty() {
                            out.add(b, len, Some(piece.trim().to_string()), true);
                        }
                    }
                }
                out.add(r, len, from, true);
            }
        }
        if !out.entries.is_empty() {
            break;
        }
    }
    // Completions of the full query.
    let full: String = chars.iter().collect();
    let mut prefixes = vec![lang::key_for(language, &full)];
    if language == "ja" {
        if let Some(h) = lang::romaji_to_hiragana(&prefixes[0]) {
            prefixes.push(h);
        }
    }
    for p in prefixes {
        let end = format!("{p}\u{10FFFF}");
        for cond in ["t.key>?2 AND t.key<?3", "t.rkey>?2 AND t.rkey<?3"] {
            for r in rows(db, language, cond, &p, &end, 30)? {
                if !out.index.contains_key(&(r.term.clone(), r.reading.clone())) && r.key != p {
                    out.add(r, 0, None, false);
                }
            }
        }
    }
    let mut entries = out.entries;
    for e in &mut entries {
        e.frequency = frequency(db, language, &e.term, &e.reading)?;
        let mut st = db.conn.prepare_cached(
            "SELECT DISTINCT n.text FROM notes n CROSS JOIN dictionaries d ON d.id=n.dict
             WHERE d.lang=?1 AND n.term=?2 AND (n.reading='' OR n.reading=?3) LIMIT 6",
        )?;
        e.notes = st.query_map(params![language, e.term, e.reading], |r| r.get(0))?.collect::<rusqlite::Result<_>>()?;
    }
    let typed = lang::key(query);
    entries.sort_by(|a, b| {
        b.exact
            .cmp(&a.exact)
            .then((lang::key(&b.term) == typed).cmp(&(lang::key(&a.term) == typed)))
            .then(b.matched.cmp(&a.matched))
            .then(a.inflected_from.is_some().cmp(&b.inflected_from.is_some()))
            .then(a.frequency.unwrap_or(f64::MAX).total_cmp(&b.frequency.unwrap_or(f64::MAX)))
            .then(b.score.total_cmp(&a.score))
            .then(a.term.chars().count().cmp(&b.term.chars().count()))
    });
    entries.truncate(50);
    Ok(entries)
}

pub fn kanji(db: &Db, language: &str, text: &str) -> Result<Vec<Kanji>> {
    let mut out: Vec<Kanji> = Vec::new();
    let mut st = db.conn.prepare_cached(
        "SELECT k.ch,k.onyomi,k.kunyomi,k.meanings FROM kanji k JOIN dictionaries d ON d.id=k.dict
         WHERE d.lang=?1 AND k.ch=?2 ORDER BY d.id LIMIT 1",
    )?;
    for c in text.chars() {
        if out.iter().any(|k| k.ch == c.to_string()) {
            continue;
        }
        let mut found = st.query_map(params![language, c.to_string()], |r| {
            Ok(Kanji { ch: r.get(0)?, onyomi: r.get(1)?, kunyomi: r.get(2)?, meanings: r.get(3)? })
        })?;
        if let Some(k) = found.next() {
            out.push(k?);
        }
    }
    Ok(out)
}

/// Stable pseudo-random pick (FNV-1a), so "of the day" doesn't change on restart.
fn pick(seed: &str, n: i64) -> i64 {
    let h = seed.bytes().fold(0xcbf29ce484222325u64, |h, b| (h ^ b as u64).wrapping_mul(0x100000001b3));
    (h % n.max(1) as u64) as i64
}

fn dict_ids(db: &Db, language: &str, table: &str) -> Result<Vec<i64>> {
    let mut st = db.conn.prepare(&format!(
        "SELECT d.id FROM dictionaries d WHERE d.lang=?1 AND EXISTS(SELECT 1 FROM {table} WHERE dict=d.id) ORDER BY d.id"
    ))?;
    let r = st.query_map([language], |r| r.get(0))?;
    Ok(r.collect::<rusqlite::Result<_>>()?)
}

/// A pseudo-random row position inside one dictionary's rows. Jumping to it is
/// instant even with millions of rows, unlike counting them.
fn seek(db: &Db, table: &str, dict: i64, seed: &str) -> Result<i64> {
    let lo: i64 = db.conn.query_row(&format!("SELECT MIN(rowid) FROM {table} WHERE dict=?1"), [dict], |r| r.get(0))?;
    let hi: i64 = db.conn.query_row(&format!("SELECT MAX(rowid) FROM {table} WHERE dict=?1"), [dict], |r| r.get(0))?;
    Ok(lo + pick(seed, hi - lo + 1))
}

type Word = (String, String, String);

/// A common word if a frequency list is loaded, otherwise any word.
pub fn word_of_day(db: &Db, language: &str, day: &str) -> Result<Option<Word>> {
    let terms = dict_ids(db, language, "terms")?;
    if terms.is_empty() {
        return Ok(None);
    }
    let read = |r: &rusqlite::Row| Ok((r.get(0)?, r.get(1)?, r.get(2)?));
    for (n, f) in dict_ids(db, language, "freqs")?.into_iter().enumerate().take(2) {
        for attempt in 0..6 {
            let at = seek(db, "freqs", f, &format!("{day}{language}{n}{attempt}"))?;
            let term: Option<String> = db
                .conn
                .query_row(
                    "SELECT term FROM freqs WHERE rowid>=?1 AND dict=?2 AND value BETWEEN 500 AND 15000 LIMIT 1",
                    params![at, f],
                    |r| r.get(0),
                )
                .optional()?;
            let Some(term) = term else { continue };
            let found = db
                .conn
                .query_row(
                    "SELECT t.term,t.reading,t.gloss FROM terms t CROSS JOIN dictionaries d ON d.id=t.dict
                     WHERE d.lang=?1 AND t.key=?2 AND t.base='' AND t.gloss<>'' LIMIT 1",
                    [language, &lang::key_for(language, &term)],
                    read,
                )
                .optional()?;
            if found.is_some() {
                return Ok(found);
            }
        }
    }
    let seed = format!("{day}{language}");
    let dict = terms[pick(&seed, terms.len() as i64) as usize];
    let at = seek(db, "terms", dict, &seed)?;
    for from in [at, 0] {
        let found = db
            .conn
            .query_row(
                "SELECT term,reading,gloss FROM terms WHERE rowid>=?1 AND dict=?2 AND base='' AND gloss<>'' LIMIT 1",
                params![from, dict],
                read,
            )
            .optional()?;
        if found.is_some() {
            return Ok(found);
        }
    }
    Ok(None)
}

pub fn kanji_of_day(db: &Db, language: &str, day: &str) -> Result<Option<Kanji>> {
    let dicts = dict_ids(db, language, "kanji")?;
    let Some(&dict) = dicts.first() else { return Ok(None) };
    let at = seek(db, "kanji", dict, &format!("k{day}{language}"))?;
    Ok(db
        .conn
        .query_row(
            "SELECT ch,onyomi,kunyomi,meanings FROM kanji WHERE rowid>=?1 AND dict=?2 AND meanings<>'' LIMIT 1",
            params![at, dict],
            |r| Ok(Kanji { ch: r.get(0)?, onyomi: r.get(1)?, kunyomi: r.get(2)?, meanings: r.get(3)? }),
        )
        .optional()?)
}

#[derive(Debug, Clone, Default, serde::Serialize, serde::Deserialize)]
pub struct Daily {
    stamp: String,
    pub word: Option<Word>,
    pub kanji: Option<Kanji>,
}

/// Word and character of the day, computed once per day per language and then
/// remembered, which keeps language switching quick.
pub fn daily(db: &Db, language: &str, day: &str) -> Result<Daily> {
    let ids: String =
        db.conn.query_row("SELECT COALESCE(group_concat(id),'') FROM dictionaries WHERE lang=?1", [language], |r| r.get(0))?;
    let stamp = format!("{day}/{ids}");
    let k = format!("daily:{language}");
    if let Some(d) = db.get(&k)?.and_then(|v| serde_json::from_str::<Daily>(&v).ok()) {
        if d.stamp == stamp {
            return Ok(d);
        }
    }
    let d = Daily { stamp, word: word_of_day(db, language, day)?, kanji: kanji_of_day(db, language, day)? };
    db.set(&k, &serde_json::to_string(&d)?)?;
    Ok(d)
}
