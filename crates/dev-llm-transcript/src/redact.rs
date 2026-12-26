//! 記録に残す前の伏せる処理。残すものを挙げ、挙げていないものはすべて伏せる。
//!
//! 知らない項目が増えても値が漏れないよう、「伏せる項目」ではなく「残す項目」で決める。
//! 残すのは、応答の形の変化を見つけるのに要るものだけである。

use std::collections::BTreeMap;

use serde_json::Value;

/// 伏せた文字列と項目名の代わりに置く値。
pub const MASK: &str = "<redacted>";

/// 短い符号を値に持つ項目。符号の形（[`is_code`]）の値だけを残す。
const CODE_KEYS: [&str; 5] = ["object", "role", "type", "finish_reason", "model"];

/// 0 以上の整数を残す項目。`usage` の下の整数も残す。
const COUNT_KEYS: [&str; 2] = ["index", "dimensions"];

/// 本文の中の JSON で残す項目名。台本のスキーマ（`lib.rs`）の項目に限る。
pub(crate) const REPLY_KEYS: [&str; 2] = ["summary", "count"];

/// `body` を伏せる。`known` は鍵や入力文など、どこに現れても残さない文字列。
///
/// 結果をもう一度伏せても変わらない。記録の伏せ忘れは、この性質で見つける。
pub fn redact(body: &Value, known: &[&str]) -> Value {
    walk(body, "", Place::Wire, known)
}

/// 値のある場所。
#[derive(Clone, Copy, PartialEq)]
enum Place {
    /// 提供元とやり取りする JSON。
    Wire,
    /// その中の `usage` の下。
    Usage,
    /// 本文の文字列の中の JSON（モデルか利用者が書いたもの）。
    Text,
}

fn walk(value: &Value, key: &str, place: Place, known: &[&str]) -> Value {
    match value {
        Value::Null | Value::Bool(_) => value.clone(),
        Value::Number(n) => {
            let keep = place == Place::Usage || (place == Place::Wire && COUNT_KEYS.contains(&key));
            if keep && n.is_u64() {
                value.clone()
            } else if n.is_f64() {
                Value::from(0.0)
            } else {
                Value::from(0)
            }
        }
        Value::String(s) => {
            let keep = place != Place::Text
                && CODE_KEYS.contains(&key)
                && is_code(s)
                && (key == "model" || !s.contains(|c: char| c.is_ascii_digit()))
                && !contains_any(s, known);
            Value::String(if keep { s.clone() } else { text(s, known) })
        }
        Value::Array(items) => items.iter().map(|v| walk(v, key, place, known)).collect(),
        Value::Object(fields) => {
            // serde_json の並べ方は feature で変わる。文字列に戻す JSON のために、ここで並べる。
            let mut out = BTreeMap::new();
            for (name, value) in fields {
                let place = match place {
                    Place::Wire if name == "usage" => Place::Usage,
                    other => other,
                };
                let keep = match place {
                    Place::Text => REPLY_KEYS.contains(&name.as_str()),
                    Place::Wire | Place::Usage => is_field_name(name) && !contains_any(name, known),
                };
                let kept = if keep { name.as_str() } else { MASK };
                out.insert(kept.to_owned(), walk(value, name, place, known));
            }
            Value::Object(out.into_iter().collect())
        }
    }
}

/// 自由な文を伏せる。JSON（コードフェンス付きも含む）なら、ゲートウェイの検証に要る形だけを残す。
fn text(s: &str, known: &[&str]) -> String {
    if s.is_empty() {
        return String::new();
    }
    let trimmed = s.trim();
    let fenced = trimmed
        .strip_prefix("```")
        .and_then(|rest| rest.strip_suffix("```"))
        .map(|rest| rest.trim_start_matches("json").trim());
    match serde_json::from_str::<Value>(fenced.unwrap_or(trimmed)) {
        Ok(json) if json.is_object() || json.is_array() => {
            let json = walk(&json, "", Place::Text, known);
            if fenced.is_some() {
                format!("```json\n{json}\n```")
            } else {
                json.to_string()
            }
        }
        _ => MASK.to_owned(),
    }
}

/// モデル名や終わり方のような、短い ASCII の符号か。
pub(crate) fn is_code(s: &str) -> bool {
    is_short_ascii(s, "_-./")
}

fn is_field_name(s: &str) -> bool {
    is_short_ascii(s, "_-$")
}

fn is_short_ascii(s: &str, marks: &str) -> bool {
    (1..=64).contains(&s.len())
        && s.chars()
            .all(|c| c.is_ascii_alphanumeric() || marks.contains(c))
}

fn contains_any(s: &str, known: &[&str]) -> bool {
    known.iter().any(|k| !k.is_empty() && s.contains(k))
}
