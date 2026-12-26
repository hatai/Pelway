//! T3 の OTel の記録から、スレッドが変わった合図を取り出す。
//! 設計は `docs/superpowers/specs/agent-watch-otel-signal.md`。

use serde_json::{Map, Value};

use crate::inbox::valid_thread_id;

/// 合図として扱う記録の名前。T3 の内部の名前なので、T3 の更新で変わりうる。
const SIGNAL_NAMES: [&str; 2] = [
    "orchestrationV2.EventSink.write",
    "orchestrationV2.EventSink.writeIfRunCurrent",
];
const THREAD_ID_KEY: &str = "orchestration_v2.thread_id";

/// 合図の使い方。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    /// 合図を受け取らない。
    Off,
    /// 合図を受け取り、定期取得が見つけた変化と比べるだけ。通知は変えない。
    Shadow,
}

/// 設定の値を読む。使えない値は `Off` にし、理由を返す。
pub fn parse_mode(text: Option<&str>) -> (Mode, Option<&'static str>) {
    match text.map(str::trim) {
        None | Some("off") => (Mode::Off, None),
        Some("shadow") => (Mode::Shadow, None),
        Some("on") => (Mode::Off, Some("on-not-supported")),
        Some(_) => (Mode::Off, Some("unknown-mode")),
    }
}

/// スレッドの記録が書かれたという合図。何が起きたかは含まない。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Signal {
    pub thread_id: String,
    /// 記録の終了時刻（UNIX ミリ秒）。
    pub ended_ms: i64,
}

/// OTLP の JSON から合図を取り出す。形の崩れた記録は、それだけを飛ばす。
/// 記録の入れ物の形が違えば、受信できていると数えないようにエラーを返す。
pub fn extract_signals(body: &[u8]) -> Result<Vec<Signal>, serde_json::Error> {
    let root: Map<String, Value> = serde_json::from_slice(body)?;
    let mut signals = Vec::new();
    for resource in items(root.get("resourceSpans"))? {
        for scope in items(resource.get("scopeSpans"))? {
            signals.extend(items(scope.get("spans"))?.iter().filter_map(signal));
        }
    }
    Ok(signals)
}

/// 無ければ空とみなし、配列でなければエラーにする。
fn items(value: Option<&Value>) -> Result<&[Value], serde_json::Error> {
    match value {
        None => Ok(&[]),
        Some(Value::Array(items)) => Ok(items),
        Some(_) => Err(serde::de::Error::custom("expected an array")),
    }
}

fn signal(span: &Value) -> Option<Signal> {
    if !SIGNAL_NAMES.contains(&span.get("name")?.as_str()?) {
        return None;
    }
    // OTLP の JSON は 64 ビットの整数を文字列で表すが、数で送る実装もある
    let end = span.get("endTimeUnixNano")?;
    let ended_ns = end
        .as_u64()
        .or_else(|| end.as_str().and_then(|s| s.parse().ok()))?;
    let thread_id = span
        .get("attributes")?
        .as_array()?
        .iter()
        .find(|a| a.get("key").and_then(Value::as_str) == Some(THREAD_ID_KEY))?
        .get("value")?
        .get("stringValue")?
        .as_str()
        .filter(|id| valid_thread_id(id))?;
    Some(Signal {
        thread_id: thread_id.to_string(),
        ended_ms: i64::try_from(ended_ns / 1_000_000).ok()?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn span(name: &str, end: &str, thread: Option<&str>) -> serde_json::Value {
        let attrs = match thread {
            Some(id) => json!([{"key": "orchestration_v2.event_count", "value": {"intValue": "1"}},
                               {"key": "orchestration_v2.thread_id", "value": {"stringValue": id}}]),
            None => json!([]),
        };
        json!({"name": name, "endTimeUnixNano": end, "attributes": attrs})
    }
    fn body(spans: Vec<serde_json::Value>) -> Vec<u8> {
        json!({"resourceSpans": [{"scopeSpans": [{"spans": spans}]}]})
            .to_string()
            .into_bytes()
    }
    const WRITE: &str = "orchestrationV2.EventSink.write";
    const WRITE_RUN: &str = "orchestrationV2.EventSink.writeIfRunCurrent";
    const END: &str = "1798266895756876218";

    #[test]
    fn extracts_both_signal_names() {
        let got = extract_signals(&body(vec![
            span(WRITE, END, Some("a")),
            span(WRITE_RUN, END, Some("mcp:b")),
        ]))
        .unwrap();
        assert_eq!(
            got,
            vec![
                Signal {
                    thread_id: "a".into(),
                    ended_ms: 1_798_266_895_756
                },
                Signal {
                    thread_id: "mcp:b".into(),
                    ended_ms: 1_798_266_895_756
                },
            ]
        );
    }
    #[test]
    fn ignores_other_spans_and_missing_ids() {
        let got = extract_signals(&body(vec![
            span("orchestrationV2.EventSink.providerBatch", END, Some("a")),
            span("orchestrationV2.EventSink.writeOther", END, Some("a")),
            span(WRITE, END, None),
            span(WRITE, END, Some("")),
            span(WRITE, END, Some("--help")),
            span(WRITE, END, Some(&"a".repeat(1 << 20))),
        ]))
        .unwrap();
        assert!(got.is_empty());
    }
    #[test]
    fn malformed_span_does_not_hide_others() {
        let got = extract_signals(&body(vec![
            json!({"name": 42}),
            span(WRITE, "not-a-number", Some("a")),
            json!({"name": WRITE, "endTimeUnixNano": END, "attributes": "x"}),
            span(WRITE, END, Some("ok")),
        ]))
        .unwrap();
        assert_eq!(
            got.iter().map(|s| s.thread_id.as_str()).collect::<Vec<_>>(),
            ["ok"]
        );
    }
    #[test]
    fn end_time_may_be_a_json_number() {
        let mut s = span(WRITE, END, Some("a"));
        s["endTimeUnixNano"] = json!(1_798_266_895_756_876_218_u64);
        assert_eq!(
            extract_signals(&body(vec![s])).unwrap()[0].ended_ms,
            1_798_266_895_756
        );
    }
    #[test]
    fn empty_is_ok_and_garbage_is_err() {
        assert!(extract_signals(b"{}").unwrap().is_empty());
        assert!(
            extract_signals(br#"{"resourceSpans":[]}"#)
                .unwrap()
                .is_empty()
        );
        assert!(extract_signals(b"not json").is_err());
        assert!(extract_signals(b"").is_err());
        assert!(extract_signals(b"[]").is_err());
        // 形が変わったのに受信できていると数えると、途切れに気付けない
        for body in [
            r#"{"resourceSpans":"x"}"#,
            r#"{"resourceSpans":[{"scopeSpans":{}}]}"#,
            r#"{"resourceSpans":[{"scopeSpans":[{"spans":1}]}]}"#,
        ] {
            assert!(extract_signals(body.as_bytes()).is_err(), "{body}");
        }
    }
    #[test]
    fn mode_values() {
        assert_eq!(parse_mode(None), (Mode::Off, None));
        assert_eq!(parse_mode(Some("off\n")), (Mode::Off, None));
        assert_eq!(parse_mode(Some(" shadow\n")), (Mode::Shadow, None));
        assert_eq!(
            parse_mode(Some("on")),
            (Mode::Off, Some("on-not-supported"))
        );
        assert_eq!(parse_mode(Some("")), (Mode::Off, Some("unknown-mode")));
        assert_eq!(
            parse_mode(Some("Shadow")),
            (Mode::Off, Some("unknown-mode"))
        );
    }
}
