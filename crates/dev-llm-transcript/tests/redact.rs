//! 伏せる処理の試験。伏せ忘れが無いことと、再生に要る形が残ることを確かめる。

use pelway_dev_llm_transcript::redact::{MASK, redact_request, redact_response};
use serde_json::json;

const KEY: &str = "local-test-token";

#[test]
fn free_text_and_secrets_are_masked_wherever_they_appear() {
    let body = json!({
        "id": "cmpl-canary",
        "model": KEY,
        "object": "canary",
        "type": ["canary", "object"],
        "created": 1_700_000_123,
        "account": {"number": 4_242_424, "balance": 12.5, "note": ["canary", {"x": "canary"}]},
        "canary さんの予定": true,
        KEY: 1,
        "choices": [{"index": 3, "finish_reason": "stop", "message": {
            "role": "assistant", "content": "canary の返事", "reasoning_content": "canary"}}],
        "error": {"message": format!("Incorrect API key: {KEY}"), "code": "canary"},
        "usage": {"prompt_tokens": 11, "note": "canary", "canary": 777_001, "seat": 777_002}
    });
    let redacted = redact_response(&body, &["m-1"]);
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
    assert_eq!(redact_response(&redacted, &["m-1"]), redacted);
}

/// 残す名前と値でも、別の位置にあれば伏せる。
#[test]
fn known_names_in_other_places_are_masked() {
    let response = json!({
        "model": "m-1",
        "index": 4242,
        "choices": [{"index": 1, "model": "m-1", "message": {
            "annotations": [{"index": 4242, "type": "text"}], "finish_reason": "stop"}}],
        "usage": {"index": 4242, "total_tokens": {"total_tokens": 4242}},
        "usage.total_tokens": 4242
    });
    let expected = json!({
        "model": "m-1",
        MASK: MASK,
        "choices": [{"index": 1, MASK: MASK, "message": {
            "annotations": [{MASK: MASK}], MASK: MASK}}],
        "usage": {MASK: MASK, "total_tokens": {MASK: MASK}}
    });
    assert_eq!(redact_response(&response, &["m-1"]), expected);

    let request = json!({"model": "m-1", "dimensions": 8, "usage": {"total_tokens": 4242},
        "messages": [{"role": "stop", "model": "m-1"}]});
    let expected = json!({"model": "m-1", "dimensions": 8, MASK: MASK,
        "messages": [{"role": MASK, MASK: MASK}]});
    assert_eq!(redact_request(&request, &["m-1"]), expected);
}

#[test]
fn json_inside_text_keeps_only_the_scenario_shape() {
    let mask = |content: &str| {
        let body = json!({"choices": [{"message": {"content": content}}]});
        let content = &redact_response(&body, &[])["choices"][0]["message"]["content"];
        content.as_str().unwrap().to_owned()
    };
    let inner = r#"{"summary":"canary","count":42,"type":"canary","canary":"canary"}"#;
    let expected = r#"{"<redacted>":"<redacted>","count":0,"summary":"<redacted>"}"#;
    assert_eq!(mask(inner), expected);
    let fenced = mask(&format!("```json\n{inner}\n```"));
    assert_eq!(fenced, format!("```json\n{expected}\n```"));
    assert_eq!(mask(&fenced), fenced);
    // 空の本文は、それ自体が応答の形なので残す。
    assert_eq!(mask(""), "");
}
