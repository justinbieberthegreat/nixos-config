//! The forest: one tree for every few study days, growing without end. Trees are
//! derived from your history, so nothing ever dies and there is nothing to save.

use ratatui::buffer::Buffer;
use ratatui::layout::Rect;
use ratatui::style::Color;

#[derive(Debug, Clone, Copy)]
pub struct Forest {
    pub trees: u64,
    /// Study days towards the next tree, and how many it takes.
    pub progress: u32,
    pub per_tree: u32,
}

impl Forest {
    pub fn new(study_days: u32, per_tree: u32) -> Forest {
        let per_tree = per_tree.max(1);
        Forest { trees: (study_days / per_tree) as u64, progress: study_days % per_tree, per_tree }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Weather {
    Auto,
    Mist,
    Rain,
    Snow,
    Clear,
}

impl Weather {
    const ALL: [Weather; 5] = [Weather::Auto, Weather::Mist, Weather::Rain, Weather::Snow, Weather::Clear];

    pub fn name(self) -> &'static str {
        ["auto", "mist", "rain", "snow", "clear"][self as usize]
    }

    pub fn parse(s: &str) -> Weather {
        Self::ALL.into_iter().find(|w| w.name() == s).unwrap_or(Weather::Auto)
    }

    pub fn next(self) -> Weather {
        Self::ALL[(self as usize + 1) % Self::ALL.len()]
    }

    /// Auto follows the season, and changes from day to day.
    pub fn resolve(self, month: u32, day_number: u64) -> Weather {
        if self != Weather::Auto {
            return self;
        }
        let roll = hash(day_number, 7) % 3;
        match (month, roll) {
            (12 | 1 | 2, 0 | 1) => Weather::Snow,
            (_, 0) => Weather::Rain,
            (_, 1) => Weather::Mist,
            (12 | 1 | 2, _) => Weather::Mist,
            _ => Weather::Clear,
        }
    }
}

fn hash(a: u64, b: u64) -> u64 {
    let mut x = a.wrapping_mul(0x9e3779b97f4a7c15) ^ b.wrapping_mul(0xc2b2ae3d27d4eb4f);
    x ^= x >> 29;
    x = x.wrapping_mul(0xbf58476d1ce4e5b9);
    x ^ (x >> 32)
}

/// Horizontal distance between neighbouring tree columns.
const SPACING: i64 = 9;
const LAYERS: u64 = 4;
/// Which depth each successive tree in a column goes to.
const ORDER: [u64; 4] = [2, 1, 3, 0];

type Rgb = (u8, u8, u8);

const SKY_TOP: Rgb = (150, 154, 138);
const SKY_LOW: Rgb = (52, 64, 55);
const FOG: Rgb = (141, 147, 132);

/// Depth layers, far to near: ground line and tree height (fractions of the
/// view), colour, and how much mist hangs in front.
const DEPTH: [(f32, f32, Rgb, f32); 4] = [
    (0.50, 0.40, (101, 111, 98), 0.42),
    (0.66, 0.48, (62, 79, 66), 0.27),
    (0.84, 0.55, (34, 53, 40), 0.22),
    (1.06, 0.60, (15, 29, 21), 0.07),
];

fn mix(a: Rgb, b: Rgb, t: f32) -> Rgb {
    let f = |a: u8, b: u8| (a as f32 + (b as f32 - a as f32) * t.clamp(0.0, 1.0)) as u8;
    (f(a.0, b.0), f(a.1, b.1), f(a.2, b.2))
}

/// Square-ish pixels: two per terminal cell, one above the other.
struct Canvas {
    w: i64,
    h: i64,
    px: Vec<Rgb>,
}

impl Canvas {
    fn blend(&mut self, x: i64, y: i64, c: Rgb, t: f32) {
        if x >= 0 && y >= 0 && x < self.w && y < self.h {
            let p = &mut self.px[(y * self.w + x) as usize];
            *p = mix(*p, c, t);
        }
    }

    /// A ragged pine with tiered branches. `seed` fixes its shape for good.
    fn pine(&mut self, x: i64, foot: i64, height: i64, colour: Rgb, seed: u64) {
        let slim = 0.17 + (seed % 9) as f32 * 0.012;
        for i in 0..height {
            // Narrower in short views, so single trees stay readable.
            let scale = (self.h as f32 / 48.0).clamp(0.55, 1.0);
            let half = ((i as f32 * slim + (i % 4) as f32 * 0.8) * scale) as i64;
            for dx in -half..=half {
                let r = hash(seed, (i * 64 + dx + 32) as u64);
                if dx.abs() == half && half > 0 && r % 3 == 0 {
                    continue;
                }
                let lit = dx < 0 && r % 5 < 2;
                let c = if lit { mix(colour, (82, 104, 80), 0.2) } else { colour };
                self.blend(x + dx, foot - height + i, c, 1.0);
            }
        }
        for y in foot..self.h {
            self.blend(x, y, mix(colour, (15, 29, 21), (y - foot) as f32), 1.0);
        }
    }
}

fn columns(forest: &Forest) -> i64 {
    (forest.trees / LAYERS + 1) as i64
}

/// How far the view can be scrolled back, in columns.
pub fn max_scroll(forest: &Forest, width: u16) -> i64 {
    (columns(forest) * SPACING + 6 - width as i64).max(0)
}

/// `scroll` counts columns back from the newest trees; `tick` animates the sky.
pub fn render(buf: &mut Buffer, area: Rect, forest: &Forest, weather: Weather, scroll: i64, tick: u64) {
    let (w, h) = (area.width as i64, area.height as i64 * 2);
    if w < 4 || h < 8 {
        return;
    }
    let sky = (0..h).flat_map(|y| std::iter::repeat_n(mix(SKY_TOP, SKY_LOW, y as f32 / h as f32), w as usize)).collect();
    let mut c = Canvas { w, h, px: sky };
    let total = max_scroll(forest, area.width);
    // A young forest sits in the middle of the view.
    let spare = (w - columns(forest) * SPACING - 6).max(0);
    let offset = total - scroll.clamp(0, total) - spare / 2;
    let misty = if weather == Weather::Clear { 0.35 } else { 1.0 };

    for (layer, &(base, tall, colour, fog)) in DEPTH.iter().enumerate() {
        let ground = (h as f32 * base) as i64 - 1;
        let slot = ORDER.iter().position(|&l| l == layer as u64).unwrap_or(0) as u64;
        let first = (offset / SPACING - 3).max(0) as u64;
        for column in first..=first + (w / SPACING) as u64 + 6 {
            let i = column * LAYERS + slot;
            if i >= forest.trees {
                continue;
            }
            let seed = hash(i, 2);
            let x = 4 + column as i64 * SPACING + layer as i64 * 2 + (seed % 5) as i64 - 2 - offset;
            let foot = ground + ((seed >> 8) % 5) as i64 - 2;
            let full = h as f32 * tall * (0.7 + ((seed >> 16) % 31) as f32 / 100.0);
            // The newest trees are still young.
            let grown = (0.5 + (forest.trees - 1 - i) as f32 * 0.12).min(1.0);
            c.pine(x, foot, (full * grown).max(4.0) as i64, colour, seed);
        }
        // Undergrowth closes the gaps below each layer.
        for x in 0..w {
            let bump = (hash((x + offset + 4096) as u64, layer as u64) % 3) as i64;
            for y in (ground + 1 - bump)..h {
                c.blend(x, y, colour, 1.0);
            }
        }
        // Slowly drifting banks of mist in front of this layer.
        let centre = ground as f32 - h as f32 * 0.16;
        for y in 0..h {
            let band = (1.0 - (y as f32 - centre).abs() / (h as f32 * 0.24)).max(0.0);
            for x in 0..w {
                let drift = x as f32 + tick as f32 * (0.12 + layer as f32 * 0.05);
                let bank = (drift / 13.0 + layer as f32 * 9.0).sin() + (drift / 5.5 - y as f32 / 4.0).sin();
                c.blend(x, y, FOG, fog * band * (1.0 + bank * 0.6) * misty);
            }
        }
    }

    // The sapling being grown now stands in front, where you can see it.
    let x = 4 + (forest.trees / LAYERS) as i64 * SPACING + 5 - offset;
    let share = 0.12 + 0.2 * forest.progress as f32 / forest.per_tree as f32;
    c.pine(x, h - 3, (h as f32 * share).max(3.0) as i64, (178, 204, 156), hash(forest.trees, 2));

    let count = match weather {
        Weather::Rain => w * h / 65,
        Weather::Snow => w * h / 55,
        _ => 0,
    };
    for n in 0..count as u64 {
        let seed = hash(n, 11);
        let start = (seed >> 20) % h as u64;
        let at = (seed % w as u64) as i64;
        if weather == Weather::Rain {
            let y = ((tick * 3 + start) % h as u64) as i64;
            let x = (at - y / 3).rem_euclid(w);
            for k in 0..3 {
                c.blend(x - k / 2, y + k, (190, 208, 206), 0.08 + k as f32 * 0.08);
            }
        } else {
            let y = ((tick / (1 + seed % 3) + start) % h as u64) as i64;
            let x = (at + ((tick / 7 + seed) % 4) as i64 - 1).rem_euclid(w);
            c.blend(x, y, (232, 236, 226), 0.55 + (seed % 4) as f32 * 0.15);
        }
    }

    let rgb = |p: Rgb| Color::Rgb(p.0, p.1, p.2);
    for y in 0..area.height {
        for x in 0..area.width {
            let at = (y as i64 * 2 * w + x as i64) as usize;
            buf[(area.x + x, area.y + y)].set_char('▀').set_fg(rgb(c.px[at])).set_bg(rgb(c.px[at + w as usize]));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn growth_and_rendering_at_any_size() {
        let f = Forest::new(10, 3);
        assert_eq!((f.trees, f.progress), (3, 1));
        for (w, h, days) in [(1, 1, 0), (80, 5, 7), (200, 50, 3_000_000)] {
            let area = Rect::new(0, 0, w, h);
            let mut buf = Buffer::empty(area);
            for weather in Weather::ALL {
                render(&mut buf, area, &Forest::new(days, 1), weather.resolve(12, 4), 5, 99);
            }
        }
    }
}
