use anyhow::{bail, Context, Result};
use chrono::{Local, NaiveDate};
use rusqlite::{params, Connection, OptionalExtension};
use std::path::Path;

pub struct Db {
    pub conn: Connection,
}

#[derive(Debug, Clone)]
pub struct Language {
    pub code: String,
    pub name: String,
    pub flag: String,
    pub goal: u32,
}

#[derive(Debug, Clone)]
pub struct Dictionary {
    pub id: i64,
    pub title: String,
    pub lang: String,
    pub terms: i64,
    pub kanji: i64,
    pub freqs: i64,
}

#[derive(Debug, Clone)]
pub struct Session {
    pub id: i64,
    pub lang: String,
    pub activity: String,
    pub minutes: u32,
    pub day: NaiveDate,
    pub note: String,
}

#[derive(Debug, Clone)]
pub struct Timer {
    pub lang: String,
    pub activity: String,
    pub started: i64,
}

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS languages(code TEXT PRIMARY KEY, name TEXT NOT NULL, flag TEXT NOT NULL, goal INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS dictionaries(id INTEGER PRIMARY KEY, title TEXT NOT NULL, lang TEXT NOT NULL, UNIQUE(title, lang));
CREATE TABLE IF NOT EXISTS terms(dict INTEGER NOT NULL REFERENCES dictionaries(id) ON DELETE CASCADE,
  term TEXT NOT NULL, reading TEXT NOT NULL, key TEXT NOT NULL, rkey TEXT NOT NULL,
  rules TEXT NOT NULL, score REAL NOT NULL, gloss TEXT NOT NULL, base TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS terms_key ON terms(key);
CREATE INDEX IF NOT EXISTS terms_rkey ON terms(rkey);
CREATE INDEX IF NOT EXISTS terms_dict ON terms(dict);
CREATE TABLE IF NOT EXISTS freqs(dict INTEGER NOT NULL REFERENCES dictionaries(id) ON DELETE CASCADE,
  term TEXT NOT NULL, reading TEXT NOT NULL, value REAL NOT NULL);
CREATE INDEX IF NOT EXISTS freqs_term ON freqs(term);
CREATE INDEX IF NOT EXISTS freqs_dict ON freqs(dict);
CREATE TABLE IF NOT EXISTS kanji(dict INTEGER NOT NULL REFERENCES dictionaries(id) ON DELETE CASCADE,
  ch TEXT NOT NULL, onyomi TEXT NOT NULL, kunyomi TEXT NOT NULL, meanings TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS kanji_ch ON kanji(ch);
CREATE INDEX IF NOT EXISTS kanji_dict ON kanji(dict);
CREATE TABLE IF NOT EXISTS sessions(id INTEGER PRIMARY KEY, lang TEXT NOT NULL, activity TEXT NOT NULL,
  minutes INTEGER NOT NULL, day TEXT NOT NULL, note TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS lookups(id INTEGER PRIMARY KEY, lang TEXT NOT NULL, term TEXT NOT NULL,
  reading TEXT NOT NULL, day TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS cards(id INTEGER PRIMARY KEY, lang TEXT NOT NULL, term TEXT NOT NULL,
  day TEXT NOT NULL, note TEXT NOT NULL, sent INTEGER NOT NULL, error TEXT NOT NULL DEFAULT '');
CREATE TABLE IF NOT EXISTS notes(dict INTEGER NOT NULL REFERENCES dictionaries(id) ON DELETE CASCADE,
  term TEXT NOT NULL, reading TEXT NOT NULL, text TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS notes_term ON notes(term);
CREATE INDEX IF NOT EXISTS notes_dict ON notes(dict);
CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v TEXT NOT NULL);
";

pub fn today() -> NaiveDate {
    Local::now().date_naive()
}

fn parse_day(s: String) -> rusqlite::Result<NaiveDate> {
    NaiveDate::parse_from_str(&s, "%Y-%m-%d")
        .map_err(|e| rusqlite::Error::FromSqlConversionFailure(0, rusqlite::types::Type::Text, Box::new(e)))
}

impl Db {
    pub fn open(path: &Path) -> Result<Db> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir)?;
        }
        Self::init(Connection::open(path).with_context(|| format!("opening {}", path.display()))?)
    }

    pub fn memory() -> Result<Db> {
        Self::init(Connection::open_in_memory()?)
    }

    fn init(conn: Connection) -> Result<Db> {
        conn.busy_timeout(std::time::Duration::from_secs(5))?;
        conn.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA foreign_keys=ON;")?;
        conn.execute_batch(SCHEMA)?;
        let db = Db { conn };
        db.migrate()?;
        Ok(db)
    }

    /// One-time steps, so upgrading keeps your history and anything you removed stays removed.
    fn migrate(&self) -> Result<()> {
        if self.get("seeded")?.is_none() {
            self.add_language("ja", "Japanese", "ja", 30)?;
            self.add_language("ko", "Korean", "kr", 15)?;
            self.set("seeded", "1")?;
        }
        if self.get("version")?.is_none() {
            self.conn.execute_batch(
                "UPDATE languages SET flag='ja' WHERE code='ja' AND flag IN ('日','🇯🇵','');
                 UPDATE languages SET flag='kr' WHERE code='ko' AND flag IN ('한','🇰🇷','');",
            )?;
            for (code, name, label) in [
                ("es", "Spanish", "es"),
                ("fr", "French", "fr"),
                ("ar", "Arabic", "ar"),
                ("pt", "Portuguese (Brazil)", "br"),
                ("de", "German", "de"),
                ("ka", "Georgian", "ka"),
            ] {
                self.conn
                    .execute("INSERT OR IGNORE INTO languages(code,name,flag,goal) VALUES(?1,?2,?3,15)", [code, name, label])?;
            }
            self.set("version", "2")?;
        }
        Ok(())
    }

    pub fn get(&self, k: &str) -> Result<Option<String>> {
        Ok(self.conn.query_row("SELECT v FROM kv WHERE k=?1", [k], |r| r.get(0)).optional()?)
    }

    pub fn set(&self, k: &str, v: &str) -> Result<()> {
        self.conn.execute("INSERT OR REPLACE INTO kv(k,v) VALUES(?1,?2)", [k, v])?;
        Ok(())
    }

    pub fn unset(&self, k: &str) -> Result<()> {
        self.conn.execute("DELETE FROM kv WHERE k=?1", [k])?;
        Ok(())
    }

    pub fn add_language(&self, code: &str, name: &str, flag: &str, goal: u32) -> Result<()> {
        let code = code.trim().to_lowercase();
        if code.is_empty() || name.trim().is_empty() {
            bail!("language code and name are required");
        }
        self.conn.execute(
            "INSERT INTO languages(code,name,flag,goal) VALUES(?1,?2,?3,?4)
             ON CONFLICT(code) DO UPDATE SET name=?2, flag=?3, goal=?4",
            params![code, name.trim(), flag, goal],
        )?;
        Ok(())
    }

    /// Removes a language from the list. History and dictionaries are kept.
    pub fn remove_language(&self, code: &str) -> Result<()> {
        if self.languages()?.len() <= 1 {
            bail!("keep at least one language");
        }
        if self.conn.execute("DELETE FROM languages WHERE code=?1", [code])? == 0 {
            bail!("no language '{code}'");
        }
        Ok(())
    }

    pub fn languages(&self) -> Result<Vec<Language>> {
        let mut st = self.conn.prepare("SELECT code,name,flag,goal FROM languages ORDER BY rowid")?;
        let rows = st.query_map([], |r| Ok(Language { code: r.get(0)?, name: r.get(1)?, flag: r.get(2)?, goal: r.get(3)? }))?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn language(&self, code: &str) -> Result<Language> {
        self.languages()?
            .into_iter()
            .find(|l| l.code == code || l.flag == code)
            .with_context(|| format!("unknown language '{code}' (add it with `tango lang add`)"))
    }

    pub fn dictionaries(&self) -> Result<Vec<Dictionary>> {
        let mut st = self.conn.prepare(
            "SELECT d.id, d.title, d.lang,
               (SELECT COUNT(*) FROM terms WHERE dict=d.id),
               (SELECT COUNT(*) FROM kanji WHERE dict=d.id),
               (SELECT COUNT(*) FROM freqs WHERE dict=d.id)
             FROM dictionaries d ORDER BY d.lang, d.id",
        )?;
        let rows = st.query_map([], |r| {
            Ok(Dictionary {
                id: r.get(0)?,
                title: r.get(1)?,
                lang: r.get(2)?,
                terms: r.get(3)?,
                kanji: r.get(4)?,
                freqs: r.get(5)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn remove_dictionary(&self, id: i64) -> Result<()> {
        if self.conn.execute("DELETE FROM dictionaries WHERE id=?1", [id])? == 0 {
            bail!("no dictionary with id {id}");
        }
        Ok(())
    }

    pub fn log_session(&self, lang: &str, activity: &str, minutes: u32, day: NaiveDate, note: &str) -> Result<()> {
        if minutes == 0 || minutes > 24 * 60 {
            bail!("minutes must be between 1 and 1440");
        }
        if day > today() {
            bail!("can't log time in the future");
        }
        self.conn.execute(
            "INSERT INTO sessions(lang,activity,minutes,day,note) VALUES(?1,?2,?3,?4,?5)",
            params![lang, activity, minutes, day.to_string(), note],
        )?;
        Ok(())
    }

    pub fn delete_session(&self, id: i64) -> Result<()> {
        self.conn.execute("DELETE FROM sessions WHERE id=?1", [id])?;
        Ok(())
    }

    /// Newest first.
    pub fn sessions(&self) -> Result<Vec<Session>> {
        let mut st = self.conn.prepare("SELECT id,lang,activity,minutes,day,note FROM sessions ORDER BY day DESC, id DESC")?;
        let rows = st.query_map([], |r| {
            Ok(Session {
                id: r.get(0)?,
                lang: r.get(1)?,
                activity: r.get(2)?,
                minutes: r.get(3)?,
                day: parse_day(r.get(4)?)?,
                note: r.get(5)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn timer(&self) -> Result<Option<Timer>> {
        let Some(v) = self.get("timer")? else { return Ok(None) };
        let mut p = v.splitn(3, '\t');
        let started = p.next().unwrap_or("").parse().context("corrupt timer")?;
        let lang = p.next().unwrap_or("").to_string();
        let activity = p.next().unwrap_or("").to_string();
        Ok(Some(Timer { lang, activity, started }))
    }

    /// The timer lives in the database, so it keeps counting after you quit.
    pub fn start_timer(&self, lang: &str, activity: &str) -> Result<()> {
        if self.timer()?.is_some() {
            bail!("a timer is already running");
        }
        self.set("timer", &format!("{}\t{lang}\t{activity}", Local::now().timestamp()))
    }

    /// Returns the minutes logged (0 if it ran under 30 seconds).
    pub fn stop_timer(&self) -> Result<u32> {
        let t = self.timer()?.context("no timer running")?;
        let secs = (Local::now().timestamp() - t.started).max(0);
        let minutes = (((secs + 30) / 60) as u32).min(24 * 60);
        if minutes > 0 {
            self.log_session(&t.lang, &t.activity, minutes, today(), "timer")?;
        }
        self.unset("timer")?;
        Ok(minutes)
    }

    pub fn record_lookup(&self, lang: &str, term: &str, reading: &str) -> Result<()> {
        self.conn.execute(
            "INSERT INTO lookups(lang,term,reading,day) VALUES(?1,?2,?3,?4)",
            params![lang, term, reading, today().to_string()],
        )?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn languages_and_sessions() {
        let db = Db::memory().unwrap();
        assert_eq!(db.languages().unwrap().len(), 8);
        assert_eq!(db.language("kr").unwrap().code, "ko");
        assert_eq!(db.language("br").unwrap().code, "pt");
        db.add_language("PT", "Portuguese", "br", 20).unwrap();
        assert_eq!(db.language("pt").unwrap().goal, 20);
        db.log_session("ja", "Reading", 25, today(), "").unwrap();
        assert!(db.log_session("ja", "Reading", 0, today(), "").is_err());
        assert!(db.log_session("ja", "Reading", 5, today().succ_opt().unwrap(), "").is_err());
        assert_eq!(db.sessions().unwrap().len(), 1);
    }

    #[test]
    fn timer_roundtrip() {
        let db = Db::memory().unwrap();
        db.start_timer("ja", "Reading").unwrap();
        assert!(db.start_timer("ko", "Reading").is_err());
        let past = Local::now().timestamp() - 600;
        db.set("timer", &format!("{past}\tja\tReading")).unwrap();
        assert_eq!(db.stop_timer().unwrap(), 10);
        assert!(db.timer().unwrap().is_none());
    }
}
