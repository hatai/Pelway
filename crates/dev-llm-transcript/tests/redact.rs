//! 伏せる処理の試験。伏せ忘れが無いことと、再生に要る形が残ることを確かめる。

use pelway_dev_llm_transcript::redact::{MASK, redact};
use serde_json::json;

const KEY: &str = "local-test-token";

#[test]
fn free_text_and_secrets_are_masked_wherever_they_appear() {
    let body = json!({
        "id": "cmpl-canary",
        "model": KEY,
        "object": "canary",
        "type": ["canary", "object"],
        "messages": [{"model": "m-1", "content": "stop"}],
        "created": 1_700_000_123,
        "account": {"number": 4_242_424, "balance": 12.5, "note": ["canary", {"x": "canary"}]},
        "canary さんの予定": true,
        KEY: 1,
        "choices": [{"index": 3, "finish_reason": "stop", "message": {
            "role": "assistant", "content": "canary の返事", "reasoning_content": "canary"}}],
        "error": {"message": format!("Incorrect API key: {KEY}"), "code": "canary"},
        "usage": {"prompt_tokens": 11, "note": "canary", "canary": 777_001, "seat": 777_002}
    });
    let redacted = redact(&body, &["m-1"]);
    let text = redacted.to_string();
    for leak in [
        "canary",
        KEY,
        "4242424",
        "1700000123",
        "12.5",
        "77700",
        "seat",
        "account",
        "stop\"}]",
    ] {
        assert!(!text.contains(leak), "{leak} が残っている: {text}");
    }
    // 形（項目名・役割・終わり方・利用量・順番）は残る。
    let choice = &redacted["choices"][0];
    assert_eq!(choice["index"], 3);
    assert_eq!(choice["finish_reason"], "stop");
    assert_eq!(choice["message"]["role"], "assistant");
    assert_eq!(choice["message"]["content"], MASK);
    assert_eq!(redacted["usage"]["prompt_tokens"], 11);
    assert_eq!(redacted["messages"][0]["model"], "m-1");
    assert_eq!(redacted["type"], json!([MASK, "object"]));
    assert_eq!(redact(&redacted, &["m-1"]), redacted);
}

#[test]
fn json_inside_text_keeps_only_the_scenario_shape() {
    let inner = r#"{"summary":"canary","count":42,"type":"canary","canary":"canary"}"#;
    let expected = r#"{"<redacted>":"<redacted>","count":0,"summary":"<redacted>"}"#;
    let redacted = redact(&json!({"content": inner}), &[]);
    assert_eq!(redacted["content"], expected);
    let fenced = redact(&json!({"content": format!("```json\n{inner}\n```")}), &[]);
    assert_eq!(fenced["content"], format!("```json\n{expected}\n```"));
    assert_eq!(redact(&fenced, &[]), fenced);
    // 空の本文は、それ自体が応答の形なので残す。
    assert_eq!(redact(&json!({"content": ""}), &[])["content"], "");
}
