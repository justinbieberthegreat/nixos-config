use super::{App, Tab, STAT_VIEWS, TABS};
use crate::db::today;
use crate::forest;
use crate::stats::{self, hm};
use chrono::{Datelike, Days, Local, NaiveDate};
use ratatui::layout::{Constraint, Flex, Layout, Rect};
use ratatui::style::{Color, Modifier, Style, Stylize};
use ratatui::text::{Line, Span, Text};
use ratatui::widgets::{Block, BorderType, Clear, List, ListItem, ListState, Paragraph, Wrap};
use ratatui::Frame;

// Taken from a misty pine forest: fog, sage, moss and wet bark.
const TEXT: Color = Color::Rgb(197, 201, 188);
const ACCENT: Color = Color::Rgb(163, 181, 154);
const GOOD: Color = Color::Rgb(125, 158, 112);
const BRIGHT: Color = Color::Rgb(178, 204, 156);
const DIM: Color = Color::Rgb(104, 117, 105);
const WARN: Color = Color::Rgb(188, 178, 138);
const INFO: Color = Color::Rgb(139, 163, 160);
const NIGHT: Color = Color::Rgb(22, 31, 26);

/// Terminals without right-to-left support need Arabic joined and reordered.
fn shown(app: &App, s: &str) -> String {
    let arabic = s.chars().any(|c| ('\u{600}'..='\u{6ff}').contains(&c));
    if !arabic || !app.cfg.display.arabic_shaping {
        return s.to_string();
    }
    let shaped = ar_reshaper::ArabicReshaper::default().reshape(s);
    let info = unicode_bidi::BidiInfo::new(&shaped, None);
    info.paragraphs.iter().map(|p| info.reorder_line(p, p.range.clone()).into_owned()).collect()
}

fn panel(title: &str) -> Block<'_> {
    Block::bordered()
        .border_type(BorderType::Rounded)
        .border_style(Style::new().fg(DIM))
        .title(Span::styled(format!(" {title} "), Style::new().fg(ACCENT).bold()))
}

fn bar(value: u32, max: u32, width: usize) -> String {
    let filled = (value as u64 * width as u64 / max.max(1) as u64).min(width as u64) as usize;
    let filled = if value > 0 { filled.max(1) } else { 0 };
    format!("{}{}", "█".repeat(filled), "·".repeat(width.saturating_sub(filled)))
}

fn dim(s: impl Into<String>) -> Line<'static> {
    Line::from(Span::styled(s.into(), Style::new().fg(DIM)))
}

fn para<'a>(f: &mut Frame, area: Rect, title: &str, lines: Vec<Line<'a>>) {
    f.render_widget(Paragraph::new(lines).wrap(Wrap { trim: false }).block(panel(title)), area);
}

fn list(f: &mut Frame, area: Rect, title: &str, items: Vec<ListItem>, selected: Option<usize>) {
    let mut state = ListState::default().with_selected(selected);
    let l = List::new(items)
        .block(panel(title))
        .highlight_style(Style::new().add_modifier(Modifier::REVERSED))
        .highlight_symbol("▸ ");
    f.render_stateful_widget(l, area, &mut state);
}

pub fn draw(f: &mut Frame, app: &App) {
    f.render_widget(ratatui::widgets::Block::new().style(Style::new().fg(TEXT)), f.area());
    let [head, body, status, help] =
        Layout::vertical([Constraint::Length(1), Constraint::Min(0), Constraint::Length(1), Constraint::Length(2)])
            .areas(f.area());
    header(f, head, app);
    match app.tab {
        Tab::Home => home(f, body, app),
        Tab::Lookup => lookup(f, body, app),
        Tab::Tracker => tracker(f, body, app),
        Tab::Stats => statistics(f, body, app),
        Tab::Forest => woods(f, body, app),
        Tab::Library => library(f, body, app),
    }
    f.render_widget(Paragraph::new(app.message.as_str()).fg(WARN), status);
    let keys = match app.tab {
        Tab::Home => "a log · t timer · x discard timer · Enter open word · w weather · l/L language · q quit",
        Tab::Lookup if app.typing => {
            "type or paste · ↑↓ pick · Enter done · ^A to Anki · ^S sentence · ^U clear · ^L language · Tab next"
        }
        Tab::Lookup => "/ edit · n new · j/k pick · a to Anki · s sentence · PgUp/PgDn scroll · l/L language · q quit",
        Tab::Tracker => "a log · t timer · f one/all languages · j/k pick · d delete · l/L language · q quit",
        Tab::Stats => "←→ view · f one/all languages · r refresh Anki · l/L language · q quit",
        Tab::Forest => "←→ walk · Home oldest · End newest · w weather · q quit",
        Tab::Library => {
            "i import · n add language · e edit · ←→ switch panel · j/k pick · d delete · p send queue · c drop queue"
        }
    };
    f.render_widget(Paragraph::new(dim(keys)).wrap(Wrap { trim: true }), help);
    if app.form.is_some() {
        form(f, app);
    }
}

fn header(f: &mut Frame, area: Rect, app: &App) {
    let mut spans = vec![Span::styled(" tango ", Style::new().fg(NIGHT).bg(ACCENT).bold()), Span::raw(" ")];
    for (tab, name) in TABS.iter() {
        let style = if *tab == app.tab { Style::new().fg(ACCENT).bold() } else { Style::new().fg(DIM) };
        spans.push(Span::styled(name.to_string(), style));
        spans.push(Span::raw("  "));
    }
    let l = app.language();
    let mut right = format!("{} · {} ", l.flag, l.name);
    if let Ok(Some(t)) = app.db.timer() {
        let s = (Local::now().timestamp() - t.started).max(0);
        right = format!("● {}:{:02}:{:02}  {right}", s / 3600, s / 60 % 60, s % 60);
    }
    let width = Line::from(right.as_str()).width() as u16;
    let [a, b] = Layout::horizontal([Constraint::Min(0), Constraint::Length(width)]).areas(area);
    f.render_widget(Paragraph::new(Line::from(spans)), a);
    f.render_widget(Paragraph::new(right).fg(GOOD), b);
}

fn scene(f: &mut Frame, area: Rect, app: &App, title: &str, scroll: i64) {
    let block = panel(title);
    let inner = block.inner(area);
    f.render_widget(block, area);
    forest::render(f.buffer_mut(), inner, &app.forest(), app.sky(), scroll, app.tick);
}

fn forest_title(app: &App) -> String {
    let t = app.forest();
    let left = t.per_tree - t.progress;
    format!("Forest · {} trees · next in {left} study day{} · {}", t.trees, if left == 1 { "" } else { "s" }, app.sky().name())
}

fn woods(f: &mut Frame, area: Rect, app: &App) {
    let most = forest::max_scroll(&app.forest(), area.width.saturating_sub(2));
    scene(f, area, app, &forest_title(app), app.forest_scroll.min(most));
}

fn home(f: &mut Frame, area: Rect, app: &App) {
    let [top, bottom] = Layout::vertical([Constraint::Percentage(46), Constraint::Min(10)]).areas(area);
    scene(f, top, app, &forest_title(app), 0);
    let [goals, right] = Layout::horizontal([Constraint::Percentage(52), Constraint::Percentage(48)]).areas(bottom);

    let mut lines = Vec::new();
    if let Ok(Some(t)) = app.db.timer() {
        lines.push(Line::from(format!("● timing {} ({})", t.activity, t.lang)).fg(BRIGHT));
    }
    let width = (goals.width as usize).saturating_sub(24).clamp(4, 24);
    for (i, l) in app.langs.iter().enumerate() {
        let s = stats::summarize(app.sessions.iter().filter(|s| s.lang == l.code), today());
        let current = i == app.lang;
        let done = l.goal > 0 && s.today >= l.goal;
        lines.push(Line::from(vec![
            Span::from(if current { "▸ " } else { "  " }).fg(ACCENT),
            Span::from(format!("{:<3}", l.flag)).bold().fg(if current { ACCENT } else { TEXT }),
            Span::from(bar(s.today, l.goal, width)).fg(if done { BRIGHT } else { GOOD }),
            Span::from(format!(" {:>6}", hm(s.today))),
            Span::from(format!("  {}d", s.streak)).fg(if s.streak > 0 { WARN } else { DIM }),
        ]));
    }
    if app.queued > 0 {
        lines.push(Line::from(format!("{} cards waiting for Anki", app.queued)).fg(WARN));
    }
    // Keep the selected language visible on short screens.
    let rows = goals.height.saturating_sub(2) as usize;
    let skip = (app.lang + 2).saturating_sub(rows) as u16;
    f.render_widget(Paragraph::new(lines).scroll((skip, 0)).block(panel("Today · bar, time, streak")), goals);

    let kanji_height = if app.day_kanji.is_some() { 5 } else { 0 };
    let [word, kanji] = Layout::vertical([Constraint::Min(0), Constraint::Length(kanji_height)]).areas(right);
    let lines = match &app.word {
        Some((term, reading, gloss)) => {
            let mut v = vec![Line::from(shown(app, term)).bold().fg(ACCENT)];
            if reading != term {
                v.push(Line::from(shown(app, reading)).fg(GOOD));
            }
            v.extend(gloss.lines().map(|l| Line::from(shown(app, l))));
            v
        }
        None => vec![Line::from("No dictionary for this language yet."), dim("Library (6) → i to import one.")],
    };
    para(f, word, "Word of the day", lines);
    if let Some(k) = &app.day_kanji {
        para(
            f,
            kanji,
            "Character of the day",
            vec![
                Line::from(format!("{}  {}", k.ch, k.meanings)).fg(ACCENT),
                Line::from(format!("on   {}", k.onyomi)),
                Line::from(format!("kun  {}", k.kunyomi)),
            ],
        );
    }
}

fn lookup(f: &mut Frame, area: Rect, app: &App) {
    let [input, main] = Layout::vertical([Constraint::Length(3), Constraint::Min(0)]).areas(area);
    let mut title = "Search".to_string();
    if app.code() == "ja" {
        if let Some(k) = crate::lang::romaji_to_hiragana(&app.query) {
            title = format!("Search · {k}");
        }
    }
    let width = input.width.saturating_sub(3) as usize;
    let full = Line::from(app.query.as_str()).width();
    let offset = full.saturating_sub(width) as u16;
    let mut block = panel(&title);
    if app.typing {
        block = block.border_style(Style::new().fg(ACCENT));
    }
    f.render_widget(Paragraph::new(shown(app, &app.query)).scroll((0, offset)).block(block), input);
    if app.typing && app.form.is_none() {
        f.set_cursor_position((input.x + 1 + full.min(width) as u16, input.y + 1));
    }

    let [left, right] = Layout::horizontal([Constraint::Percentage(32), Constraint::Percentage(68)]).areas(main);
    let items = app
        .results
        .iter()
        .map(|e| {
            let mut s = vec![Span::from(shown(app, &e.term)).bold()];
            if e.reading != e.term {
                s.push(Span::from(format!(" {}", shown(app, &e.reading))).fg(GOOD));
            }
            if !e.exact {
                s.push(Span::from(" …").fg(DIM));
            }
            ListItem::new(Line::from(s))
        })
        .collect();
    list(f, left, &format!("Results ({})", app.results.len()), items, (!app.results.is_empty()).then_some(app.selected));

    let mut lines: Vec<Line> = Vec::new();
    if let Some(e) = app.results.get(app.selected) {
        lines.push(Line::from(vec![
            Span::from(shown(app, &e.term)).bold().fg(ACCENT),
            Span::from(format!("  {}", shown(app, &e.reading))).fg(GOOD),
        ]));
        if let Some(from) = &e.inflected_from {
            lines.push(dim(format!("matched from {from}")));
        }
        if let Some(r) = e.frequency {
            lines.push(dim(format!("frequency rank {r}")));
        }
        if !e.notes.is_empty() {
            lines.push(Line::from(e.notes.join(" · ")).fg(INFO));
        }
        let context = app.context();
        if !context.is_empty() {
            lines.push(Line::from(format!("card sentence: {}", shown(app, &context))).fg(WARN));
        }
        for (dict, gloss) in &e.senses {
            lines.push(Line::default());
            lines.push(Line::from(dict.clone()).fg(INFO));
            lines.extend(gloss.lines().map(|l| Line::from(shown(app, l))));
        }
    } else if app.dicts.iter().all(|d| d.lang != app.code()) {
        lines.push(Line::from("No dictionary imported for this language."));
        lines.push(dim("Library (F6) → i"));
    } else if !app.query.is_empty() {
        lines.push(dim("Nothing found."));
    }
    if !app.kanji.is_empty() {
        lines.push(Line::default());
        lines.push(Line::from("Characters").fg(INFO));
        for k in &app.kanji {
            lines.push(Line::from(vec![Span::from(format!("{} ", k.ch)).bold(), Span::from(k.meanings.clone())]));
            lines.push(dim(format!("   {}  {}", k.onyomi, k.kunyomi)));
        }
    }
    f.render_widget(
        Paragraph::new(Text::from(lines)).wrap(Wrap { trim: false }).scroll((app.scroll, 0)).block(panel("Entry")),
        right,
    );
}

fn heat(minutes: u32, goal: u32) -> Span<'static> {
    let goal = goal.max(1);
    let (ch, color) = match minutes {
        0 => ("· ", DIM),
        m if m * 2 < goal => ("░░", GOOD),
        m if m < goal => ("▒▒", GOOD),
        m if m < goal * 2 => ("▓▓", GOOD),
        _ => ("██", BRIGHT),
    };
    Span::styled(ch, Style::new().fg(color))
}

fn heatmap(width: u16, s: &stats::Summary, goal: u32, today: NaiveDate) -> Vec<Line<'static>> {
    let weeks = ((width.saturating_sub(6) / 2) as u64).clamp(1, 53);
    let monday = today - Days::new(today.weekday().num_days_from_monday() as u64);
    let start = monday - Days::new((weeks - 1) * 7);
    let mut months = vec![b' '; (weeks * 2) as usize];
    let (mut last, mut free) = (0, 0);
    for w in 0..weeks {
        let d = start + Days::new(w * 7);
        let at = (w * 2) as usize;
        if d.month() != last {
            last = d.month();
            if at >= free && at + 3 <= months.len() {
                months[at..at + 3].copy_from_slice(d.format("%b").to_string().as_bytes());
                free = at + 4;
            }
        }
    }
    let mut lines = vec![dim(format!("    {}", String::from_utf8_lossy(&months)))];
    for (row, name) in ["Mon", "", "Wed", "", "Fri", "", "Sun"].iter().enumerate() {
        let mut spans = vec![Span::styled(format!("{name:<4}"), Style::new().fg(DIM))];
        for w in 0..weeks {
            let d = start + Days::new(w * 7 + row as u64);
            spans.push(if d > today { Span::raw("  ") } else { heat(s.by_day.get(&d).copied().unwrap_or(0), goal) });
        }
        lines.push(Line::from(spans));
    }
    lines
}

fn scope_name(app: &App) -> String {
    if app.all_langs {
        "all languages".into()
    } else {
        app.language().name.clone()
    }
}

fn tracker(f: &mut Frame, area: Rect, app: &App) {
    let [map, log] = Layout::vertical([Constraint::Length(12), Constraint::Min(0)]).areas(area);
    let s = app.summary();
    let goal = if app.all_langs { app.langs.iter().map(|l| l.goal).sum() } else { app.language().goal };
    let mut lines = heatmap(map.width.saturating_sub(2), &s, goal, today());
    lines.push(Line::default());
    lines.push(Line::from(vec![
        Span::from(format!("🔥 streak {}  ", s.streak)).fg(WARN).bold(),
        Span::from(format!("longest {} · today {} · week {} · total {}", s.longest, hm(s.today), hm(s.week), hm(s.total))),
    ]));
    f.render_widget(Paragraph::new(lines).block(panel(&format!("Heatmap · {}", scope_name(app)))), map);

    let sessions = app.scoped();
    let items = sessions
        .iter()
        .map(|x| {
            let flag = app.langs.iter().find(|l| l.code == x.lang).map_or(x.lang.clone(), |l| l.flag.clone());
            ListItem::new(Line::from(vec![
                Span::from(format!("{}  {flag} ", x.day.format("%a %d %b %Y"))),
                Span::from(format!("{:>7}  ", hm(x.minutes))).fg(GOOD),
                Span::from(format!("{}  ", x.activity)),
                Span::from(x.note.clone()).fg(DIM),
            ]))
        })
        .collect();
    list(f, log, "Sessions", items, (!sessions.is_empty()).then_some(app.session_row));
}

fn chart(rows: &[(String, u32)], width: usize) -> Vec<Line<'static>> {
    let max = rows.iter().map(|r| r.1).max().unwrap_or(0);
    if max == 0 {
        return vec![dim("Nothing logged yet.")];
    }
    rows.iter()
        .map(|(name, v)| {
            let filled = if *v == 0 { 0 } else { (*v as usize * width / max as usize).max(1) };
            Line::from(vec![
                Span::raw(format!("{:<12.12} ", name)),
                Span::styled("▆".repeat(filled), Style::new().fg(GOOD)),
                Span::raw(" ".repeat(width - filled)),
                Span::styled(if *v == 0 { " –".into() } else { format!(" {}", hm(*v)) }, Style::new().fg(DIM)),
            ])
        })
        .collect()
}

fn card(f: &mut Frame, area: Rect, title: &str, value: String, note: String) {
    f.render_widget(
        Paragraph::new(vec![Line::from(value).bold().fg(BRIGHT).centered(), dim(note).centered()]).block(panel(title)),
        area,
    );
}

/// One column per day, oldest on the left.
fn columns(f: &mut Frame, area: Rect, s: &stats::Summary) {
    let block = panel("Minutes per day");
    let inner = block.inner(area);
    f.render_widget(block, area);
    if inner.height < 2 || inner.width < 10 {
        return;
    }
    let days = (inner.width / 2).min(60) as u64;
    let values: Vec<u32> = (0..days).rev().map(|i| s.by_day.get(&(today() - Days::new(i))).copied().unwrap_or(0)).collect();
    let max = values.iter().copied().max().unwrap_or(0).max(1);
    let height = inner.height - 1;
    let left = inner.x + (inner.width - days as u16 * 2) / 2;
    for (i, &v) in values.iter().enumerate() {
        let eighths = (v as u64 * height as u64 * 8).div_ceil(max as u64) as u16;
        let x = left + i as u16 * 2;
        for row in 0..height {
            let fill = eighths.saturating_sub(row * 8).min(8) as usize;
            let ch = [" ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"][fill];
            f.buffer_mut()[(x, inner.y + height - 1 - row)].set_symbol(ch).set_fg(if i as u64 == days - 1 {
                BRIGHT
            } else {
                GOOD
            });
        }
        if v == 0 {
            f.buffer_mut()[(x, inner.y + height - 1)].set_symbol("·").set_fg(DIM);
        }
    }
    let from = (today() - Days::new(days - 1)).format("%d %b").to_string();
    let width = days as u16 * 2;
    let label = format!(
        "{from}{:>w$}",
        format!("peak {} · today", hm(values.iter().copied().max().unwrap_or(0))),
        w = (width as usize).saturating_sub(from.len())
    );
    f.render_widget(Paragraph::new(dim(label)), Rect::new(left, inner.y + height, width, 1));
}

fn statistics(f: &mut Frame, area: Rect, app: &App) {
    let s = app.summary();
    let [tabs, body] = Layout::vertical([Constraint::Length(1), Constraint::Min(0)]).areas(area);
    let mut spans = Vec::new();
    for (i, name) in STAT_VIEWS.iter().enumerate() {
        let style = if i == app.stat_view { Style::new().fg(NIGHT).bg(ACCENT).bold() } else { Style::new().fg(DIM) };
        spans.push(Span::styled(format!(" {name} "), style));
        spans.push(Span::raw(" "));
    }
    spans.push(Span::styled(format!("  {}", scope_name(app)), Style::new().fg(INFO)));
    f.render_widget(Paragraph::new(Line::from(spans)), tabs);
    match app.stat_view {
        0 => overview(f, body, &s),
        1 => habits(f, body, app, &s),
        _ => word_stats(f, body, app),
    }
}

fn overview(f: &mut Frame, area: Rect, s: &stats::Summary) {
    let [cards, graph, foot] = Layout::vertical([Constraint::Length(4), Constraint::Min(5), Constraint::Length(4)]).areas(area);
    let [a, b, c, d] = Layout::horizontal([Constraint::Ratio(1, 4); 4]).areas(cards);
    card(f, a, "Today", hm(s.today), format!("avg {}", hm(s.total / s.active_days.max(1))));
    let change = if s.week >= s.last_week {
        format!("▲ {}", hm(s.week - s.last_week))
    } else {
        format!("▼ {}", hm(s.last_week - s.week))
    };
    card(f, b, "This week", hm(s.week), format!("{change} vs last"));
    card(f, c, "Streak", format!("{} days", s.streak), format!("best {}", s.longest));
    card(f, d, "All time", hm(s.total), format!("{} sessions", s.sessions));
    columns(f, graph, s);
    let best = s.best_day.map_or("–".into(), |(d, m)| format!("{} on {}", hm(m), d.format("%d %b %Y")));
    let next = [10u32, 25, 50, 100, 250, 500, 1000, 2000, 5000]
        .into_iter()
        .find(|h| h * 60 > s.total)
        .unwrap_or((s.total / 300000 + 1) * 5000);
    para(
        f,
        foot,
        "Highlights",
        vec![
            Line::from(format!("best day {best}   ·   studied {} of the last 30 days", s.month_days)),
            Line::from(format!("{} to go until {next} hours", hm((next * 60).saturating_sub(s.total)))),
        ],
    );
}

fn habits(f: &mut Frame, area: Rect, app: &App, s: &stats::Summary) {
    let [a, b] = Layout::horizontal([Constraint::Percentage(50), Constraint::Percentage(50)]).areas(area);
    let [acts, langs] = Layout::vertical([Constraint::Percentage(50), Constraint::Min(0)]).areas(a);
    let [week, months] = Layout::vertical([Constraint::Length(9), Constraint::Min(0)]).areas(b);
    let width = (a.width as usize).saturating_sub(24).min(30);
    para(f, acts, "Activities", chart(&s.by_activity, width));
    // Language balance always covers every language.
    let all = stats::summarize(&app.sessions, today());
    let named: Vec<(String, u32)> = all
        .by_language
        .iter()
        .map(|(c, v)| (app.langs.iter().find(|l| &l.code == c).map_or(c.clone(), |l| l.name.clone()), *v))
        .collect();
    para(f, langs, "Languages", chart(&named, width));
    let days: Vec<(String, u32)> =
        ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].iter().zip(s.by_weekday).map(|(n, v)| (n.to_string(), v)).collect();
    para(f, week, "Weekdays", chart(&days, width));
    let mut rows = Vec::new();
    let mut month = today().with_day(1).unwrap_or_else(today);
    for _ in 0..6 {
        let total = s.by_day.iter().filter(|(d, _)| (d.year(), d.month()) == (month.year(), month.month())).map(|x| *x.1).sum();
        rows.push((month.format("%b %Y").to_string(), total));
        month = month.pred_opt().and_then(|d| d.with_day(1)).unwrap_or(month);
    }
    rows.reverse();
    para(f, months, "Months", chart(&rows, width));
}

fn word_stats(f: &mut Frame, area: Rect, app: &App) {
    let [cards, rest] = Layout::vertical([Constraint::Length(4), Constraint::Min(0)]).areas(area);
    let w = stats::words(&app.db, &app.code()).unwrap_or_default();
    let [a, b, c] = Layout::horizontal([Constraint::Ratio(1, 3); 3]).areas(cards);
    card(f, a, "Lookups", w.lookups.to_string(), app.language().name.clone());
    card(f, b, "Different words", w.unique.to_string(), "looked up".into());
    card(f, c, "Cards mined", w.cards.to_string(), format!("{} queued", app.queued));
    let [words, ankip] = Layout::horizontal([Constraint::Percentage(50), Constraint::Percentage(50)]).areas(rest);
    let mut lines = vec![Line::from("Keeps coming back").fg(WARN)];
    if w.repeat.is_empty() {
        lines.push(dim("nothing yet"));
    }
    lines.extend(w.repeat.iter().map(|(t, n)| Line::from(format!("{}  ×{n}", shown(app, t)))));
    lines.push(Line::default());
    lines.push(Line::from("Recent").fg(INFO));
    lines.extend(w.recent.iter().map(|t| Line::from(shown(app, t))));
    para(f, words, "Words", lines);
    let lines = match &app.reviews {
        None => vec![dim("Checking Anki…")],
        Some(Err(_)) => vec![dim("Anki isn't running."), dim("Open it and press r.")],
        Some(Ok(r)) => {
            let mut v = vec![Line::from(format!("reviewed today {} · due now {}", r.today, r.due)), Line::default()];
            let rows: Vec<(String, u32)> = r.history.iter().map(|(d, n)| (d.chars().skip(5).collect(), *n as u32)).collect();
            let max = rows.iter().map(|x| x.1).max().unwrap_or(0).max(1);
            v.extend(rows.iter().map(|(d, n)| {
                Line::from(vec![Span::raw(format!("{d}  ")), Span::from(bar(*n, max, 16)).fg(GOOD), Span::raw(format!(" {n}"))])
            }));
            v
        }
    };
    para(f, ankip, "Anki reviews", lines);
}

fn library(f: &mut Frame, area: Rect, app: &App) {
    let [dicts, langs, info] =
        Layout::vertical([Constraint::Min(4), Constraint::Length(app.langs.len().min(10) as u16 + 2), Constraint::Length(5)])
            .areas(area);
    let items = app
        .dicts
        .iter()
        .map(|d| ListItem::new(format!("[{}] {}  ({} terms, {} kanji, {} freq)", d.lang, d.title, d.terms, d.kanji, d.freqs)))
        .collect();
    list(f, dicts, "Dictionaries", items, (!app.lib_on_langs && !app.dicts.is_empty()).then_some(app.lib_row));
    let items = app.langs.iter().map(|l| ListItem::new(format!("{:<4} {}", l.flag, l.name))).collect();
    list(f, langs, "Languages", items, app.lib_on_langs.then_some(app.lib_row));
    let card = app.cfg.anki.card_for(&app.code());
    let path = crate::config::config_path().map(|p| p.display().to_string()).unwrap_or_default();
    para(
        f,
        info,
        "Anki",
        vec![
            Line::from(format!("{} cards go to deck \"{}\" as \"{}\"", app.language().name, card.deck, card.model)),
            Line::from(format!("{} cards queued", app.queued)),
            dim(format!("change in {path}")),
        ],
    );
}

fn form(f: &mut Frame, app: &App) {
    let Some(form) = &app.form else { return };
    let height = form.fields.len() as u16 + 5;
    let [row] = Layout::vertical([Constraint::Length(height)]).flex(Flex::Center).areas(f.area());
    let [area] = Layout::horizontal([Constraint::Percentage(70)]).flex(Flex::Center).areas(row);
    f.render_widget(Clear, area);
    let room = (area.width as usize).saturating_sub(24);
    let mut lines: Vec<Line> = form
        .fields
        .iter()
        .enumerate()
        .map(|(i, field)| {
            let on = i == form.focus;
            // Keep the end of long values visible.
            let mut value = field.value.clone();
            while Line::from(value.as_str()).width() > room && !value.is_empty() {
                value.remove(0);
            }
            let value = match (field.choices.is_empty(), on) {
                (false, _) => format!("‹ {value} ›"),
                (true, true) => format!("{value}▏"),
                (true, false) => value,
            };
            Line::from(vec![
                Span::styled(format!(" {:<18}", field.label), Style::new().fg(if on { ACCENT } else { DIM })),
                Span::raw(value),
            ])
        })
        .collect();
    lines.push(Line::default());
    if form.error.is_empty() {
        lines.push(dim(" Enter save · Esc cancel · ↑↓ field · ←→ choose"));
    } else {
        lines.push(Line::from(format!(" {}", form.error)).fg(WARN));
    }
    f.render_widget(Paragraph::new(lines).block(panel(&form.title).border_style(Style::new().fg(ACCENT))), area);
}
