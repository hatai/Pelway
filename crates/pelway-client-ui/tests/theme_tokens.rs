//! テーマとトークンの検査。
//!
//! - テーマの enum がちょうど 4 つ（light・dark・light-high-contrast・dark-high-contrast）。
//! - `.slint` が参照しているトークン名が、許可された一覧にあること。
//! - 許可された一覧 [`TOKEN_NAMES`] が正本 JSON
//!   （`docs/design-system/tokens/pelway.tokens.json`）の `color.<theme>` の
//!   トークン名と一致すること。
//! - その写しのバイト列が、正本と一致すること
//!   （名前の照合だけでは値や構造のずれを検出できないため）。
//! - Rust が返すトークンの値（色）が正本 JSON の `$value` と一致すること。

use pelway_client_ui::theme::{TOKEN_NAMES, Theme, token_value};

const SLINT: &str = include_str!("../ui/main.slint");
const CANONICAL_TOKENS: &str =
    include_str!("../../../docs/design-system/tokens/pelway.tokens.json");
const COPIED_TOKENS: &str = include_str!("../tokens/pelway.tokens.json");

// ---- 正本 JSON の最小の読み取り（std だけ） ----
//
// このテストに必要なのは「オブジェクトのキー」「$value の形（文字列か、
// colorSpace / components / alpha を持つオブジェクトか）」「components と alpha の数値」
// だけのため、真偽値・null の中身は読まずに読み飛ばす。
// 限界: キーと文字列の値のエスケープは解かない（正本のキー名と colorSpace の値に
// エスケープはない。スキャナは文字列リテラルを解釈しないため、コメントにも色の値の
// パターンを書かない運用と同じく、この読み方の前提は docs/worklog/client.md に記録）。

/// 構造だけを読んだ JSON の値。
enum Json {
    /// オブジェクト（キーと値の並び）。
    Object(Vec<(String, Json)>),
    /// 配列。
    Array(Vec<Json>),
    /// 文字列（参照などの判定に使う）。
    Str(String),
    /// 数値（components・alpha の読み取りに使う）。
    Number(f64),
    /// 真偽値・null（中身は使わない）。
    Scalar,
}

/// JSON の構造を読む読み取り器。
struct JsonReader<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> JsonReader<'a> {
    fn new(text: &'a str) -> Self {
        Self {
            bytes: text.as_bytes(),
            pos: 0,
        }
    }

    fn peek(&self) -> Option<u8> {
        self.bytes.get(self.pos).copied()
    }

    fn skip_ws(&mut self) {
        while matches!(self.peek(), Some(b' ' | b'\n' | b'\r' | b'\t')) {
            self.pos += 1;
        }
    }

    fn expect(&mut self, byte: u8, what: &str) {
        assert_eq!(
            self.peek(),
            Some(byte),
            "正本 JSON が読めない（{what} を期待）: バイト位置 {pos}",
            pos = self.pos
        );
        self.pos += 1;
    }

    /// 文字列を読み、引用符の内側の部分を返す（エスケープは解かない）。
    fn read_string(&mut self) -> &'a str {
        self.expect(b'"', "文字列の開始");
        let start = self.pos;
        while let Some(c) = self.peek() {
            match c {
                b'"' => {
                    let raw = std::str::from_utf8(&self.bytes[start..self.pos])
                        .expect("正本 JSON は UTF-8 のこと");
                    self.pos += 1;
                    return raw;
                }
                // エスケープの 2 バイト目（" \ / b f n r t u）は常に ASCII。
                b'\\' => self.pos += 2,
                _ => self.pos += 1,
            }
        }
        panic!("正本 JSON の文字列が閉じていない: バイト位置 {start}");
    }

    fn read_value(&mut self) -> Json {
        self.skip_ws();
        match self.peek() {
            Some(b'{') => self.read_object(),
            Some(b'[') => self.read_array(),
            Some(b'"') => Json::Str(self.read_string().to_owned()),
            Some(c) if c == b'-' || c.is_ascii_digit() => self.read_number(),
            Some(b't' | b'f' | b'n') => {
                // true / false / null: 次の区切りまで読み飛ばす（中身は使わない）。
                while !matches!(self.peek(), None | Some(b',' | b'}' | b']')) {
                    self.pos += 1;
                }
                Json::Scalar
            }
            None => panic!("正本 JSON が途中で終わっている: バイト位置 {}", self.pos),
            _ => panic!("正本 JSON の値が読めない: バイト位置 {}", self.pos),
        }
    }

    /// 数値を読む（次の区切りまでを f64 として解釈する）。
    fn read_number(&mut self) -> Json {
        let start = self.pos;
        while !matches!(self.peek(), None | Some(b',' | b'}' | b']')) {
            self.pos += 1;
        }
        let raw = std::str::from_utf8(&self.bytes[start..self.pos])
            .expect("正本 JSON は UTF-8 のこと")
            .trim();
        let n: f64 = raw
            .parse()
            .unwrap_or_else(|e| panic!("正本 JSON の数値 {raw} が読めない: {e}"));
        Json::Number(n)
    }

    fn read_object(&mut self) -> Json {
        self.expect(b'{', "オブジェクトの開始");
        let mut entries = Vec::new();
        loop {
            self.skip_ws();
            match self.peek() {
                Some(b'}') => {
                    self.pos += 1;
                    return Json::Object(entries);
                }
                Some(b',') => self.pos += 1,
                Some(b'"') => {
                    let key = self.read_string().to_string();
                    self.skip_ws();
                    self.expect(b':', "キーのあとのコロン");
                    entries.push((key, self.read_value()));
                }
                _ => panic!(
                    "正本 JSON のオブジェクトが読めない: バイト位置 {}",
                    self.pos
                ),
            }
        }
    }

    fn read_array(&mut self) -> Json {
        self.expect(b'[', "配列の開始");
        let mut items = Vec::new();
        loop {
            self.skip_ws();
            match self.peek() {
                Some(b']') => {
                    self.pos += 1;
                    return Json::Array(items);
                }
                Some(b',') => self.pos += 1,
                // 要素は読み飛ばす（このテストで配列の中身は使わない）。
                _ => {
                    items.push(self.read_value());
                }
            }
        }
    }
}

/// オブジェクトからキーに対応する値を引く。
fn object_get<'j>(json: &'j Json, key: &str) -> Option<&'j Json> {
    let Json::Object(entries) = json else {
        return None;
    };
    entries.iter().find(|(k, _)| k == key).map(|(_, v)| v)
}

/// 正本 JSON を最後まで読む。読み残しがあればパニックする。
fn parse_canonical() -> Json {
    let mut reader = JsonReader::new(CANONICAL_TOKENS);
    let json = reader.read_value();
    reader.skip_ws();
    assert!(
        reader.peek().is_none(),
        "正本 JSON の終わり以降に読んでいない文字がある: バイト位置 {}",
        reader.pos
    );
    json
}

/// 正本 JSON の `color.<theme>` の直下にあるトークン名（昇順）。
///
/// `$` 始まりのメタキー（`$description` など）と `mobile` のような子グループ
/// （`$value` を直接持たないもの）は除く。デスクトップクライアントが使うのは
/// プラットフォームをまたぐ普通の名前の側。
fn canonical_color_token_names(json: &Json, theme: &str) -> Vec<String> {
    let color = object_get(json, "color").expect("正本 JSON に color グループがあること");
    let theme_obj = object_get(color, theme)
        .unwrap_or_else(|| panic!("正本 JSON の color にテーマ {theme} があること"));
    let Json::Object(entries) = theme_obj else {
        panic!("正本 JSON の color.{theme} がオブジェクトでない");
    };
    let mut names: Vec<String> = entries
        .iter()
        .filter(|(k, v)| {
            !k.starts_with('$') && matches!(v, Json::Object(_)) && object_get(v, "$value").is_some()
        })
        .map(|(k, _)| k.clone())
        .collect();
    names.sort();
    names
}

/// 正本 JSON の `color.<theme>.<token>` の `$value` を `(alpha, r, g, b)` で返す。
///
/// `$value` が文字列（DTCG の参照）や、colorSpace が srgb 以外・components が
/// 3つの数値でないなど、直接の色として読めない形なら `None`。
fn canonical_color_token_value(
    json: &Json,
    theme: &str,
    token: &str,
) -> Option<(f64, f64, f64, f64)> {
    let color = object_get(json, "color")?;
    let theme_obj = object_get(color, theme)?;
    let token_obj = object_get(theme_obj, token)?;
    let value = object_get(token_obj, "$value")?;
    if matches!(value, Json::Str(_)) {
        return None;
    }
    let Json::Str(space) = object_get(value, "colorSpace")? else {
        return None;
    };
    if *space != "srgb" {
        return None;
    }
    let Json::Array(items) = object_get(value, "components")? else {
        return None;
    };
    let mut rgb = [0.0f64; 3];
    if items.len() != 3 {
        return None;
    }
    for (slot, item) in rgb.iter_mut().zip(items) {
        let Json::Number(n) = item else {
            return None;
        };
        *slot = *n;
    }
    let alpha = match object_get(value, "alpha") {
        Some(Json::Number(n)) => *n,
        _ => 1.0,
    };
    Some((alpha, rgb[0], rgb[1], rgb[2]))
}

/// [`TOKEN_NAMES`] を昇順にしたもの（正本との照合用）。
fn sorted_token_names() -> Vec<String> {
    let mut names = TOKEN_NAMES.to_vec();
    names.sort_unstable();
    names.into_iter().map(str::to_string).collect()
}

/// `DesignTokens.<name>` 参照の <name> をすべて抜き出す（std だけの簡易スキャン）。
fn design_token_refs(text: &str) -> Vec<String> {
    let marker = "DesignTokens.";
    let mut names = Vec::new();
    let mut rest = text;
    while let Some(pos) = rest.find(marker) {
        let after = &rest[pos + marker.len()..];
        let name: String = after
            .chars()
            .take_while(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == '-')
            .collect();
        if !name.is_empty() {
            names.push(name);
        }
        rest = after;
    }
    names.sort();
    names.dedup();
    names
}

#[test]
fn theme_enum_has_exactly_four_variants() {
    assert_eq!(Theme::ALL.len(), 4, "テーマはちょうど 4 つ");
    let mut names: Vec<&str> = Theme::ALL.iter().map(|t| t.name()).collect();
    names.sort_unstable();
    assert_eq!(
        names,
        ["dark", "dark-high-contrast", "light", "light-high-contrast"],
        "テーマ名は light・dark・light-high-contrast・dark-high-contrast だけ"
    );
}

#[test]
fn theme_name_round_trip() {
    for theme in Theme::ALL {
        assert_eq!(Theme::from_name(theme.name()), Some(theme));
    }
    assert_eq!(
        Theme::from_name("light-accessible"),
        None,
        "17:30 の記録の古い名前は受け付けない"
    );
    assert_eq!(Theme::from_name("dark-accessible"), None);
    assert_eq!(Theme::from_name("unknown"), None);
}

#[test]
fn token_names_have_no_duplicates() {
    let mut sorted = TOKEN_NAMES.to_vec();
    sorted.sort_unstable();
    let len_before = sorted.len();
    sorted.dedup();
    assert_eq!(len_before, sorted.len(), "トークン名に重複がないこと");
}

/// 読めないトークン（正本の `$value` が直接の色でないもの）。
///
/// どれも4テーマすべてで `{color.<theme>.<名前>}` の形の参照（DTCG のエイリアス）。
/// 自分で参照を解決して値を作らないため、これらのトークンは値なし（`None`）のまま残す。
/// 組の2つ目は、同じテーマの中の参照先の名前。
const UNREADABLE_TOKENS: &[(&str, &str)] = &[
    ("avatar-human-bg-section", "avatar-human-bg"),
    ("step-line-done", "sub"),
    ("step-line-todo", "track"),
    ("ws-mark-count", "acc"),
    ("ws-mark-current-bg", "ink"),
    ("ws-mark-current-fg", "tile"),
];

/// JSON の成分（0〜1）から 8 bit のチャネルの期待値を作る丸め。
///
/// 実装（`slint::Color::from_argb_f32`）と同じ決まりをテスト側で独立に書く:
/// JSON の f64 を f32 に変換してから 255 を掛け、0.5 を引いて切り上げる
/// （×255 が .5 ちょうどのときは切り捨て、それ以外は最近接に丸まる。
/// f64 のまま計算すると f32 の掛け算の丸め（例: `0.1f32 * 255.0 == 25.5`
/// ちょうど）を再現できないため、実装と同じ f32 の経路で計算する）。
///
/// 共通の関数を 1 か所にまとめて実装とテストの両方から使う形にはしない。
/// 実装の丸めは `slint::Color::from_argb_f32` の中で行われるため、共通化に
/// は実装を自前の丸め（`from_argb_u8`）への書き換えが要り、この slint の
/// 丸めと自前の丸めが全チャネルで同じ値になる保証を新たに作ることになる
/// （画面の見た目を変えるリスク）。テストが同じ決まりを独立に書くことで、
/// 実装が正本の成分を正しく Slint に渡していることを完全一致で検査できる。
fn expected_channel(json_value: f64) -> u8 {
    let scaled = json_value as f32 * 255.0f32;
    (scaled - 0.5).ceil() as u8
}

/// 実装の色のチャネル（0〜255）が、正本 JSON の成分からこのテストの決まりで
/// 作った期待値と完全に一致すること（許容幅なし）。
fn assert_channel(theme: &str, token: &str, what: &str, json_value: f64, channel: u8) {
    assert_eq!(
        channel,
        expected_channel(json_value),
        "{theme}/{token} の {what}: 実装のチャネルが正本 JSON の成分の丸めと一致しない"
    );
}

#[test]
fn token_values_match_canonical_json() {
    // 4テーマすべてで、TOKEN_NAMES の各トークンについて、Rust が返す値が
    // 正本 JSON の $value（srgb の成分と alpha）と一致すること。
    // 読めないトークン（UNREADABLE_TOKENS）は両方とも値なしであること。
    let json = parse_canonical();
    for theme in Theme::ALL {
        let mut filled = 0usize;
        for token in TOKEN_NAMES {
            let expected = canonical_color_token_value(&json, theme.name(), token);
            let got = token_value(theme, token);
            if UNREADABLE_TOKENS.iter().any(|(name, _)| name == token) {
                assert!(
                    expected.is_none(),
                    "{token} は読めないトークンの前提（正本の $value が直接の色でない）"
                );
                assert!(
                    got.is_none(),
                    "読めないトークン {theme:?}/{token} に値を入れていないこと"
                );
                continue;
            }
            let Some((exp_a, exp_r, exp_g, exp_b)) = expected else {
                panic!(
                    "正本の {}/{token} が直接の色として読める前提が崩れた",
                    theme.name()
                );
            };
            let got = got.unwrap_or_else(|| {
                panic!(
                    "トークン {}/{token} の値が None（実装が正本を読めていない）",
                    theme.name()
                )
            });
            assert_channel(theme.name(), token, "alpha", exp_a, got.alpha());
            assert_channel(theme.name(), token, "red", exp_r, got.red());
            assert_channel(theme.name(), token, "green", exp_g, got.green());
            assert_channel(theme.name(), token, "blue", exp_b, got.blue());
            filled += 1;
        }
        assert_eq!(
            filled,
            TOKEN_NAMES.len() - UNREADABLE_TOKENS.len(),
            "テーマ {} で値を入れたトークンの件数（読めないトークンを除く）",
            theme.name()
        );
    }
}

#[test]
fn unreadable_tokens_match_canonical_json_forms() {
    // 読めないトークンの前提: 4テーマすべてで正本の $value が、同じテーマの決まった
    // 色への参照であること。直接の色になったときも、参照先が変わったときも落ちる。
    // 直接の色になったときは UNREADABLE_TOKENS から外して値を入れてよいかを確かめる。
    let json = parse_canonical();
    for theme in Theme::ALL {
        let theme = theme.name();
        for (token, target) in UNREADABLE_TOKENS {
            let value = object_get(&json, "color")
                .and_then(|color| object_get(color, theme))
                .and_then(|tokens| object_get(tokens, token))
                .and_then(|entry| object_get(entry, "$value"));
            let Some(Json::Str(reference)) = value else {
                panic!("正本の {theme}/{token} の $value が参照でない（前提の見直し）");
            };
            assert_eq!(
                *reference,
                format!("{{color.{theme}.{target}}}"),
                "正本の {theme}/{token} の参照先"
            );
            assert!(
                canonical_color_token_value(&json, theme, target).is_some(),
                "参照先 {theme}/{target} が直接の色として読めること"
            );
        }
    }
}

#[test]
fn slint_design_token_refs_are_all_known() {
    let refs = design_token_refs(SLINT);
    assert!(
        !refs.is_empty(),
        "ui/main.slint は DesignTokens を参照していること（骨組み）"
    );
    for name in &refs {
        assert!(
            TOKEN_NAMES.contains(&name.as_str()),
            ".slint が参照するトークン {name} が一覧にない"
        );
    }
}

#[test]
fn slint_does_not_define_its_own_token_names() {
    // global DesignTokens のプロパティ名も一覧のトークン名だけ。
    // `in-out property <brush> xxx;` の形を抜き出す（DesignTokens ブロック内のみ。
    // 値は Rust から設定するため in-out。.slint の中に色の値は書かない）。
    let start = SLINT
        .find("export global DesignTokens")
        .expect("DesignTokens global があること");
    let end = SLINT[start..]
        .find('}')
        .map(|i| start + i)
        .expect("DesignTokens の閉じ括弧");
    let block = &SLINT[start..end];
    for line in block.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("in-out property <brush> ") {
            let name = rest.trim_end_matches(';').trim();
            assert!(
                TOKEN_NAMES.contains(&name),
                "DesignTokens のプロパティ {name} がトークン一覧にない"
            );
        }
    }
}

#[test]
fn canonical_json_has_color_tokens_for_every_theme() {
    let json = parse_canonical();
    for theme in Theme::ALL {
        let names = canonical_color_token_names(&json, theme.name());
        assert!(
            !names.is_empty(),
            "正本 JSON の color.{} にトークンが少なくとも1つあること",
            theme.name()
        );
    }
}

#[test]
fn token_names_match_canonical_json() {
    // 正本（tokens/pelway.tokens.json の color.<theme>）のトークン名と
    // TOKEN_NAMES が一致すること。正本で名前が増えた・消えた・変わったら
    // このテストが落ちる（Rust 側だけの自己整合では保証にならない）。
    let json = parse_canonical();
    let expected = sorted_token_names();
    for theme in Theme::ALL {
        assert_eq!(
            canonical_color_token_names(&json, theme.name()),
            expected,
            "TOKEN_NAMES が正本 JSON の color.{} のトークン名と一致すること\
             （正本に増えた名前は TOKEN_NAMES に足し、正本から消えた名前は\
             .slint で使っていないか確かめてから除く）",
            theme.name()
        );
    }
}

// ---- 写しと正本の一致 ----

#[test]
fn token_copy_bytes_match_canonical() {
    // docs/design-system/tokens/pelway.tokens.json を byte 単位で写したものが
    // crates/pelway-client-ui/tokens/pelway.tokens.json。名前の照合
    // （token_names_match_canonical_json）だけでは値や構造のずれを検出できないため、
    // 正本を直接取り込み、バイト列を比べる。
    assert_eq!(
        COPIED_TOKENS.as_bytes(),
        CANONICAL_TOKENS.as_bytes(),
        "crates/pelway-client-ui/tokens/pelway.tokens.json のバイト列が正本と違う"
    );
}
