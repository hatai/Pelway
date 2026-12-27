//! 記録に残す前の伏せる処理。残すものを挙げ、挙げていないものはすべて伏せる。
//!
//! 残すのは、応答の形の変化を見つけるのに要るものだけである。知らない項目は、名前も
//! 中身も伏せる。提供元が項目を足したときに、識別子や自由な文が残らないようにするため。

use std::collections::BTreeMap;

use serde_json::Value;

/// 伏せた文字列、知らない項目の名前と中身の代わりに置く値。
pub const MASK: &str = "<redacted>";

/// 残す項目の位置と、その値の残し方。位置は項目名を `.` でつなぎ、配列は数えない。
/// 表にある位置と、その途中の項目だけ、名前を残す。
type Shape = [(&'static str, Keep)];

#[derive(Clone, Copy)]
enum Keep {
    /// 名前だけを残し、値は伏せる。
    Name,
    /// 0 以上の整数を残す。
    Count,
    /// 指定したモデル名を残す。
    Model,
    /// 挙げた値だけを残す。
    Codes(&'static [&'static str]),
}
use Keep::{Codes, Count, Model, Name};

const TYPES: Keep = Codes(&["object", "string", "integer"]);

const REQUEST: &Shape = &[
    ("model", Model),
    ("messages.role", Codes(&["system", "user", "assistant"])),
    ("messages.content.type", Codes(&["text"])),
    ("messages.content.text", Name),
    (
        "response_format.type",
        Codes(&["json_object", "json_schema"]),
    ),
    ("response_format.json_schema.name", Name),
    ("response_format.json_schema.strict", Name),
    ("response_format.json_schema.schema.type", TYPES),
    (
        "response_format.json_schema.schema.properties.summary.type",
        TYPES,
    ),
    (
        "response_format.json_schema.schema.properties.count.type",
        TYPES,
    ),
    (
        "response_format.json_schema.schema.required",
        Codes(&["summary", "count"]),
    ),
    (
        "response_format.json_schema.schema.additionalProperties",
        Name,
    ),
    ("input", Name),
    ("dimensions", Count),
];

const RESPONSE: &Shape = &[
    ("id", Name),
    ("request_id", Name),
    ("object", Codes(&["chat.completion", "list"])),
    ("created", Name),
    ("model", Model),
    ("system_fingerprint", Name),
    ("service_tier", Name),
    ("choices.index", Count),
    (
        "choices.finish_reason",
        Codes(&["stop", "length", "content_filter"]),
    ),
    ("choices.logprobs", Name),
    ("choices.message.role", Codes(&["assistant"])),
    ("choices.message.content", Name),
    ("choices.message.reasoning_content", Name),
    ("choices.message.refusal", Name),
    ("choices.message.annotations", Name),
    ("data.object", Codes(&["embedding"])),
    ("data.index", Count),
    ("data.embedding", Name),
    ("usage.prompt_tokens", Count),
    ("usage.completion_tokens", Count),
    ("usage.total_tokens", Count),
    ("usage.prompt_tokens_details.cached_tokens", Count),
    ("usage.completion_tokens_details.reasoning_tokens", Count),
];

/// 本文の中の JSON（台本のスキーマの応答）。
const REPLY: &Shape = &[("summary", Name), ("count", Name)];

/// 要求の本文を伏せる。`models` は、`model` の値として残すモデル名。
///
/// 結果をもう一度伏せても変わらない。記録の伏せ忘れは、この性質で見つける。
pub fn redact_request(body: &Value, models: &[&str]) -> Value {
    walk(body, "", REQUEST, models)
}

/// 応答の本文を伏せる。ほかは [`redact_request`] と同じ。
pub fn redact_response(body: &Value, models: &[&str]) -> Value {
    walk(body, "", RESPONSE, models)
}

fn walk(value: &Value, path: &str, shape: &Shape, models: &[&str]) -> Value {
    let keep = shape
        .iter()
        .find(|(known, _)| *known == path)
        .map_or(Name, |(_, keep)| *keep);
    match value {
        Value::Null | Value::Bool(_) => value.clone(),
        Value::Number(n) if matches!(keep, Count) && n.is_u64() => value.clone(),
        Value::Number(n) if n.is_f64() => Value::from(0.0),
        Value::Number(_) => Value::from(0),
        Value::String(s) => match keep {
            Codes(codes) if codes.contains(&s.as_str()) => value.clone(),
            Model if models.contains(&s.as_str()) => value.clone(),
            _ => Value::String(text(s)),
        },
        Value::Array(items) => items.iter().map(|v| walk(v, path, shape, models)).collect(),
        Value::Object(fields) => {
            // serde_json の並べ方は feature で変わる。文字列に戻す JSON のために、ここで並べる。
            let mut out = BTreeMap::new();
            for (name, value) in fields {
                let path = match path {
                    "" => name.clone(),
                    parent => format!("{parent}.{name}"),
                };
                // 項目名に `.` があると、別の位置と見分けられない。
                let known = !name.contains('.')
                    && shape.iter().any(|(known, _)| {
                        known
                            .strip_prefix(&path)
                            .is_some_and(|rest| rest.is_empty() || rest.starts_with('.'))
                    });
                if known {
                    out.insert(name.clone(), walk(value, &path, shape, models));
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
            let json = walk(&json, "", REPLY, &[]);
            if fenced.is_some() {
                format!("```json\n{json}\n```")
            } else {
                json.to_string()
            }
        }
        _ => MASK.to_owned(),
    }
}
