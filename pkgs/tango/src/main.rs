use anyhow::{bail, Context, Result};
use chrono::Days;
use clap::{Parser, Subcommand};
use std::io::Write;
use std::path::PathBuf;
use tango::db::{today, Db};
use tango::lang::Expander;
use tango::{anki, config, formats, lookup, stats, ui};

#[derive(Parser)]
#[command(name = "tango", version, about = "Terminal language-learning helper. Run with no arguments for the interface.")]
struct Cli {
    /// Language code (defaults to the one last selected)
    #[arg(short, long, global = true)]
    lang: Option<String>,
    #[command(subcommand)]
    command: Option<Cmd>,
}

#[derive(Subcommand)]
enum Cmd {
    /// Look up a word or the start of a sentence
    Lookup { word: String },
    /// Send the best match for a word to Anki
    Add {
        word: String,
        #[arg(short, long, default_value = "")]
        sentence: String,
    },
    /// Log study time
    Log {
        minutes: u32,
        #[arg(default_value = "Reading")]
        activity: String,
        #[arg(long, default_value_t = 0)]
        days_ago: u64,
        #[arg(long, default_value = "")]
        note: String,
    },
    /// Control the study timer
    #[command(subcommand)]
    Timer(TimerCmd),
    /// One line with streak and progress, for a status bar
    Status {
        /// Print Waybar custom-module JSON
        #[arg(long)]
        waybar: bool,
    },
    /// Manage dictionaries
    #[command(subcommand)]
    Dict(DictCmd),
    /// Manage languages
    #[command(subcommand, name = "lang")]
    Language(LangCmd),
    /// Anki helpers
    #[command(subcommand)]
    Anki(AnkiCmd),
    /// Print all sessions as CSV
    Export,
    /// Show where config and data are stored
    Paths,
}

#[derive(Subcommand)]
enum TimerCmd {
    Start {
        #[arg(default_value = "Reading")]
        activity: String,
    },
    Stop,
}

#[derive(Subcommand)]
enum DictCmd {
    /// Import dictionaries: Yomitan zip, StarDict .ifo, .dsl, Wiktionary .jsonl, TSV/CSV, CC-CEDICT
    Import {
        #[arg(required = true)]
        files: Vec<PathBuf>,
    },
    List,
    Remove {
        id: i64,
    },
}

#[derive(Subcommand)]
enum LangCmd {
    /// Add a language, or update an existing one
    Add {
        code: String,
        name: String,
        #[arg(long = "label", alias = "flag", default_value = "")]
        flag: String,
        #[arg(long, default_value_t = 20)]
        goal: u32,
    },
    List,
    Remove {
        code: String,
    },
}

#[derive(Subcommand)]
enum AnkiCmd {
    /// List your decks, note types and their fields
    Info,
    /// Send queued cards
    Flush,
}

fn csv(s: &str) -> String {
    format!("\"{}\"", s.replace('"', "\"\""))
}

fn main() -> std::process::ExitCode {
    match run() {
        Ok(()) => std::process::ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("tango: {e:#}");
            std::process::ExitCode::FAILURE
        }
    }
}

fn run() -> Result<()> {
    let cli = Cli::parse();
    if let Some(Cmd::Paths) = cli.command {
        println!("config  {}\ndata    {}", config::config_path()?.display(), config::db_path()?.display());
        return Ok(());
    }
    let db = Db::open(&config::db_path()?)?;
    let cfg = config::load()?;
    // An explicit -l is validated; dictionary import may instead use the zip's own language.
    let explicit = cli.lang.as_deref().map(|c| db.language(c).map(|l| l.code)).transpose()?;
    let language = || -> Result<String> {
        if let Some(c) = &explicit {
            return Ok(c.clone());
        }
        let langs = db.languages()?;
        let saved = db.get("lang")?;
        let l = langs.iter().find(|l| Some(&l.code) == saved.as_ref()).or(langs.first());
        Ok(l.context("no languages configured")?.code.clone())
    };
    let mut out = std::io::stdout().lock();

    let Some(command) = cli.command else {
        drop(out);
        if let Some(c) = &explicit {
            db.set("lang", c)?;
        }
        return ui::run(db, cfg);
    };
    match command {
        Cmd::Lookup { word } => {
            let code = language()?;
            let found = lookup::search(&db, &Expander::default(), &code, &word)?;
            if found.is_empty() {
                bail!("nothing found for '{word}' in {code}");
            }
            db.record_lookup(&code, &found[0].term, &found[0].reading)?;
            for e in found.iter().filter(|e| e.exact || !found[0].exact).take(5) {
                writeln!(out, "\n{}  【{}】", e.term, e.reading)?;
                if let Some(from) = &e.inflected_from {
                    writeln!(out, "  matched from {from}")?;
                }
                for (dict, gloss) in &e.senses {
                    writeln!(out, "  [{dict}]")?;
                    for l in gloss.lines() {
                        // Dictionary text is untrusted: don't let it drive the terminal.
                        let l: String = l.chars().filter(|c| !c.is_control()).collect();
                        writeln!(out, "    {l}")?;
                    }
                }
            }
        }
        Cmd::Add { word, sentence } => {
            let code = language()?;
            let found = lookup::search(&db, &Expander::default(), &code, &word)?;
            let e = found.iter().find(|e| e.exact).with_context(|| format!("no exact match for '{word}'"))?;
            db.record_lookup(&code, &e.term, &e.reading)?;
            match anki::mine(&db, &cfg.anki, &code, e, &sentence)? {
                anki::Outcome::Added => writeln!(out, "added {} to Anki", e.term)?,
                anki::Outcome::Queued => writeln!(out, "Anki is closed: queued {} (run `tango anki flush` later)", e.term)?,
            }
        }
        Cmd::Log { minutes, activity, days_ago, note } => {
            let day = today().checked_sub_days(Days::new(days_ago)).context("date out of range")?;
            db.log_session(&language()?, &activity, minutes, day, &note)?;
            writeln!(out, "logged {} of {activity} on {day}", stats::hm(minutes))?;
        }
        Cmd::Timer(TimerCmd::Start { activity }) => {
            db.start_timer(&language()?, &activity)?;
            writeln!(out, "timer started: {activity}")?;
        }
        Cmd::Timer(TimerCmd::Stop) => writeln!(out, "logged {}", stats::hm(db.stop_timer()?))?,
        Cmd::Status { waybar } => {
            let l = db.language(&language()?)?;
            let sessions = db.sessions()?;
            let s = stats::summarize(sessions.iter().filter(|s| s.lang == l.code), today());
            let running = if db.timer()?.is_some() { "● " } else { "" };
            let text = format!("{running}{} 🔥{} {}/{}", l.flag, s.streak, stats::hm(s.today), stats::hm(l.goal));
            if waybar {
                let tooltip = format!("{}: week {}, total {}", l.name, stats::hm(s.week), stats::hm(s.total));
                let class = if s.today >= l.goal { "done" } else { "pending" };
                writeln!(out, "{}", serde_json::json!({"text": text, "tooltip": tooltip, "class": class}))?;
            } else {
                writeln!(out, "{text}")?;
            }
        }
        Cmd::Dict(DictCmd::Import { files }) => {
            for f in files {
                writeln!(out, "importing {}…", f.display())?;
                let r = formats::import(&db, &f, explicit.as_deref())?;
                writeln!(out, "  {} [{}]: {} terms, {} kanji, {} frequencies", r.title, r.lang, r.terms, r.kanji, r.freqs)?;
            }
        }
        Cmd::Dict(DictCmd::List) => {
            for d in db.dictionaries()? {
                writeln!(out, "{:>3}  [{}] {}  ({} terms, {} kanji, {} freq)", d.id, d.lang, d.title, d.terms, d.kanji, d.freqs)?;
            }
        }
        Cmd::Dict(DictCmd::Remove { id }) => db.remove_dictionary(id)?,
        Cmd::Language(LangCmd::Add { code, name, flag, goal }) => {
            let label = if flag.is_empty() { code.clone() } else { flag };
            db.add_language(&code, &name, &label, goal)?
        }
        Cmd::Language(LangCmd::List) => {
            for l in db.languages()? {
                writeln!(out, "{:<4} {}", l.flag, l.name)?;
            }
        }
        Cmd::Language(LangCmd::Remove { code }) => db.remove_language(&code)?,
        Cmd::Anki(AnkiCmd::Info) => {
            let call = |action, params| anki::invoke(&cfg.anki.url, action, params);
            let names = |v: serde_json::Value| -> Vec<String> {
                v.as_array().into_iter().flatten().filter_map(|x| x.as_str().map(String::from)).collect()
            };
            writeln!(out, "Decks:")?;
            for d in names(call("deckNames", serde_json::Value::Null)?) {
                writeln!(out, "  {d}")?;
            }
            writeln!(out, "Note types:")?;
            for m in names(call("modelNames", serde_json::Value::Null)?) {
                let fields = names(call("modelFieldNames", serde_json::json!({"modelName": m}))?);
                writeln!(out, "  {m}: {}", fields.join(", "))?;
            }
        }
        Cmd::Anki(AnkiCmd::Flush) => {
            let (ok, bad) = anki::flush(&db, &cfg.anki.url)?;
            writeln!(out, "sent {ok} cards")?;
            for b in bad {
                writeln!(out, "  {b}")?;
            }
        }
        Cmd::Export => {
            writeln!(out, "date,language,activity,minutes,note")?;
            for s in db.sessions()?.into_iter().rev() {
                writeln!(out, "{},{},{},{},{}", s.day, csv(&s.lang), csv(&s.activity), s.minutes, csv(&s.note))?;
            }
        }
        Cmd::Paths => unreachable!("handled above"),
    }
    Ok(())
}
