//! A study companion. It only ever grows: missing days makes it nap, nothing worse.

use crate::db::{today, Db};
use crate::stats::Summary;
use anyhow::Result;

pub struct Pet {
    pub name: String,
    pub xp: u32,
    pub level: u32,
    pub stage: &'static str,
    pub mood: &'static str,
    pub art: &'static [&'static str],
    /// XP at the start of this level and of the next one.
    pub floor: u32,
    pub next: u32,
}

/// Level n starts at 25·n·(n-1) XP.
fn floor(level: u32) -> u32 {
    25 * level * (level - 1)
}

pub fn level_for(xp: u32) -> u32 {
    (1..).take_while(|&l| floor(l) <= xp).last().unwrap_or(1)
}

fn art(level: u32, awake: bool) -> (&'static str, &'static [&'static str]) {
    match (level, awake) {
        (1, _) => ("egg", &["   .--.   ", "  /    \\  ", " |  ..  | ", "  \\    /  ", "   '--'   "]),
        (2..=4, true) => ("sprout", &["    \\|/   ", "   .---.  ", "  ( o o ) ", "   > ^ <  ", "    \" \"   "]),
        (2..=4, false) => ("sprout", &["    \\|/  z", "   .---.  ", "  ( - - ) ", "   > . <  ", "    \" \"   "]),
        (5..=9, true) => ("critter", &["  /\\___/\\ ", " (  o o  )", " (   w   )", "  )     ( ", " (__)_(__)"]),
        (5..=9, false) => ("critter", &["  /\\___/\\z", " (  - -  )", " (   w   )", "  )     ( ", " (__)_(__)"]),
        (_, true) => ("sage", &["   _/^\\_  ", "  /\\___/\\ ", " ( [o]-[o])", " (   w   )", " /|_____|\\"]),
        (_, false) => ("sage", &["   _/^\\_ z", "  /\\___/\\ ", " ( [-]-[-])", " (   w   )", " /|_____|\\"]),
    }
}

/// 1 XP per minute studied, 1 per lookup (up to 30 a day), 5 per mined card.
pub fn load(db: &Db, all: &Summary) -> Result<Pet> {
    let lookups: u32 =
        db.conn.query_row("SELECT COALESCE(SUM(MIN(n,30)),0) FROM (SELECT COUNT(*) n FROM lookups GROUP BY day)", [], |r| {
            r.get(0)
        })?;
    let cards: u32 = db.conn.query_row("SELECT COUNT(*) FROM cards", [], |r| r.get(0))?;
    let xp = all.total + lookups + cards * 5;
    let level = level_for(xp);
    let yesterday = today().pred_opt().is_some_and(|y| all.by_day.contains_key(&y));
    let (mood, awake) = if all.today > 0 {
        ("delighted: you studied today", true)
    } else if yesterday {
        ("waiting to see what you'll read today", true)
    } else {
        ("napping until your next session", false)
    };
    let (stage, art) = art(level, awake);
    Ok(Pet {
        name: db.get("pet_name")?.unwrap_or_else(|| "Mochi".into()),
        xp,
        level,
        stage,
        mood,
        art,
        floor: floor(level),
        next: floor(level + 1),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn levels() {
        assert_eq!(level_for(0), 1);
        assert_eq!(level_for(49), 1);
        assert_eq!(level_for(50), 2);
        assert_eq!(level_for(150), 3);
    }
}
