use anyhow::{Context, Result};
use serde::Deserialize;
use std::collections::BTreeMap;
use std::path::PathBuf;

/// The config file is only ever read (and created once if missing), so it is
/// safe to manage it declaratively with Home Manager.
#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Config {
    pub activities: Vec<String>,
    pub anki: AnkiConfig,
    pub forest: ForestConfig,
    pub display: DisplayConfig,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct ForestConfig {
    /// Study days needed to plant one tree.
    pub days_per_tree: u32,
}

impl Default for ForestConfig {
    fn default() -> Self {
        ForestConfig { days_per_tree: 3 }
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct DisplayConfig {
    /// Join and reorder Arabic ourselves. Turn off if your terminal already does.
    pub arabic_shaping: bool,
}

impl Default for DisplayConfig {
    fn default() -> Self {
        DisplayConfig { arabic_shaping: true }
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct AnkiConfig {
    pub url: String,
    pub default: CardConfig,
    /// Per-language overrides, keyed by language code.
    pub languages: BTreeMap<String, CardConfig>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct CardConfig {
    pub deck: String,
    pub model: String,
    pub tags: Vec<String>,
    /// Anki field name -> template.
    pub fields: BTreeMap<String, String>,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            activities: ["Reading", "Listening", "Anki", "Visual novel", "Grammar", "Speaking", "Writing"]
                .map(String::from)
                .to_vec(),
            anki: AnkiConfig::default(),
            forest: ForestConfig::default(),
            display: DisplayConfig::default(),
        }
    }
}

impl Default for AnkiConfig {
    fn default() -> Self {
        AnkiConfig { url: "http://127.0.0.1:8765".into(), default: CardConfig::default(), languages: BTreeMap::new() }
    }
}

impl Default for CardConfig {
    fn default() -> Self {
        let fields = [("Front", "{term}"), ("Back", "{reading}<br>{definition}<br><br>{sentence}")];
        CardConfig {
            deck: "Mining".into(),
            model: "Basic".into(),
            tags: vec!["tango".into()],
            fields: fields.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect(),
        }
    }
}

impl AnkiConfig {
    pub fn card_for(&self, lang: &str) -> &CardConfig {
        self.languages.get(lang).unwrap_or(&self.default)
    }
}

pub const EXAMPLE: &str = r#"# tango configuration. Every key is optional.

activities = ["Reading", "Listening", "Anki", "Visual novel", "Grammar", "Speaking", "Writing"]

[forest]
days_per_tree = 3   # study days needed to plant a tree

[display]
arabic_shaping = true   # set false if your terminal already renders Arabic right-to-left

[anki]
url = "http://127.0.0.1:8765"

# Used for any language without its own section below.
# Placeholders: {term} {reading} {definition} {sentence} {dictionary} {language} {frequency} {pronunciation}
[anki.default]
deck = "Mining"
model = "Basic"
tags = ["tango"]

[anki.default.fields]
Front = "{term}"
Back = "{reading}<br>{definition}<br><br>{sentence}"

# Example for your own note type (run `tango anki info` to see names):
# [anki.languages.ja]
# deck = "Japanese::Mining"
# model = "My Japanese Card"
# tags = ["tango", "ja"]
# [anki.languages.ja.fields]
# Expression = "{term}"
# Reading = "{reading}"
# Meaning = "{definition}"
# Sentence = "{sentence}"
"#;

fn xdg(var: &str, fallback: &str) -> Result<PathBuf> {
    if let Some(v) = std::env::var_os(var).filter(|v| !v.is_empty()) {
        return Ok(PathBuf::from(v).join("tango"));
    }
    let home = std::env::var_os("HOME").context("HOME is not set")?;
    Ok(PathBuf::from(home).join(fallback).join("tango"))
}

pub fn config_path() -> Result<PathBuf> {
    Ok(xdg("XDG_CONFIG_HOME", ".config")?.join("config.toml"))
}

pub fn db_path() -> Result<PathBuf> {
    Ok(xdg("XDG_DATA_HOME", ".local/share")?.join("tango.db"))
}

pub fn load() -> Result<Config> {
    let path = config_path()?;
    if !path.exists() {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir)?;
        }
        std::fs::write(&path, EXAMPLE)?;
    }
    let text = std::fs::read_to_string(&path).with_context(|| format!("reading {}", path.display()))?;
    toml::from_str(&text).with_context(|| format!("invalid config {}", path.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn example_config_parses() {
        let c: Config = toml::from_str(EXAMPLE).unwrap();
        assert_eq!(c.anki.card_for("ja").deck, "Mining");
        assert_eq!(c.anki.default.fields["Front"], "{term}");
    }
}
