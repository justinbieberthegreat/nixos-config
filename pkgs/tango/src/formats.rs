//! Dictionary formats besides Yomitan, and the dispatcher between them.

use crate::db::Db;
use crate::lang;
use crate::yomitan::{self, Imported};
use anyhow::{bail, Context, Result};
use flate2::read::MultiGzDecoder;
use rusqlite::{params, Connection};
use serde_json::Value;
use std::io::{BufRead, BufReader, Read};
use std::path::{Path, PathBuf};

const MAX_FILE: u64 = 1 << 30;

struct Sink<'a> {
    tx: &'a Connection,
    id: i64,
    lang: String,
    terms: usize,
}

impl Sink<'_> {
    fn add(&mut self, term: &str, reading: &str, gloss: &str, base: &str) -> Result<()> {
        let term = term.trim();
        if term.is_empty() || (gloss.trim().is_empty() && base.is_empty()) {
            return Ok(());
        }
        let reading = if reading.trim().is_empty() { term } else { reading.trim() };
        self.tx.prepare_cached("INSERT INTO terms VALUES(?1,?2,?3,?4,?5,'',0,?6,?7)")?.execute(params![
            self.id,
            term,
            reading,
            lang::key_for(&self.lang, term),
            lang::key_for(&self.lang, reading),
            gloss.trim(),
            base
        ])?;
        self.terms += 1;
        Ok(())
    }
}

/// Opens a file, transparently unpacking .gz and .dz.
fn open(path: &Path) -> Result<Box<dyn Read>> {
    let f = std::fs::File::open(path).with_context(|| format!("opening {}", path.display()))?;
    let name = path.to_string_lossy().to_lowercase();
    Ok(if name.ends_with(".gz") || name.ends_with(".dz") {
        Box::new(MultiGzDecoder::new(f).take(MAX_FILE))
    } else {
        Box::new(f.take(MAX_FILE))
    })
}

fn bytes(path: &Path) -> Result<Vec<u8>> {
    let mut v = Vec::new();
    open(path)?.read_to_end(&mut v)?;
    Ok(v)
}

fn decode(v: Vec<u8>) -> Result<String> {
    let utf16 = |big: bool| {
        let units: Vec<u16> = v[2..]
            .chunks_exact(2)
            .map(|c| if big { u16::from_be_bytes([c[0], c[1]]) } else { u16::from_le_bytes([c[0], c[1]]) })
            .collect();
        String::from_utf16(&units).context("broken UTF-16")
    };
    if v.starts_with(&[0xff, 0xfe]) {
        utf16(false)
    } else if v.starts_with(&[0xfe, 0xff]) {
        utf16(true)
    } else {
        let s = String::from_utf8(v).context("file is not UTF-8 or UTF-16")?;
        Ok(s.strip_prefix('\u{feff}').map(String::from).unwrap_or(s))
    }
}

fn strip_markup(s: &str) -> String {
    let mut out = String::new();
    let mut rest = s;
    while let Some(i) = rest.find('<') {
        out.push_str(&rest[..i]);
        let Some(j) = rest[i..].find('>') else {
            rest = &rest[i..];
            break;
        };
        let tag = rest[i + 1..i + j].to_lowercase();
        if ["br", "/p", "/div", "/li", "/tr"].iter().any(|t| tag.starts_with(t)) {
            out.push('\n');
        }
        rest = &rest[i + j + 1..];
    }
    out.push_str(rest);
    out.replace("&nbsp;", " ")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&amp;", "&")
}

fn stardict(sink: &mut Sink, ifo: &Path, info: &str) -> Result<()> {
    let field = |k: &str| info.lines().find_map(|l| l.strip_prefix(k)?.strip_prefix('=')).map(str::trim);
    let wide = field("idxoffsetbits") == Some("64");
    let types = field("sametypesequence").unwrap_or("");
    let stem = ifo.with_extension("");
    let sibling = |exts: &[&str]| -> Option<PathBuf> {
        exts.iter().map(|e| PathBuf::from(format!("{}.{e}", stem.display()))).find(|p| p.is_file())
    };
    let idx = bytes(&sibling(&["idx", "idx.gz"]).context("missing .idx next to the .ifo")?)?;
    let dict = bytes(&sibling(&["dict", "dict.dz"]).context("missing .dict or .dict.dz next to the .ifo")?)?;
    let be = |b: &[u8]| b.iter().fold(0u64, |a, &x| (a << 8) | x as u64);
    let (mut p, mut words) = (0, Vec::new());
    let width = if wide { 8 } else { 4 };
    while p < idx.len() {
        let end = p + idx[p..].iter().position(|&b| b == 0).context("broken .idx")?;
        let word = String::from_utf8_lossy(&idx[p..end]).into_owned();
        let nums = idx.get(end + 1..end + 1 + width + 4).context("truncated .idx")?;
        let (off, len) = (be(&nums[..width]) as usize, be(&nums[width..]) as usize);
        let body = off.checked_add(len).and_then(|e| dict.get(off..e)).context(".idx points outside the .dict")?;
        // Without sametypesequence each block starts with its type letter.
        let body = if types.is_empty() { body.get(1..).unwrap_or_default() } else { body };
        let text = String::from_utf8_lossy(body).replace('\0', "\n");
        sink.add(&word, "", &strip_markup(&text), "")?;
        words.push(word);
        p = end + 1 + width + 4;
    }
    if let Some(syn) = sibling(&["syn"]) {
        let syn = bytes(&syn)?;
        let mut p = 0;
        while let Some(n) = syn.get(p..).and_then(|s| s.iter().position(|&b| b == 0)) {
            let end = p + n;
            let Some(num) = syn.get(end + 1..end + 5) else { break };
            if let Some(base) = words.get(be(num) as usize) {
                let alias = String::from_utf8_lossy(&syn[p..end]);
                if alias != base.as_str() {
                    sink.add(&alias, "", &format!("see {base}"), base)?;
                }
            }
            p = end + 5;
        }
    }
    Ok(())
}

fn dsl_clean(s: &str) -> String {
    let mut out = String::new();
    let mut chars = s.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '\\' => out.extend(chars.next()),
            '[' => {
                chars.by_ref().find(|&c| c == ']');
            }
            '{' if chars.peek() == Some(&'{') => {
                let mut last = ' ';
                chars.by_ref().find(|&c| {
                    let end = last == '}' && c == '}';
                    last = c;
                    end
                });
            }
            '{' | '}' => {}
            '<' | '>' if chars.peek() == Some(&c) => {
                chars.next();
            }
            c => out.push(c),
        }
    }
    out
}

fn dsl(sink: &mut Sink, text: &str) -> Result<()> {
    let (mut heads, mut body): (Vec<String>, Vec<String>) = (Vec::new(), Vec::new());
    for line in text.lines().chain(["end"]) {
        if line.starts_with('#') || line.trim().is_empty() {
            continue;
        }
        if line.starts_with([' ', '\t']) {
            body.push(dsl_clean(line.trim()));
        } else {
            if !body.is_empty() {
                let gloss = body.join("\n");
                for h in &heads {
                    sink.add(h, "", &gloss, "")?;
                }
                heads.clear();
                body.clear();
            }
            heads.push(dsl_clean(line));
        }
    }
    Ok(())
}

/// Wiktionary extracts from kaikki.org: one JSON object per line.
fn wiktionary(sink: &mut Sink, input: impl BufRead) -> Result<()> {
    for (n, line) in input.lines().enumerate() {
        let line = line?;
        if line.trim().is_empty() {
            continue;
        }
        let v: Value = serde_json::from_str(&line).with_context(|| format!("line {} is not JSON", n + 1))?;
        let s = |v: &Value, k: &str| v.get(k).and_then(Value::as_str).unwrap_or("").to_string();
        let list = |v: &Value, k: &str| v.get(k).and_then(Value::as_array).cloned().unwrap_or_default();
        let code = s(&v, "lang_code");
        if !code.is_empty() && code != sink.lang {
            continue;
        }
        let mut gloss = Vec::new();
        if let Some(ipa) = list(&v, "sounds").iter().map(|x| s(x, "ipa")).find(|x| !x.is_empty()) {
            gloss.push(ipa);
        }
        let pos = s(&v, "pos");
        if !pos.is_empty() {
            gloss.push(format!("[{pos}]"));
        }
        let senses = list(&v, "senses");
        let mut base = String::new();
        let mut meanings = 0;
        for sense in &senses {
            if let Some(g) = list(sense, "glosses").last().and_then(Value::as_str) {
                gloss.push(format!("• {g}"));
                meanings += 1;
            }
            if let Some(f) = list(sense, "form_of").first() {
                base = s(f, "word");
            }
        }
        if meanings == 0 {
            continue;
        }
        let romanized = list(&v, "forms")
            .iter()
            .find(|f| list(f, "tags").iter().any(|t| t == "romanization"))
            .map(|f| s(f, "form"))
            .unwrap_or_default();
        // Only a pure inflection entry should redirect to its base word.
        if !senses.iter().all(|x| x.get("form_of").is_some()) {
            base.clear();
        }
        sink.add(&s(&v, "word"), &romanized, &gloss.join("\n"), &base)?;
    }
    Ok(())
}

fn csv_rows(text: &str, sep: char) -> Vec<Vec<String>> {
    if sep == '\t' {
        return text.lines().map(|l| l.split('\t').map(String::from).collect()).collect();
    }
    let (mut rows, mut row, mut cell, mut quoted) = (Vec::new(), Vec::new(), String::new(), false);
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '"' if quoted && chars.peek() == Some(&'"') => cell.extend(chars.next()),
            '"' if quoted => quoted = false,
            '"' if cell.is_empty() => quoted = true,
            c if c == sep && !quoted => row.push(std::mem::take(&mut cell)),
            '\n' if !quoted => {
                row.push(std::mem::take(&mut cell));
                rows.push(std::mem::take(&mut row));
            }
            '\r' if !quoted => {}
            c => cell.push(c),
        }
    }
    if !cell.is_empty() || !row.is_empty() {
        row.push(cell);
        rows.push(row);
    }
    rows
}

/// Columns: term, definition; or term, reading, definition.
fn table(sink: &mut Sink, text: &str, sep: char) -> Result<()> {
    for (n, r) in csv_rows(text, sep).iter().enumerate() {
        if r.len() < 2 || r[0].starts_with('#') || (n == 0 && matches!(r[0].to_lowercase().as_str(), "term" | "word")) {
            continue;
        }
        let (reading, def) = if r.len() == 2 { ("", r[1].clone()) } else { (r[1].as_str(), r[2..].join("\n")) };
        sink.add(&r[0], reading, &strip_markup(&def.replace("\\n", "\n")), "")?;
    }
    Ok(())
}

fn cedict(sink: &mut Sink, text: &str) -> Result<()> {
    for line in text.lines().filter(|l| !l.starts_with('#')) {
        let Some((words, rest)) = line.split_once(" [") else { continue };
        let Some((pinyin, defs)) = rest.split_once("] /") else { continue };
        let Some((trad, simp)) = words.split_once(' ') else { continue };
        let gloss = defs.trim_end_matches('/').replace('/', "\n");
        sink.add(simp, pinyin, &gloss, "")?;
        if trad != simp {
            sink.add(trad, pinyin, &gloss, "")?;
        }
    }
    Ok(())
}

/// Imports any supported dictionary file, chosen by its name.
pub fn import(db: &Db, path: &Path, language: Option<&str>) -> Result<Imported> {
    let name = path.file_name().and_then(|n| n.to_str()).context("not a file")?.to_string();
    let lower = name.to_lowercase();
    if lower.ends_with(".zip") {
        return yomitan::import(db, path, language);
    }
    let plain = lower.trim_end_matches(".gz").trim_end_matches(".dz");
    let kind = if plain.contains("cedict") {
        "cedict"
    } else {
        match plain.rsplit('.').next().unwrap_or("") {
            k @ ("ifo" | "dsl" | "jsonl" | "json" | "csv" | "tsv" | "txt" | "tab") => k,
            "u8" => "cedict",
            _ => bail!("unsupported file: use .zip (Yomitan), .ifo (StarDict), .dsl, .jsonl, .tsv, .csv or CC-CEDICT"),
        }
    };
    let code = db.language(language.context("pick a language for this dictionary (e.g. --lang es)")?)?.code;
    let mut title = name.split('.').next().unwrap_or(&name).to_string();
    let content = match kind {
        "jsonl" | "json" => String::new(),
        _ => decode(bytes(path)?)?,
    };
    if kind == "ifo" {
        if let Some(t) = content.lines().find_map(|l| l.strip_prefix("bookname=")) {
            title = t.trim().to_string();
        }
    } else if kind == "dsl" {
        if let Some(t) = content.lines().find_map(|l| l.strip_prefix("#NAME")) {
            title = t.trim().trim_matches('"').to_string();
        }
    }
    let tx = db.conn.unchecked_transaction()?;
    tx.execute("DELETE FROM dictionaries WHERE title=?1 AND lang=?2", params![title, code])?;
    tx.execute("INSERT INTO dictionaries(title,lang) VALUES(?1,?2)", params![title, code])?;
    let mut sink = Sink { tx: &tx, id: tx.last_insert_rowid(), lang: code.clone(), terms: 0 };
    match kind {
        "ifo" => stardict(&mut sink, path, &content)?,
        "dsl" => dsl(&mut sink, &content)?,
        "jsonl" | "json" => wiktionary(&mut sink, BufReader::new(open(path)?))?,
        "csv" => table(&mut sink, &content, ',')?,
        "cedict" => cedict(&mut sink, &content)?,
        _ => table(&mut sink, &content, '\t')?,
    }
    let terms = sink.terms;
    if terms == 0 {
        bail!("no entries found for language '{code}' in this file");
    }
    tx.commit()?;
    Ok(Imported { title, lang: code, terms, kanji: 0, freqs: 0, notes: 0 })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::Expander;
    use crate::lookup::search;

    fn load(name: &str, data: &[u8], lang: &str) -> Db {
        let dir = std::env::temp_dir().join(format!("tango-test-{}-{lang}-{name}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join(name), data).unwrap();
        let db = Db::memory().unwrap();
        import(&db, &dir.join(name), Some(lang)).unwrap();
        db
    }

    fn first(db: &Db, lang: &str, q: &str) -> String {
        search(db, &Expander::default(), lang, q).unwrap()[0].term.clone()
    }

    #[test]
    fn tables() {
        let db = load("a.csv", "term,definition\nhablar,\"to speak, to talk\"\n".as_bytes(), "es");
        assert_eq!(first(&db, "es", "hablamos"), "hablar");
        let db = load("a.tsv", "école\tschool\n".as_bytes(), "fr");
        assert_eq!(first(&db, "fr", "ecoles"), "école");
    }

    #[test]
    fn wiktionary_lines() {
        let j = r#"{"word":"სახლი","lang_code":"ka","pos":"noun","forms":[{"form":"saxli","tags":["romanization"]}],"senses":[{"glosses":["house"]}]}"#;
        let db = load("k.jsonl", j.as_bytes(), "ka");
        assert_eq!(first(&db, "ka", "სახლში"), "სახლი");
        assert_eq!(first(&db, "ka", "saxli"), "სახლი");
    }

    #[test]
    fn dsl_utf16() {
        let src = "#NAME \"T\"\nHaus\n\t[m1][b]house[/b][/m]\n";
        let mut data = vec![0xff, 0xfe];
        data.extend(src.encode_utf16().flat_map(u16::to_le_bytes));
        let db = load("d.dsl", &data, "de");
        assert_eq!(first(&db, "de", "Häuser"), "Haus");
    }

    #[test]
    fn stardict_files() {
        let dir = std::env::temp_dir().join(format!("tango-test-sd-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let body = b"<b>book</b>";
        let mut idx = "كتاب".as_bytes().to_vec();
        idx.push(0);
        idx.extend(0u32.to_be_bytes());
        idx.extend((body.len() as u32).to_be_bytes());
        std::fs::write(dir.join("s.ifo"), "StarDict's dict ifo file\nbookname=S\nsametypesequence=h\n").unwrap();
        std::fs::write(dir.join("s.idx"), idx).unwrap();
        std::fs::write(dir.join("s.dict"), body).unwrap();
        let db = Db::memory().unwrap();
        import(&db, &dir.join("s.ifo"), Some("ar")).unwrap();
        let r = search(&db, &Expander::default(), "ar", "الكتاب").unwrap();
        assert_eq!(r[0].senses[0].1, "book");
    }
}
