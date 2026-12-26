//! 記録に残す前の伏せる処理。残すものを挙げ、挙げていないものはすべて伏せる。
//!
//! 残すのは、応答の形の変化を見つけるのに要るものだけである。知らない項目は、名前も
//! 中身も伏せる。提供元が項目を足したときに、識別子や自由な文が残らないようにするため。

use std::collections::BTreeMap;

use serde_json::Value;

/// 伏せた文字列、知らない項目の名前と中身の代わりに置く値。
pub const MASK: &str = "<redacted>";

/// 名前を残す項目。値は、下の 2 つの表に無ければ伏せる。
#[rustfmt::skip]
const FIELDS: &[&str] = &[
    // 要求
    "model", "messages", "role", "content", "type", "text", "input", "dimensions", "encoding_format",
    "response_format", "json_schema", "name", "strict", "schema", "properties", "required",
    "additionalProperties", "summary", "count",
    // 応答
    "id", "request_id", "object", "created", "choices", "index", "message", "reasoning_content",
    "refusal", "annotations", "logprobs", "finish_reason", "system_fingerprint", "service_tier",
    "data", "embedding", "usage", "prompt_tokens_details", "completion_tokens_details",
];

/// 0 以上の整数を残す項目。
#[rustfmt::skip]
const COUNTS: &[&str] = &[
    "index", "dimensions", "prompt_tokens", "completion_tokens", "total_tokens", "cached_tokens",
    "reasoning_tokens",
];

/// 文字列を残す項目と、残す値。モデル名は [`redact`] の引数で受ける。
const CODES: &[(&str, &[&str])] = &[
    ("role", &["system", "user", "assistant"]),
    ("object", &["chat.completion", "list", "embedding"]),
    (
        "type",
        &[
            "text",
            "json_object",
            "json_schema",
            "object",
            "string",
            "integer",
        ],
    ),
    ("finish_reason", &["stop", "length", "content_filter"]),
    ("required", REPLY_FIELDS),
];

/// 本文の中の JSON で残す項目名。台本のスキーマ（`lib.rs`）の項目に限る。
const REPLY_FIELDS: &[&str] = &["summary", "count"];

/// `body` を伏せる。`models` は、`model` の値として残すモデル名。
///
/// 結果をもう一度伏せても変わらない。記録の伏せ忘れは、この性質で見つける。
pub fn redact(body: &Value, models: &[&str]) -> Value {
    walk(body, "", false, models)
}

/// `in_text` は、本文の文字列の中の JSON（モデルか利用者が書いたもの）かどうか。
fn walk(value: &Value, field: &str, in_text: bool, models: &[&str]) -> Value {
    match value {
        Value::Null | Value::Bool(_) => value.clone(),
        Value::Number(n) if !in_text && n.is_u64() && COUNTS.contains(&field) => value.clone(),
        Value::Number(n) if n.is_f64() => Value::from(0.0),
        Value::Number(_) => Value::from(0),
        Value::String(s) => {
            let known = CODES
                .iter()
                .any(|(name, codes)| *name == field && codes.contains(&s.as_str()))
                || (field == "model" && models.contains(&s.as_str()));
            Value::String(if known && !in_text {
                s.clone()
            } else {
                text(s)
            })
        }
        Value::Array(items) => items
            .iter()
            .map(|v| walk(v, field, in_text, models))
            .collect(),
        Value::Object(fields) => {
            // serde_json の並べ方は feature で変わる。文字列に戻す JSON のために、ここで並べる。
            let mut out = BTreeMap::new();
            let kept = if in_text { REPLY_FIELDS } else { FIELDS };
            for (name, value) in fields {
                if kept.contains(&name.as_str()) || (!in_text && COUNTS.contains(&name.as_str())) {
                    out.insert(name.clone(), walk(value, name, in_text, models));
                } else {
                    out.insert(MASK.to_owned(), Value::from(MASK));
                }
            }
            Value::Object(out.into_iter().collect())
        }
    }
}

/// 自由な文を伏せる。JSON（コードフェンス付きも含む）なら、ゲートウェイの検証に要る形だけを残す。
fn text(s: &str) -> String {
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
            let json = walk(&json, "", true, &[]);
            if fenced.is_some() {
                format!("```json\n{json}\n```")
            } else {
                json.to_string()
            }
        }
        _ => MASK.to_owned(),
    }
}
