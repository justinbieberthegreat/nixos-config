//! Importer for Yomitan / Yomichan dictionary archives.

use crate::{db::Db, lang};
use anyhow::{bail, Context, Result};
use rusqlite::params;
use serde_json::Value;
use std::io::Read;
use std::path::Path;

#[derive(Debug)]
pub struct Imported {
    pub title: String,
    pub lang: String,
    pub terms: usize,
    pub kanji: usize,
    pub freqs: usize,
    pub notes: usize,
}

/// Largest single JSON file we are willing to unpack from an archive.
const MAX_BANK: u64 = 256 * 1024 * 1024;

fn read_json(zip: &mut zip::ZipArchive<std::fs::File>, name: &str) -> Result<Value> {
    let file = zip.by_name(name)?;
    let mut buf = Vec::new();
    file.take(MAX_BANK + 1).read_to_end(&mut buf)?;
    if buf.len() as u64 > MAX_BANK {
        bail!("{name} is unreasonably large");
    }
    serde_json::from_slice(&buf).with_context(|| format!("parsing {name}"))
}

/// Flattens Yomitan "structured content" into readable plain text.
fn flatten(v: &Value, out: &mut String) {
    match v {
        Value::String(s) => out.push_str(s),
        Value::Array(a) => a.iter().for_each(|x| flatten(x, out)),
        Value::Object(o) => {
            let tag = o.get("tag").and_then(Value::as_str).unwrap_or("");
            let data = o.get("data");
            let kind = |k: &str| data.and_then(|d| d.get(k)).and_then(Value::as_str);
            if matches!(tag, "rt" | "rp" | "img") || kind("content") == Some("attribution") {
                return;
            }
            let block = matches!(tag, "div" | "p" | "li" | "tr" | "ul" | "ol" | "table" | "details" | "summary" | "br");
            if block && !out.is_empty() && !out.ends_with('\n') && !out.ends_with("• ") {
                out.push('\n');
            }
            if tag == "li" && !out.ends_with("• ") {
                out.push_str("• ");
            }
            let is_tag = kind("class") == Some("tag");
            if is_tag {
                out.push('[');
            }
            if let Some(c) = o.get("content") {
                flatten(c, out);
            }
            if is_tag {
                out.push_str("] ");
            }
            if matches!(tag, "td" | "th") {
                out.push_str("  ");
            }
            if block && tag != "br" && !out.ends_with('\n') {
                out.push('\n');
            }
        }
        _ => {}
    }
}

/// Returns (plain-text glossary, base form if this is only an inflection pointer).
fn glossary(v: &Value) -> (String, String) {
    let mut parts = Vec::new();
    let mut base = String::new();
    for item in v.as_array().into_iter().flatten() {
        let mut s = String::new();
        match item {
            Value::String(t) => s.push_str(t),
            Value::Array(a) => {
                // [uninflected form, [inflection names]]
                if let Some(b) = a.first().and_then(Value::as_str) {
                    base = b.to_string();
                    let how: Vec<&str> =
                        a.get(1).and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).collect();
                    s = format!("form of {b} ({})", how.join(", "));
                }
            }
            Value::Object(o) => match o.get("type").and_then(Value::as_str) {
                Some("text") => s.push_str(o.get("text").and_then(Value::as_str).unwrap_or("")),
                Some("structured-content") => {
                    if let Some(c) = o.get("content") {
                        flatten(c, &mut s)
                    }
                }
                _ => {}
            },
            _ => {}
        }
        let s = s.trim();
        if !s.is_empty() {
            parts.push(s.to_string());
        }
    }
    (parts.join("\n"), base)
}

fn freq_value(v: &Value) -> Option<f64> {
    match v {
        Value::Number(n) => n.as_f64(),
        Value::String(s) => s.chars().filter(char::is_ascii_digit).collect::<String>().parse().ok(),
        Value::Object(o) => o.get("value").or_else(|| o.get("frequency")).and_then(freq_value),
        _ => None,
    }
}

fn pronunciation(kind: &str, data: &Value) -> Option<String> {
    let list = data.get(if kind == "pitch" { "pitches" } else { "transcriptions" })?.as_array()?;
    let parts: Vec<String> = list
        .iter()
        .filter_map(|p| match kind {
            "pitch" => p.get("position").map(|v| format!("[{}]", v.to_string().trim_matches('"'))),
            _ => p.get("ipa").and_then(Value::as_str).map(String::from),
        })
        .collect();
    (!parts.is_empty()).then(|| format!("{} {}", if kind == "pitch" { "pitch" } else { "IPA" }, parts.join(" ")))
}

fn text(v: Option<&Value>) -> &str {
    v.and_then(Value::as_str).unwrap_or("")
}

/// Imports an archive. Re-importing the same title and language replaces it.
/// Runs in one transaction: a failed import leaves nothing behind.
pub fn import(db: &Db, path: &Path, language: Option<&str>) -> Result<Imported> {
    let file = std::fs::File::open(path).with_context(|| format!("opening {}", path.display()))?;
    let mut zip = zip::ZipArchive::new(file).context("not a zip archive")?;
    let index = read_json(&mut zip, "index.json").context("no usable index.json: is this a Yomitan dictionary?")?;
    let title = index.get("title").and_then(Value::as_str).context("index.json has no title")?.to_string();
    let format = index.get("format").or_else(|| index.get("version")).and_then(Value::as_i64).unwrap_or(0);
    if format != 3 {
        bail!("unsupported dictionary format {format} (only format 3 is supported)");
    }
    let declared = index.get("sourceLanguage").and_then(Value::as_str);
    let code =
        language.or(declared).context("this dictionary doesn't declare a language; pass one (e.g. --lang ja)")?.to_lowercase();
    // "pt-BR" and friends map onto the plain code; "kr"/"br" labels work too.
    let code = db.language(code.split('-').next().unwrap_or(&code))?.code;

    let tx = db.conn.unchecked_transaction()?;
    tx.execute("DELETE FROM dictionaries WHERE title=?1 AND lang=?2", params![title, code])?;
    tx.execute("INSERT INTO dictionaries(title,lang) VALUES(?1,?2)", params![title, code])?;
    let id = tx.last_insert_rowid();
    let mut done = Imported { title, lang: code, terms: 0, kanji: 0, freqs: 0, notes: 0 };

    let mut names: Vec<String> = zip.file_names().map(String::from).collect();
    names.sort();
    for name in names {
        let is = |p: &str| name.starts_with(p) && name.ends_with(".json");
        if !(is("term_bank_") || is("term_meta_bank_") || is("kanji_bank_")) {
            continue;
        }
        let bank = read_json(&mut zip, &name)?;
        let rows = bank.as_array().with_context(|| format!("{name} is not a list"))?;
        for row in rows {
            let Some(r) = row.as_array() else { continue };
            let head = text(r.first());
            if head.is_empty() {
                continue;
            }
            if is("term_bank_") {
                let reading = match text(r.get(1)) {
                    "" => head,
                    x => x,
                };
                let (gloss, base) = glossary(r.get(5).unwrap_or(&Value::Null));
                tx.prepare_cached("INSERT INTO terms VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9)")?.execute(params![
                    id,
                    head,
                    reading,
                    lang::key_for(&done.lang, head),
                    lang::key_for(&done.lang, reading),
                    text(r.get(3)),
                    r.get(4).and_then(Value::as_f64).unwrap_or(0.0),
                    gloss,
                    base
                ])?;
                done.terms += 1;
            } else if is("term_meta_bank_") {
                let Some(data) = r.get(2) else { continue };
                let reading = text(data.get("reading"));
                match text(r.get(1)) {
                    "freq" => {
                        if let Some(value) = freq_value(data) {
                            tx.prepare_cached("INSERT INTO freqs VALUES(?1,?2,?3,?4)")?
                                .execute(params![id, head, reading, value])?;
                            done.freqs += 1;
                        }
                    }
                    kind @ ("pitch" | "ipa") => {
                        if let Some(note) = pronunciation(kind, data) {
                            tx.prepare_cached("INSERT INTO notes VALUES(?1,?2,?3,?4)")?
                                .execute(params![id, head, reading, note])?;
                            done.notes += 1;
                        }
                    }
                    _ => {}
                }
            } else {
                let meanings: Vec<&str> =
                    r.get(4).and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).collect();
                tx.prepare_cached("INSERT INTO kanji VALUES(?1,?2,?3,?4,?5)")?.execute(params![
                    id,
                    head,
                    text(r.get(1)),
                    text(r.get(2)),
                    meanings.join("; ")
                ])?;
                done.kanji += 1;
            }
        }
    }
    if done.terms + done.kanji + done.freqs + done.notes == 0 {
        bail!("nothing importable found");
    }
    tx.commit()?;
    Ok(done)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn structured_content_is_flattened() {
        let g = json!([{"type":"structured-content","content":[
            {"tag":"span","data":{"class":"tag"},"content":"noun"},
            {"tag":"ul","content":[{"tag":"li","content":"cat"},{"tag":"li","content":[{"tag":"ruby","content":["猫",{"tag":"rt","content":"ねこ"}]}]}]}
        ]}]);
        let (text, base) = glossary(&g);
        assert_eq!(text, "[noun] \n• cat\n• 猫");
        assert!(base.is_empty());
    }

    #[test]
    fn frequency_shapes() {
        assert_eq!(freq_value(&json!(5)), Some(5.0));
        assert_eq!(freq_value(&json!({"value": 7, "displayValue": "7k"})), Some(7.0));
        assert_eq!(freq_value(&json!({"reading": "ねこ", "frequency": {"value": 9}})), Some(9.0));
    }
}
