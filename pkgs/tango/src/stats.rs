use crate::db::{Db, Session};
use anyhow::Result;
use chrono::{Datelike, Days, NaiveDate};
use std::collections::{BTreeMap, BTreeSet, HashMap};

#[derive(Debug, Default)]
pub struct Summary {
    pub total: u32,
    pub today: u32,
    pub week: u32,
    pub month: u32,
    pub streak: u32,
    pub longest: u32,
    pub active_days: u32,
    pub last_week: u32,
    pub sessions: u32,
    pub month_days: u32,
    pub best_day: Option<(NaiveDate, u32)>,
    pub by_day: BTreeMap<NaiveDate, u32>,
    pub by_language: Vec<(String, u32)>,
    pub by_activity: Vec<(String, u32)>,
    pub by_weekday: [u32; 7],
}

/// (current, longest). A streak stays alive until a whole day is missed.
pub fn streaks(days: &BTreeSet<NaiveDate>, today: NaiveDate) -> (u32, u32) {
    let (mut longest, mut run, mut prev) = (0, 0, None::<NaiveDate>);
    for &d in days {
        run = if prev.and_then(|p| p.succ_opt()) == Some(d) { run + 1 } else { 1 };
        longest = longest.max(run);
        prev = Some(d);
    }
    let alive = prev.is_some_and(|p| p == today || p.succ_opt() == Some(today));
    (if alive { run } else { 0 }, longest)
}

fn ranked(m: HashMap<String, u32>) -> Vec<(String, u32)> {
    let mut v: Vec<_> = m.into_iter().collect();
    v.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    v
}

pub fn summarize<'a>(sessions: impl IntoIterator<Item = &'a Session>, today: NaiveDate) -> Summary {
    let mut s = Summary::default();
    let (mut langs, mut acts) = (HashMap::new(), HashMap::new());
    let week_start = today - Days::new(today.weekday().num_days_from_monday() as u64);
    let month_start = today - Days::new(29);
    for x in sessions {
        s.total += x.minutes;
        s.sessions += 1;
        if x.day < week_start && x.day >= week_start - Days::new(7) {
            s.last_week += x.minutes;
        }
        if x.day == today {
            s.today += x.minutes;
        }
        if x.day >= week_start {
            s.week += x.minutes;
        }
        if x.day >= month_start {
            s.month += x.minutes;
        }
        *s.by_day.entry(x.day).or_insert(0) += x.minutes;
        *langs.entry(x.lang.clone()).or_insert(0) += x.minutes;
        *acts.entry(x.activity.clone()).or_insert(0) += x.minutes;
        s.by_weekday[x.day.weekday().num_days_from_monday() as usize] += x.minutes;
    }
    let days: BTreeSet<_> = s.by_day.keys().copied().collect();
    (s.streak, s.longest) = streaks(&days, today);
    s.active_days = days.len() as u32;
    s.month_days = days.iter().filter(|&&d| d >= month_start).count() as u32;
    s.best_day = s.by_day.iter().max_by_key(|(_, &m)| m).map(|(&d, &m)| (d, m));
    s.by_language = ranked(langs);
    s.by_activity = ranked(acts);
    s
}

pub fn hm(minutes: u32) -> String {
    match (minutes / 60, minutes % 60) {
        (0, m) => format!("{m}m"),
        (h, 0) => format!("{h}h"),
        (h, m) => format!("{h}h {m:02}m"),
    }
}

#[derive(Debug, Default)]
pub struct Words {
    pub lookups: u32,
    pub unique: u32,
    pub cards: u32,
    /// Words you keep looking up: good candidates for a card.
    pub repeat: Vec<(String, u32)>,
    pub recent: Vec<String>,
}

pub fn words(db: &Db, lang: &str) -> Result<Words> {
    let c = &db.conn;
    let (lookups, unique) =
        c.query_row("SELECT COUNT(*), COUNT(DISTINCT term) FROM lookups WHERE lang=?1", [lang], |r| Ok((r.get(0)?, r.get(1)?)))?;
    let cards = c.query_row("SELECT COUNT(*) FROM cards WHERE lang=?1", [lang], |r| r.get(0))?;
    let mut st = c.prepare(
        "SELECT term, COUNT(*) n FROM lookups WHERE lang=?1 AND term NOT IN (SELECT term FROM cards WHERE lang=?1)
         GROUP BY term HAVING n>1 ORDER BY n DESC, MAX(id) DESC LIMIT 8",
    )?;
    let repeat = st.query_map([lang], |r| Ok((r.get(0)?, r.get(1)?)))?.collect::<rusqlite::Result<_>>()?;
    let mut st = c.prepare("SELECT term FROM lookups WHERE lang=?1 GROUP BY term ORDER BY MAX(id) DESC LIMIT 8")?;
    let recent = st.query_map([lang], |r| r.get(0))?.collect::<rusqlite::Result<_>>()?;
    Ok(Words { lookups, unique, cards, repeat, recent })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(n: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 12, n).unwrap()
    }

    #[test]
    fn streak_rules() {
        let days: BTreeSet<_> = [1, 2, 3, 5, 6].map(d).into_iter().collect();
        assert_eq!(streaks(&days, d(6)), (2, 3));
        assert_eq!(streaks(&days, d(7)), (2, 3));
        assert_eq!(streaks(&days, d(8)), (0, 3));
        assert_eq!(streaks(&BTreeSet::new(), d(1)), (0, 0));
    }

    #[test]
    fn formatting() {
        assert_eq!(hm(5), "5m");
        assert_eq!(hm(120), "2h");
        assert_eq!(hm(65), "1h 05m");
    }
}
