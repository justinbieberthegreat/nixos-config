mod draw;

use crate::config::Config;
use crate::db::{today, Db, Dictionary, Language, Session};
use crate::forest::{self, Forest, Weather};
use crate::lang::Expander;
use crate::lookup::{self, Entry, Kanji};
use crate::{anki, formats, stats};
use anyhow::{bail, Context, Result};
use chrono::Days;
use ratatui::crossterm::event::{
    self, DisableBracketedPaste, EnableBracketedPaste, Event, KeyCode, KeyEvent, KeyEventKind, KeyModifiers,
};
use ratatui::crossterm::execute;
use std::path::PathBuf;
use std::time::Duration;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Tab {
    Home,
    Lookup,
    Tracker,
    Stats,
    Forest,
    Library,
}

pub const TABS: [(Tab, &str); 6] = [
    (Tab::Home, "Home"),
    (Tab::Lookup, "Lookup"),
    (Tab::Tracker, "Tracker"),
    (Tab::Stats, "Stats"),
    (Tab::Forest, "Forest"),
    (Tab::Library, "Library"),
];

pub const STAT_VIEWS: [&str; 3] = ["Overview", "Habits", "Words"];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FormKind {
    Log,
    Timer,
    Sentence,
    Import,
    Language,
}

pub struct Field {
    pub label: &'static str,
    pub value: String,
    /// When non-empty the field is a picker (←/→) instead of free text.
    pub choices: Vec<String>,
}

pub struct Form {
    pub kind: FormKind,
    pub title: String,
    pub fields: Vec<Field>,
    pub focus: usize,
    pub error: String,
}

fn text_field(label: &'static str, value: impl Into<String>) -> Field {
    Field { label, value: value.into(), choices: Vec::new() }
}

enum Job {
    Mine,
    Flush,
    Import(PathBuf, String),
    AnkiStats,
}

pub struct App {
    pub db: Db,
    pub cfg: Config,
    ex: Expander,
    pub tab: Tab,
    pub langs: Vec<Language>,
    pub lang: usize,
    pub message: String,
    pub form: Option<Form>,
    job: Option<Job>,
    pub quit: bool,

    pub query: String,
    pub typing: bool,
    pub results: Vec<Entry>,
    pub selected: usize,
    pub scroll: u16,
    pub kanji: Vec<Kanji>,
    pub sentence: String,
    recorded: Option<(String, String)>,

    pub sessions: Vec<Session>,
    pub session_row: usize,
    /// Tracker and stats show every language when true.
    pub all_langs: bool,
    pub dicts: Vec<Dictionary>,
    pub lib_row: usize,
    pub lib_on_langs: bool,
    /// Key awaiting a second press to confirm a deletion.
    armed: Option<char>,

    pub word: Option<(String, String, String)>,
    pub day_kanji: Option<Kanji>,
    day: chrono::NaiveDate,
    pub weather: Weather,
    pub tick: u64,
    pub forest_scroll: i64,
    pub stat_view: usize,
    /// Lookup results belong to another language and need searching again.
    stale: bool,
    pub reviews: Option<Result<anki::ReviewStats, String>>,
    pub queued: usize,
}

impl App {
    pub fn new(db: Db, cfg: Config) -> Result<App> {
        let langs = db.languages()?;
        let current = db.get("lang")?;
        let lang = langs.iter().position(|l| Some(&l.code) == current.as_ref()).unwrap_or(0);
        let mut app = App {
            db,
            cfg,
            ex: Expander::default(),
            tab: Tab::Home,
            langs,
            lang,
            message: String::new(),
            form: None,
            job: None,
            quit: false,
            query: String::new(),
            typing: true,
            results: Vec::new(),
            selected: 0,
            scroll: 0,
            kanji: Vec::new(),
            sentence: String::new(),
            recorded: None,
            sessions: Vec::new(),
            session_row: 0,
            all_langs: false,
            dicts: Vec::new(),
            lib_row: 0,
            lib_on_langs: false,
            armed: None,
            word: None,
            day_kanji: None,
            day: today(),
            weather: Weather::Auto,
            tick: 0,
            forest_scroll: 0,
            stat_view: 0,
            stale: false,
            reviews: None,
            queued: 0,
        };
        app.weather = Weather::parse(&app.db.get("weather")?.unwrap_or_default());
        app.dicts = app.db.dictionaries()?;
        app.reload()?;
        Ok(app)
    }

    pub fn language(&self) -> &Language {
        &self.langs[self.lang.min(self.langs.len() - 1)]
    }

    pub fn code(&self) -> String {
        self.language().code.clone()
    }

    pub fn reload(&mut self) -> Result<()> {
        self.langs = self.db.languages()?;
        self.lang = self.lang.min(self.langs.len().saturating_sub(1));
        self.sessions = self.db.sessions()?;
        self.queued = anki::queued(&self.db)?;
        self.day = today();
        self.load_daily()
    }

    fn load_daily(&mut self) -> Result<()> {
        let d = lookup::daily(&self.db, &self.code(), &self.day.to_string())?;
        self.word = d.word;
        self.day_kanji = d.kanji;
        Ok(())
    }

    /// Sessions in the current tracker/stats scope.
    pub fn scoped(&self) -> Vec<&Session> {
        let code = &self.language().code;
        self.sessions.iter().filter(|s| self.all_langs || &s.lang == code).collect()
    }

    pub fn summary(&self) -> stats::Summary {
        stats::summarize(self.scoped(), today())
    }

    pub fn forest(&self) -> Forest {
        let days: std::collections::BTreeSet<_> = self.sessions.iter().map(|s| s.day).collect();
        Forest::new(days.len() as u32, self.cfg.forest.days_per_tree)
    }

    pub fn sky(&self) -> Weather {
        use chrono::Datelike;
        self.weather.resolve(self.day.month(), self.day.num_days_from_ce() as u64)
    }

    fn animated(&self) -> bool {
        matches!(self.tab, Tab::Home | Tab::Forest) && self.sky() != Weather::Clear && self.form.is_none()
    }

    /// Only touches what depends on the language, so it stays instant.
    fn cycle_language(&mut self, step: isize) -> Result<()> {
        self.lang = (self.lang as isize + step).rem_euclid(self.langs.len() as isize) as usize;
        self.db.set("lang", &self.code())?;
        self.session_row = 0;
        self.armed = None;
        self.sentence.clear();
        self.load_daily()?;
        self.stale = true;
        if self.tab == Tab::Lookup {
            self.search()?;
        }
        Ok(())
    }

    fn goto(&mut self, tab: Tab) {
        self.tab = tab;
        self.armed = None;
        self.message.clear();
        if tab == Tab::Lookup {
            self.typing = true;
            if self.stale {
                if let Err(e) = self.search() {
                    self.message = e.to_string();
                }
            }
        }
        if tab == Tab::Stats {
            self.job = Some(Job::AnkiStats);
        }
    }

    pub fn search(&mut self) -> Result<()> {
        self.stale = false;
        self.results = lookup::search(&self.db, &self.ex, &self.code(), &self.query)?;
        self.select(0)
    }

    fn select(&mut self, i: usize) -> Result<()> {
        self.selected = i.min(self.results.len().saturating_sub(1));
        self.scroll = 0;
        let term = self.results.get(self.selected).map(|e| e.term.clone());
        let code = self.code();
        self.kanji = match term {
            Some(t) => lookup::kanji(&self.db, &code, &t)?,
            None => lookup::kanji(&self.db, &code, &self.query)?,
        };
        Ok(())
    }

    /// Counts the selected word as looked up (once until a different word).
    fn record(&mut self) -> Result<()> {
        let Some(e) = self.results.get(self.selected) else { return Ok(()) };
        let k = (self.code(), e.term.clone());
        if self.recorded.as_ref() != Some(&k) {
            self.db.record_lookup(&k.0, &e.term, &e.reading)?;
            self.recorded = Some(k);
        }
        Ok(())
    }

    /// The sentence you set, or else the query if you pasted more than the word.
    pub fn context(&self) -> String {
        if !self.sentence.is_empty() {
            return self.sentence.clone();
        }
        match self.results.get(self.selected) {
            Some(e) if e.exact && self.query.trim().chars().count() > e.matched && e.matched > 0 => self.query.trim().to_string(),
            _ => String::new(),
        }
    }

    fn activities(&self) -> Vec<String> {
        if self.cfg.activities.is_empty() {
            vec!["Study".into()]
        } else {
            self.cfg.activities.clone()
        }
    }

    fn open_form(&mut self, kind: FormKind) {
        let picker = |label, choices: Vec<String>| Field { label, value: choices[0].clone(), choices };
        let name = self.language().name.clone();
        let (title, fields) = match kind {
            FormKind::Log => (
                format!("Log {name} study"),
                vec![
                    picker("Activity", self.activities()),
                    text_field("Minutes", ""),
                    text_field("Days ago", "0"),
                    text_field("Note", ""),
                ],
            ),
            FormKind::Timer => (format!("Start {name} timer"), vec![picker("Activity", self.activities())]),
            FormKind::Sentence => ("Sentence for the card".into(), vec![text_field("Sentence", self.context())]),
            FormKind::Import => (
                "Import dictionary".into(),
                vec![
                    text_field("File path", ""),
                    Field { label: "Language", value: self.code(), choices: self.langs.iter().map(|l| l.code.clone()).collect() },
                ],
            ),
            FormKind::Language => {
                let l = self.lib_on_langs.then(|| self.langs.get(self.lib_row)).flatten();
                (
                    if l.is_some() { "Edit language".into() } else { "Add language".into() },
                    vec![
                        text_field("Code (e.g. zh)", l.map_or("", |l| &l.code)),
                        text_field("Name", l.map_or("", |l| &l.name)),
                        text_field("Short label", l.map_or("", |l| &l.flag)),
                        text_field("Daily goal (min)", l.map_or("20".to_string(), |l| l.goal.to_string())),
                    ],
                )
            }
        };
        self.form = Some(Form { kind, title, fields, focus: 0, error: String::new() });
    }

    fn submit(&mut self, f: &Form) -> Result<()> {
        let v = |i: usize| f.fields[i].value.trim();
        match f.kind {
            FormKind::Log => {
                let minutes: u32 = v(1).parse().context("minutes must be a whole number")?;
                let ago: u64 = v(2).parse().context("days ago must be a whole number")?;
                let day = today().checked_sub_days(Days::new(ago)).context("date out of range")?;
                self.db.log_session(&self.code(), v(0), minutes, day, v(3))?;
                self.message = format!("Logged {} of {}", stats::hm(minutes), v(0));
            }
            FormKind::Timer => {
                self.db.start_timer(&self.code(), v(0))?;
                self.message = "Timer running. It keeps counting even if you quit.".into();
            }
            FormKind::Sentence => self.sentence = v(0).to_string(),
            FormKind::Import => {
                let raw = v(0).trim_matches(|c| c == '\'' || c == '"');
                let path = match (raw.strip_prefix("~/"), std::env::var_os("HOME")) {
                    (Some(rest), Some(home)) => PathBuf::from(home).join(rest),
                    _ => PathBuf::from(raw),
                };
                if !path.is_file() {
                    bail!("no file at {}", path.display());
                }
                self.message = "Importing… large dictionaries can take a minute".into();
                self.job = Some(Job::Import(path, v(1).to_string()));
            }
            FormKind::Language => {
                let goal: u32 = v(3).parse().context("daily goal must be a whole number")?;
                let label = if v(2).is_empty() { v(0) } else { v(2) };
                self.db.add_language(v(0), v(1), label, goal)?;
            }
        }
        self.reload()
    }

    fn form_key(&mut self, key: KeyEvent) {
        let Some(mut f) = self.form.take() else { return };
        let n = f.fields.len();
        match key.code {
            KeyCode::Esc => return,
            KeyCode::Tab | KeyCode::Down => f.focus = (f.focus + 1) % n,
            KeyCode::BackTab | KeyCode::Up => f.focus = (f.focus + n - 1) % n,
            KeyCode::Enter => match self.submit(&f) {
                Ok(()) => return,
                Err(e) => f.error = e.to_string(),
            },
            code => {
                let field = &mut f.fields[f.focus];
                if field.choices.is_empty() {
                    match code {
                        KeyCode::Char('u') if key.modifiers.contains(KeyModifiers::CONTROL) => field.value.clear(),
                        KeyCode::Char(c) if !key.modifiers.contains(KeyModifiers::CONTROL) => field.value.push(c),
                        KeyCode::Backspace => {
                            field.value.pop();
                        }
                        _ => {}
                    }
                } else if matches!(code, KeyCode::Left | KeyCode::Right | KeyCode::Char(' ')) {
                    let len = field.choices.len();
                    let i = field.choices.iter().position(|c| *c == field.value).unwrap_or(0);
                    let i = if code == KeyCode::Left { i + len - 1 } else { i + 1 };
                    field.value = field.choices[i % len].clone();
                }
            }
        }
        self.form = Some(f);
    }

    fn lookup_key(&mut self, key: KeyEvent) -> Result<bool> {
        let ctrl = key.modifiers.contains(KeyModifiers::CONTROL);
        match key.code {
            KeyCode::Down => self.select(self.selected + 1)?,
            KeyCode::Up => self.select(self.selected.saturating_sub(1))?,
            KeyCode::PageDown => self.scroll = self.scroll.saturating_add(5),
            KeyCode::PageUp => self.scroll = self.scroll.saturating_sub(5),
            KeyCode::Char('a') if ctrl => self.queue_mine()?,
            KeyCode::Char('s') if ctrl => self.open_form(FormKind::Sentence),
            _ if self.typing => match key.code {
                KeyCode::Enter => {
                    self.record()?;
                    self.typing = self.results.is_empty();
                }
                KeyCode::Esc => self.typing = false,
                KeyCode::Char('u') if ctrl => {
                    self.query.clear();
                    self.sentence.clear();
                    self.search()?;
                }
                KeyCode::Char(c) if !ctrl => {
                    self.query.push(c);
                    self.search()?;
                }
                KeyCode::Backspace => {
                    self.query.pop();
                    self.search()?;
                }
                _ => return Ok(false),
            },
            KeyCode::Char('/') | KeyCode::Char('i') => self.typing = true,
            KeyCode::Char('n') => {
                self.query.clear();
                self.sentence.clear();
                self.typing = true;
                self.search()?;
            }
            KeyCode::Char('j') => self.select(self.selected + 1)?,
            KeyCode::Char('k') => self.select(self.selected.saturating_sub(1))?,
            KeyCode::Char('a') => self.queue_mine()?,
            KeyCode::Char('s') => self.open_form(FormKind::Sentence),
            KeyCode::Enter => self.record()?,
            _ => return Ok(false),
        }
        Ok(true)
    }

    fn queue_mine(&mut self) -> Result<()> {
        if self.results.get(self.selected).is_some() {
            self.record()?;
            self.message = "Sending to Anki…".into();
            self.job = Some(Job::Mine);
        }
        Ok(())
    }

    fn toggle_timer(&mut self) -> Result<()> {
        if self.db.timer()?.is_none() {
            self.open_form(FormKind::Timer);
            return Ok(());
        }
        let m = self.db.stop_timer()?;
        self.message = if m == 0 { "Under 30 seconds, nothing logged".into() } else { format!("Logged {}", stats::hm(m)) };
        self.reload()
    }

    /// True on the second consecutive press of the same destructive key.
    fn confirm(&mut self, key: char, what: &str) -> bool {
        if self.armed == Some(key) {
            self.armed = None;
            true
        } else {
            self.armed = Some(key);
            self.message = format!("Press {key} again to {what}");
            false
        }
    }

    fn page_key(&mut self, c: KeyCode) -> Result<()> {
        use KeyCode::{Char, Down, Enter, Left, Right, Up};
        if !matches!(c, Char('d' | 'x' | 'c')) {
            self.armed = None;
        }
        match (self.tab, c) {
            (Tab::Home | Tab::Tracker, Char('a')) => self.open_form(FormKind::Log),
            (Tab::Home | Tab::Tracker, Char('t')) => self.toggle_timer()?,
            (Tab::Home | Tab::Tracker, Char('x')) => {
                if self.db.timer()?.is_some() && self.confirm('x', "discard the timer") {
                    self.db.unset("timer")?;
                    self.message = "Timer discarded".into();
                }
            }
            (Tab::Home | Tab::Forest, Char('w')) => {
                self.weather = self.weather.next();
                self.db.set("weather", self.weather.name())?;
                self.message = format!("Weather: {}", self.weather.name());
            }
            (Tab::Forest, Left | Char('h')) => self.forest_scroll += 9,
            (Tab::Forest, Right) => self.forest_scroll = (self.forest_scroll - 9).max(0),
            (Tab::Forest, KeyCode::End) => self.forest_scroll = 0,
            (Tab::Forest, KeyCode::Home) => self.forest_scroll = forest::max_scroll(&self.forest(), 20),
            (Tab::Stats, Left | Char('h')) => self.stat_view = (self.stat_view + STAT_VIEWS.len() - 1) % STAT_VIEWS.len(),
            (Tab::Stats, Right) => self.stat_view = (self.stat_view + 1) % STAT_VIEWS.len(),
            (Tab::Home, Enter) => {
                if let Some((term, ..)) = self.word.clone() {
                    self.goto(Tab::Lookup);
                    self.query = term;
                    self.search()?;
                    self.record()?;
                    self.typing = false;
                }
            }
            (Tab::Tracker | Tab::Stats, Char('f')) => {
                self.all_langs = !self.all_langs;
                self.session_row = 0;
            }
            (Tab::Tracker, Down | Char('j')) => {
                self.session_row = (self.session_row + 1).min(self.scoped().len().saturating_sub(1))
            }
            (Tab::Tracker, Up | Char('k')) => self.session_row = self.session_row.saturating_sub(1),
            (Tab::Tracker, Char('d')) => {
                let id = self.scoped().get(self.session_row).map(|s| s.id);
                if let Some(id) = id {
                    if self.confirm('d', "delete the selected session") {
                        self.db.delete_session(id)?;
                        self.message = "Session deleted".into();
                        self.reload()?;
                        self.session_row = self.session_row.min(self.scoped().len().saturating_sub(1));
                    }
                }
            }
            (Tab::Stats, Char('r')) => self.job = Some(Job::AnkiStats),
            (Tab::Library, Left | Right | Char('h')) => {
                self.lib_on_langs = !self.lib_on_langs;
                self.lib_row = 0;
            }
            (Tab::Library, Down | Char('j')) => {
                let len = if self.lib_on_langs { self.langs.len() } else { self.dicts.len() };
                self.lib_row = (self.lib_row + 1).min(len.saturating_sub(1));
            }
            (Tab::Library, Up | Char('k')) => self.lib_row = self.lib_row.saturating_sub(1),
            (Tab::Library, Char('i')) => self.open_form(FormKind::Import),
            (Tab::Library, Char('e')) if self.lib_on_langs => self.open_form(FormKind::Language),
            (Tab::Library, Char('n')) => {
                self.lib_on_langs = false;
                self.open_form(FormKind::Language);
            }
            (Tab::Library, Char('d')) => {
                if self.lib_on_langs {
                    let code = self.langs.get(self.lib_row).map(|l| l.code.clone());
                    if let Some(code) = code {
                        if self.confirm('d', "remove this language (history is kept)") {
                            self.db.remove_language(&code)?;
                            self.message = format!("Removed {code}");
                            self.reload()?;
                        }
                    }
                } else if let Some(id) = self.dicts.get(self.lib_row).map(|d| d.id) {
                    if self.confirm('d', "delete this dictionary") {
                        self.db.remove_dictionary(id)?;
                        self.dicts = self.db.dictionaries()?;
                        self.stale = true;
                        self.message = "Dictionary deleted".into();
                        self.reload()?;
                    }
                }
                self.lib_row = self.lib_row.saturating_sub(1);
            }
            (Tab::Library, Char('p')) => {
                self.message = "Sending queued cards…".into();
                self.job = Some(Job::Flush);
            }
            (Tab::Library, Char('c')) if self.queued > 0 && self.confirm('c', "throw away all queued cards") => {
                let n = anki::clear_queue(&self.db)?;
                self.message = format!("Dropped {n} queued cards");
                self.reload()?;
            }
            _ => {}
        }
        Ok(())
    }

    fn key(&mut self, key: KeyEvent) -> Result<()> {
        let ctrl = key.modifiers.contains(KeyModifiers::CONTROL);
        if ctrl && key.code == KeyCode::Char('c') {
            self.quit = true;
            return Ok(());
        }
        if self.form.is_some() {
            self.form_key(key);
            return Ok(());
        }
        match key.code {
            KeyCode::F(n @ 1..=6) => {
                self.goto(TABS[n as usize - 1].0);
                return Ok(());
            }
            KeyCode::Tab | KeyCode::BackTab => {
                let i = TABS.iter().position(|(t, _)| *t == self.tab).unwrap_or(0);
                let step = if key.code == KeyCode::Tab { 1 } else { TABS.len() - 1 };
                self.goto(TABS[(i + step) % TABS.len()].0);
                return Ok(());
            }
            KeyCode::Char('l') if ctrl => return self.cycle_language(1),
            _ => {}
        }
        if self.tab == Tab::Lookup && (self.lookup_key(key)? || self.typing) {
            return Ok(());
        }
        match key.code {
            KeyCode::Char('q') => self.quit = true,
            KeyCode::Char(c @ '1'..='6') => self.goto(TABS[c as usize - '1' as usize].0),
            KeyCode::Char('l') | KeyCode::Char(']') => self.cycle_language(1)?,
            KeyCode::Char('L') => self.cycle_language(-1)?,
            KeyCode::Char('[') => self.cycle_language(-1)?,
            code if self.tab != Tab::Lookup => self.page_key(code)?,
            _ => {}
        }
        Ok(())
    }

    fn paste(&mut self, text: &str) -> Result<()> {
        let clean: String = text.chars().map(|c| if c.is_control() { ' ' } else { c }).collect();
        let clean = clean.trim();
        if let Some(f) = &mut self.form {
            let field = &mut f.fields[f.focus];
            if field.choices.is_empty() {
                field.value.push_str(clean);
            }
        } else if self.tab == Tab::Lookup {
            self.typing = true;
            self.query.push_str(clean);
            self.search()?;
        }
        Ok(())
    }

    fn run_job(&mut self, job: Job) -> Result<()> {
        match job {
            Job::Mine => {
                let Some(e) = self.results.get(self.selected).cloned() else { return Ok(()) };
                let sentence = self.context();
                self.message = match anki::mine(&self.db, &self.cfg.anki, &self.code(), &e, &sentence)? {
                    anki::Outcome::Added => format!("Added {} to Anki", e.term),
                    anki::Outcome::Queued => format!("Anki is closed: {} queued (send from Library with p)", e.term),
                };
            }
            Job::Flush => {
                let (ok, bad) = anki::flush(&self.db, &self.cfg.anki.url)?;
                self.message = format!("Sent {ok} cards");
                if !bad.is_empty() {
                    self.message += &format!(", {} problems: {}", bad.len(), bad[0]);
                }
            }
            Job::Import(path, code) => {
                let r = formats::import(&self.db, &path, Some(&code))?;
                self.message = format!(
                    "Imported {}: {} terms, {} kanji, {} frequencies, {} pronunciations",
                    r.title, r.terms, r.kanji, r.freqs, r.notes
                );
                self.dicts = self.db.dictionaries()?;
                self.stale = true;
            }
            Job::AnkiStats => {
                self.reviews = Some(anki::review_stats(&self.cfg.anki.url).map_err(|e| e.to_string()));
                return Ok(());
            }
        }
        self.reload()
    }

    /// Handles one event. Errors end up in the status line, never crash the app.
    pub fn handle(&mut self, ev: Event) {
        let r = match ev {
            Event::Key(k) if k.kind != KeyEventKind::Release => self.key(k),
            Event::Paste(s) => self.paste(&s),
            _ => Ok(()),
        };
        if let Err(e) = r {
            self.message = format!("{e:#}");
        }
    }

    pub fn work(&mut self) {
        if let Some(job) = self.job.take() {
            if let Err(e) = self.run_job(job) {
                self.message = format!("{e:#}");
            }
        }
    }

    pub fn render(&self, f: &mut ratatui::Frame) {
        draw::draw(f, self);
    }
}

pub fn run(db: Db, cfg: Config) -> Result<()> {
    let mut app = App::new(db, cfg)?;
    let mut terminal = ratatui::init();
    let _ = execute!(std::io::stdout(), EnableBracketedPaste);
    let started = std::time::Instant::now();
    let result = (|| -> Result<()> {
        while !app.quit {
            terminal.draw(|f| app.render(f))?;
            if app.job.is_some() {
                app.work();
                continue;
            }
            // Animate the weather; otherwise wake once a second for the timer.
            let wait = if app.animated() { 130 } else { 1000 };
            if event::poll(Duration::from_millis(wait))? {
                // Handle everything already typed before drawing again.
                loop {
                    app.handle(event::read()?);
                    if app.quit || app.job.is_some() || !event::poll(Duration::ZERO)? {
                        break;
                    }
                }
            }
            app.tick = (started.elapsed().as_millis() / 130) as u64;
            if app.day != today() {
                app.reload()?;
            }
        }
        Ok(())
    })();
    let _ = execute!(std::io::stdout(), DisableBracketedPaste);
    ratatui::restore();
    result
}
