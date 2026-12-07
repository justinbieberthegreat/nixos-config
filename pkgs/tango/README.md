# tango

A terminal language-learning helper: dictionaries, Anki mining, a study tracker
with streaks and a heatmap, stats, a forest that grows as you study, and a word
of the day. Comes with ja, kr, es, fr, ar, br, de and ka.

## Install (NixOS + standalone Home Manager)

1. Unpack into your config repo, so you have `/etc/nixos/pkgs/tango/package.nix`.
2. In `home.nix` (adjust the relative path if yours lives elsewhere):

   ```nix
   home.packages = [
     (pkgs.callPackage ./pkgs/tango/package.nix { })
   ];
   ```

   If `home.packages` already exists, just add the `callPackage` line to it.
3. Flakes ignore files git doesn't know about:

   ```sh
   cd /etc/nixos && git add pkgs/tango
   home-manager switch --flake /etc/nixos#gatinho
   ```

To try it first without installing:
`nix run --no-write-lock-file path:/etc/nixos/pkgs/tango`.

## Dictionaries

`tango dict import -l <language> <file>`, or Library (`6`) then `i`.

| Format | File |
|---|---|
| Yomitan (terms, kanji, frequency, pitch, IPA) | `.zip` |
| StarDict | the `.ifo`, with `.idx` and `.dict`/`.dict.dz` beside it |
| Lingvo DSL | `.dsl`, `.dsl.dz` |
| Wiktionary extracts from kaikki.org | `.jsonl`, `.jsonl.gz` |
| Word lists | `.tsv`, `.csv`: `term, definition` or `term, reading, definition` |
| CC-CEDICT | `cedict_ts.u8` (add a Chinese language first) |

StarDict and DSL downloads often come in an archive: extract it first.

## Keys

| Where | Keys |
|---|---|
| Anywhere | `Tab` or `F1`-`F6` switch screen, `l`/`L` next/previous language (`Ctrl+L` while typing) |
| Home | `a` log time, `t` timer, `w` weather, `Enter` open word of the day |
| Lookup | type or paste, `a`/`Ctrl+A` add to Anki, `s`/`Ctrl+S` sentence, `/` edit |
| Tracker | `a` log, `t` timer, `d` delete, `f` one or all languages |
| Stats | `←` `→` Overview, Habits, Words |
| Forest | `←` `→` walk, `Home` oldest, `End` newest, `w` weather |
| Library | `i` import, `n` new language, `e` edit, `d` delete, `p` send queued cards |

## Forest

Every 3 study days (any language) plants a tree. Change it in the config:

```toml
[forest]
days_per_tree = 3
```

The forest is worked out from your history, so past sessions already count.
Weather is auto (follows the season), mist, rain, snow or clear. The colors need
a truecolor terminal.

## Arabic

Most terminals can't draw right-to-left text, so tango joins and reorders it. If
yours already does, add:

```toml
[display]
arabic_shaping = false
```

Very long Arabic lines may wrap in the wrong order.

## Anki

Install the AnkiConnect add-on (code `2055492159`) and keep Anki open. Cards made
while it is closed are queued.

The default is deck `Mining`, note type `Basic`. For your own card template, run
`tango anki info` to see your note types and fields, then edit
`~/.config/tango/config.toml` (it contains a commented example). tango never
rewrites that file, so you can manage it with `home.file`.

## Command line

```sh
tango lookup 食べられなかった
tango add 猫 --sentence "猫がいる"
tango log 25 Reading -l ja
tango timer start Listening
tango timer stop
tango status --waybar
tango lang add zh Chinese --label zh --goal 15
tango export > sessions.csv
```

Waybar module:

```json
"custom/tango": { "exec": "tango status --waybar", "return-type": "json", "interval": 60 }
```

## Data

Everything is in `~/.local/share/tango/tango.db`. It is not part of your Nix
config, so back it up yourself (copy it while tango is closed).

## Limits

- Yomitan format 3 only; images are not shown.
- Japanese deinflection covers common forms, not everything Yomitan does.
- Korean handles particles and a few regular endings; irregular and contracted
  conjugations (like 갔어요) need the dictionary form.
- Spanish, French, Portuguese, German, Arabic and Georgian handle accents or
  vowel marks plus common endings. Irregular verbs need a dictionary with "form
  of" entries, such as the kaikki.org extracts.
