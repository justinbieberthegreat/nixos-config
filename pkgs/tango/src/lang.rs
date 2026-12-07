//! Language-specific query expansion. Everything here is best-effort: it only
//! proposes candidate dictionary forms, and the dictionary decides what exists.

use unicode_normalization::UnicodeNormalization;

pub const V1: u8 = 1;
pub const V5: u8 = 2;
pub const VS: u8 = 4;
pub const VK: u8 = 8;
pub const ADJ: u8 = 16;
const TE: u8 = 32;

/// Normalised search key.
pub fn key(s: &str) -> String {
    s.trim().nfkc().collect::<String>().to_lowercase()
}

/// Search key for a language: also ignores accents and Arabic vowel marks, so
/// they don't have to be typed.
pub fn key_for(lang: &str, s: &str) -> String {
    let k = key(s);
    match lang {
        "es" | "fr" | "pt" | "de" => {
            k.nfd().filter(|c| !('\u{300}'..='\u{36f}').contains(c)).collect::<String>().replace('’', "'")
        }
        "ar" => k
            .chars()
            .filter(|c| !matches!(c, '\u{64b}'..='\u{65f}' | '\u{670}' | '\u{640}'))
            .map(|c| match c {
                'أ' | 'إ' | 'آ' | 'ٱ' => 'ا',
                'ى' => 'ي',
                c => c,
            })
            .collect(),
        _ => k,
    }
}

const ES_VERB: &str = "o as a amos ais an es e emos eis en imos is ando iendo ado ido ada ados adas idos idas aba abas abamos aban ia ias iamos ian aste aron iste io ieron are aras ara aremos aran ere eras era eran ire iras ira iran aria arian";
const FR_VERB: &str = "e es ons ez ent ais ait ions iez aient ai as a ont ee ees ant erai eras era erons erez eront erait is it issons issez issent issait i u";
const PT_VERB: &str = "o as a amos am es e emos em imos ando endo indo ado ido ada ados adas idos ava avas avamos avam ia ias iamos iam ei ou aram eu eram iu iram arei aras ara aremos arao aria ariam";
const DE_VERB: &str = "e st t en te test ten tet est et";
const KA_SUFFIX: &str =
    "ებისთვის ისთვის ებიდან ებში ებზე ებთან ებს ებმა ების ებით ებად ები თვის იდან ში ზე თან დან მდე მა ის ით ად ს მ ც";

/// Plurals, cases and common verb endings, undone by simple suffix swaps.
fn stems(lang: &str, word: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut swap = |w: &str, suffix: &str, to: &str| {
        if let Some(s) = w.strip_suffix(suffix) {
            if s.chars().count() >= 2 {
                out.push(format!("{s}{to}"));
            }
        }
    };
    let (verbs, infinitives, nouns): (&str, &[&str], &[(&str, &str)]) = match lang {
        "es" => (ES_VERB, &["ar", "er", "ir"], &[("s", ""), ("es", ""), ("ces", "z"), ("a", "o")]),
        "fr" => (FR_VERB, &["er", "ir", "re"], &[("s", ""), ("x", ""), ("aux", "al"), ("e", ""), ("es", "")]),
        "pt" => (
            PT_VERB,
            &["ar", "er", "ir"],
            &[("s", ""), ("es", ""), ("oes", "ao"), ("aes", "ao"), ("ais", "al"), ("eis", "el"), ("ns", "m"), ("a", "o")],
        ),
        "de" => (
            DE_VERB,
            &["en", "n"],
            &[("e", ""), ("n", ""), ("en", ""), ("er", ""), ("es", ""), ("s", ""), ("em", ""), ("ern", "")],
        ),
        "ka" => {
            for s in KA_SUFFIX.split_whitespace() {
                swap(word, s, "");
                swap(word, s, "ი");
            }
            return out;
        }
        "ar" => {
            let mut bases = vec![word.to_string()];
            for p in ["وال", "بال", "كال", "فال", "لل", "ال", "و", "ف", "ب", "ك", "ل", "س"] {
                if let Some(s) = word.strip_prefix(p).filter(|s| s.chars().count() >= 2) {
                    bases.push(s.to_string());
                }
            }
            for b in &bases {
                if b != word {
                    swap(b, "", "");
                }
                for s in ["ها", "هم", "هن", "كم", "نا", "ات", "ون", "ين", "ان", "ه", "ك", "ي", "ة"] {
                    swap(b, s, "");
                    swap(b, s, "ة");
                }
            }
            return out;
        }
        _ => return out,
    };
    // French elision: l'eau, qu'il.
    let word = match (lang, word.split_once('\'')) {
        ("fr", Some((a, b))) if a.len() <= 2 && !b.is_empty() => {
            out_push_first(&mut swap, b);
            b
        }
        _ => word,
    };
    for (from, to) in nouns {
        swap(word, from, to);
    }
    let participle = word.strip_prefix("ge").filter(|_| lang == "de");
    for v in verbs.split_whitespace() {
        for inf in infinitives {
            swap(word, v, inf);
            if let Some(p) = participle {
                swap(p, v, inf);
            }
        }
    }
    out
}

fn out_push_first(swap: &mut impl FnMut(&str, &str, &str), word: &str) {
    swap(word, "", "");
}

pub fn to_hiragana(s: &str) -> String {
    s.chars()
        .map(|c| match c {
            'ァ'..='ヶ' => char::from_u32(c as u32 - 0x60).unwrap_or(c),
            _ => c,
        })
        .collect()
}

pub fn to_katakana(s: &str) -> String {
    s.chars()
        .map(|c| match c {
            'ぁ'..='ゖ' => char::from_u32(c as u32 + 0x60).unwrap_or(c),
            _ => c,
        })
        .collect()
}

const ROMAJI: &str = "a:あ i:い u:う e:え o:お ka:か ki:き ku:く ke:け ko:こ ga:が gi:ぎ gu:ぐ ge:げ go:ご \
sa:さ si:し shi:し su:す se:せ so:そ za:ざ zi:じ ji:じ zu:ず ze:ぜ zo:ぞ ta:た ti:ち chi:ち tu:つ tsu:つ te:て to:と \
da:だ di:ぢ du:づ de:で do:ど na:な ni:に nu:ぬ ne:ね no:の ha:は hi:ひ hu:ふ fu:ふ he:へ ho:ほ ba:ば bi:び bu:ぶ be:べ bo:ぼ \
pa:ぱ pi:ぴ pu:ぷ pe:ぺ po:ぽ ma:ま mi:み mu:む me:め mo:も ya:や yu:ゆ yo:よ ra:ら ri:り ru:る re:れ ro:ろ wa:わ wo:を \
kya:きゃ kyu:きゅ kyo:きょ gya:ぎゃ gyu:ぎゅ gyo:ぎょ sha:しゃ shu:しゅ sho:しょ she:しぇ sya:しゃ syu:しゅ syo:しょ \
ja:じゃ ju:じゅ jo:じょ je:じぇ jya:じゃ jyu:じゅ jyo:じょ cha:ちゃ chu:ちゅ cho:ちょ che:ちぇ tya:ちゃ tyu:ちゅ tyo:ちょ \
nya:にゃ nyu:にゅ nyo:にょ hya:ひゃ hyu:ひゅ hyo:ひょ bya:びゃ byu:びゅ byo:びょ pya:ぴゃ pyu:ぴゅ pyo:ぴょ \
mya:みゃ myu:みゅ myo:みょ rya:りゃ ryu:りゅ ryo:りょ fa:ふぁ fi:ふぃ fe:ふぇ fo:ふぉ";

/// Converts a complete romaji string to hiragana, or None if any part isn't romaji.
pub fn romaji_to_hiragana(s: &str) -> Option<String> {
    if s.is_empty() || !s.chars().all(|c| c.is_ascii_lowercase() || c == '\'' || c == '-') {
        return None;
    }
    let table: std::collections::HashMap<&str, &str> = ROMAJI.split_whitespace().filter_map(|p| p.split_once(':')).collect();
    let b = s.as_bytes();
    let (mut i, mut out) = (0, String::new());
    'outer: while i < b.len() {
        if b[i] == b'-' {
            out.push('ー');
            i += 1;
            continue;
        }
        for len in (1..=3).rev() {
            if i + len <= b.len() {
                if let Some(k) = table.get(&s[i..i + len]) {
                    out.push_str(k);
                    i += len;
                    continue 'outer;
                }
            }
        }
        let next = b.get(i + 1).copied();
        if b[i] == b'n' {
            out.push('ん');
            // "n'" and a trailing "nn" are both a single ん.
            let swallow = next == Some(b'\'') || (next == Some(b'n') && i + 2 == b.len());
            i += if swallow { 2 } else { 1 };
        } else if next == Some(b[i]) && !b"aiueo'".contains(&b[i]) || (b[i] == b't' && next == Some(b'c')) {
            out.push('っ');
            i += 1;
        } else {
            return None;
        }
    }
    Some(out)
}

struct Rule {
    from: String,
    to: String,
    input: u8,
    output: u8,
}

fn rules() -> Vec<Rule> {
    let mut r = Vec::new();
    let mut add = |from: &str, to: &str, input: u8, output: u8| r.push(Rule { from: from.into(), to: to.into(), input, output });
    const ANY: u8 = 0xff;
    // dictionary, a, i, e, o, te, ta
    let godan = [
        ["う", "わ", "い", "え", "お", "って", "った"],
        ["く", "か", "き", "け", "こ", "いて", "いた"],
        ["ぐ", "が", "ぎ", "げ", "ご", "いで", "いだ"],
        ["す", "さ", "し", "せ", "そ", "して", "した"],
        ["つ", "た", "ち", "て", "と", "って", "った"],
        ["ぬ", "な", "に", "ね", "の", "んで", "んだ"],
        ["ぶ", "ば", "び", "べ", "ぼ", "んで", "んだ"],
        ["む", "ま", "み", "め", "も", "んで", "んだ"],
        ["る", "ら", "り", "れ", "ろ", "って", "った"],
    ];
    const POLITE: [&str; 5] = ["ます", "ました", "ません", "ませんでした", "ましょう"];
    for [u, a, i, e, o, te, ta] in godan {
        add(&format!("{a}ない"), u, ADJ, V5);
        add(&format!("{a}ず"), u, ANY, V5);
        add(&format!("{a}れる"), u, V1, V5);
        add(&format!("{a}せる"), u, V1, V5);
        for p in POLITE {
            add(&format!("{i}{p}"), u, ANY, V5);
        }
        add(&format!("{i}たい"), u, ADJ, V5);
        add(&format!("{i}ながら"), u, ANY, V5);
        add(&format!("{e}る"), u, V1, V5);
        add(&format!("{e}ば"), u, ANY, V5);
        add(&format!("{o}う"), u, ANY, V5);
        add(te, u, TE, V5);
        add(ta, u, ANY, V5);
        add(&format!("{ta}ら"), u, ANY, V5);
        add(&format!("{ta}り"), u, ANY, V5);
    }
    for iku in ["行", "い"] {
        add(&format!("{iku}って"), &format!("{iku}く"), TE, V5);
        add(&format!("{iku}った"), &format!("{iku}く"), ANY, V5);
    }
    add("ない", "る", ADJ, V1);
    add("ず", "る", ANY, V1);
    add("られる", "る", V1, V1);
    add("させる", "る", V1, V1);
    for p in POLITE {
        add(p, "る", ANY, V1);
    }
    add("たい", "る", ADJ, V1);
    add("ながら", "る", ANY, V1);
    add("れば", "る", ANY, V1);
    add("よう", "る", ANY, V1);
    add("ろ", "る", ANY, V1);
    add("て", "る", TE, V1);
    add("た", "る", ANY, V1);
    add("たら", "る", ANY, V1);
    add("たり", "る", ANY, V1);

    add("くない", "い", ADJ, ADJ);
    add("かった", "い", ANY, ADJ);
    add("かったら", "い", ANY, ADJ);
    add("くて", "い", TE | ADJ, ADJ);
    add("ければ", "い", ANY, ADJ);
    add("く", "い", ANY, ADJ);
    add("さ", "い", ANY, ADJ);
    add("すぎる", "い", V1, ADJ);

    for (te, de) in [("て", false), ("で", true)] {
        add(&format!("{te}いる"), te, V1, TE);
        add(&format!("{te}る"), te, V1, TE);
        add(&format!("{te}しまう"), te, V5, TE);
        add(&format!("{te}おく"), te, V5, TE);
        add(&format!("{te}ください"), te, ANY, TE);
        add(if de { "じゃう" } else { "ちゃう" }, &format!("{te}しまう"), V5, V5);
    }

    for (from, input) in [
        ("した", ANY),
        ("して", TE),
        ("しない", ADJ),
        ("します", ANY),
        ("しました", ANY),
        ("しません", ANY),
        ("しよう", ANY),
        ("すれば", ANY),
        ("したい", ADJ),
        ("される", V1),
        ("させる", V1),
        ("できる", V1),
    ] {
        add(from, "する", input, VS);
    }
    for (stem_kana, kana_dict) in [("き", "くる"), ("来", "来る")] {
        for (suffix, input) in [("た", ANY), ("て", TE), ("ます", ANY), ("ました", ANY), ("ません", ANY), ("たい", ADJ)]
        {
            add(&format!("{stem_kana}{suffix}"), kana_dict, input, VK);
        }
    }
    add("こない", "くる", ADJ, VK);
    add("来ない", "来る", ADJ, VK);
    add("こられる", "くる", V1, VK);
    add("来られる", "来る", V1, VK);
    r
}

/// A proposed dictionary form. `class` is 0 for the text as typed, otherwise
/// the part of speech the entry must have for the match to make sense.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Candidate {
    pub word: String,
    pub class: u8,
}

pub struct Expander {
    rules: Vec<Rule>,
}

impl Default for Expander {
    fn default() -> Self {
        Expander { rules: rules() }
    }
}

const KO_PARTICLES: &[&str] = &[
    "에서부터",
    "으로부터",
    "에게서",
    "이라고",
    "에서",
    "에게",
    "한테",
    "으로",
    "부터",
    "까지",
    "처럼",
    "보다",
    "라고",
    "은",
    "는",
    "이",
    "가",
    "을",
    "를",
    "에",
    "의",
    "도",
    "만",
    "로",
    "와",
    "과",
    "랑",
];

const KO_ENDINGS: &[(&str, &str)] = &[
    ("했습니다", "하다"),
    ("합니다", "하다"),
    ("했어요", "하다"),
    ("해요", "하다"),
    ("했다", "하다"),
    ("한다", "하다"),
    ("하는", "하다"),
    ("하고", "하다"),
    ("해서", "하다"),
    ("었습니다", "다"),
    ("았습니다", "다"),
    ("습니다", "다"),
    ("었어요", "다"),
    ("았어요", "다"),
    ("어요", "다"),
    ("아요", "다"),
    ("었다", "다"),
    ("았다", "다"),
    ("지만", "다"),
    ("는다", "다"),
    ("으면", "다"),
    ("면", "다"),
    ("고", "다"),
    ("는", "다"),
];

impl Expander {
    pub fn candidates(&self, lang: &str, text: &str) -> Vec<Candidate> {
        let base = key_for(lang, text);
        let mut out = vec![Candidate { word: base.clone(), class: 0 }];
        match lang {
            "ja" => {
                let mut seeds = vec![base.clone()];
                if let Some(h) = romaji_to_hiragana(&base) {
                    seeds.push(h);
                }
                let mut frontier = Vec::new();
                for s in &seeds {
                    for v in [s.clone(), to_hiragana(s), to_katakana(s)] {
                        push(&mut out, Candidate { word: v, class: 0 });
                    }
                    frontier.push(Candidate { word: s.clone(), class: 0 });
                }
                for _ in 0..5 {
                    let mut next = Vec::new();
                    for c in &frontier {
                        for r in &self.rules {
                            if c.class != 0 && c.class & r.input == 0 {
                                continue;
                            }
                            let Some(stem) = c.word.strip_suffix(r.from.as_str()) else { continue };
                            let n = Candidate { word: format!("{stem}{}", r.to), class: r.output };
                            if n.word.chars().count() > 1 && push(&mut out, n.clone()) {
                                // 勉強する is listed as 勉強 in most dictionaries.
                                if n.class == VS {
                                    if let Some(noun) = n.word.strip_suffix("する").filter(|s| !s.is_empty()) {
                                        push(&mut out, Candidate { word: noun.into(), class: VS });
                                    }
                                }
                                next.push(n);
                            }
                        }
                    }
                    if next.is_empty() || out.len() > 300 {
                        break;
                    }
                    frontier = next;
                }
            }
            "ko" => {
                for p in KO_PARTICLES {
                    if let Some(s) = base.strip_suffix(p).filter(|s| !s.is_empty()) {
                        push(&mut out, Candidate { word: s.into(), class: 0 });
                    }
                }
                for (from, to) in KO_ENDINGS {
                    if let Some(s) = base.strip_suffix(from) {
                        let word = format!("{s}{to}");
                        if word.chars().count() > 1 {
                            push(&mut out, Candidate { word, class: 0 });
                        }
                    }
                }
            }
            _ => {
                for word in stems(lang, &base) {
                    push(&mut out, Candidate { word, class: 0 });
                }
            }
        }
        out
    }
}

fn push(v: &mut Vec<Candidate>, c: Candidate) -> bool {
    if v.contains(&c) {
        false
    } else {
        v.push(c);
        true
    }
}

/// Does a dictionary entry's rule string allow a deinflected match?
pub fn rules_allow(entry_rules: &str, class: u8) -> bool {
    if class == 0 || entry_rules.trim().is_empty() {
        return true;
    }
    entry_rules.split_whitespace().any(|t| {
        let c = if t.starts_with("v1") {
            V1
        } else if t.starts_with("v5") {
            V5
        } else if t.starts_with("vs") {
            VS
        } else if t.starts_with("vk") {
            VK
        } else if t.starts_with("adj-i") {
            ADJ
        } else {
            0
        };
        c & class != 0
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn has(lang: &str, input: &str, want: &str) {
        let c = Expander::default().candidates(lang, input);
        assert!(c.iter().any(|c| c.word == want), "{input} should yield {want}: {c:?}");
    }

    #[test]
    fn japanese_forms() {
        has("ja", "食べた", "食べる");
        has("ja", "食べられなかった", "食べる");
        has("ja", "飲んでいる", "飲む");
        has("ja", "行きました", "行く");
        has("ja", "行った", "行く");
        has("ja", "高くなかった", "高い");
        has("ja", "勉強しました", "勉強");
        has("ja", "忘れちゃった", "忘れる");
        has("ja", "tabeta", "たべる");
        has("ja", "ねこ", "ネコ");
    }

    #[test]
    fn korean_forms() {
        has("ko", "학교에서", "학교");
        has("ko", "공부했어요", "공부하다");
        has("ko", "먹었어요", "먹다");
    }

    #[test]
    fn other_languages() {
        has("es", "hablamos", "hablar");
        has("es", "Canciones", "cancion");
        has("fr", "l'école", "ecole");
        has("fr", "parlons", "parler");
        has("pt", "corações", "coracao");
        has("de", "gemacht", "machen");
        has("de", "Häuser", "haus");
        has("ar", "الكِتَاب", "كتاب");
        has("ka", "სახლში", "სახლი");
    }

    #[test]
    fn romaji() {
        assert_eq!(romaji_to_hiragana("gakkou").unwrap(), "がっこう");
        assert_eq!(romaji_to_hiragana("konnichiha").unwrap(), "こんにちは");
        assert_eq!(romaji_to_hiragana("hon").unwrap(), "ほん");
        assert_eq!(romaji_to_hiragana("matcha").unwrap(), "まっちゃ");
        assert!(romaji_to_hiragana("xyz").is_none());
    }

    #[test]
    fn rule_filter() {
        assert!(rules_allow("v1", V1));
        assert!(!rules_allow("n", V1));
        assert!(rules_allow("v5k", V5));
        assert!(rules_allow("", V5));
    }
}
