//! 記録するコマンドの試験。提供元の代わりに、ループバックの偽サーバーへつなぐ。

use axum::body::Bytes;
use axum::http::{HeaderMap, StatusCode, Uri};
use pelway_dev_llm_transcript::{Transcript, record, replay};
use pelway_llm::{ProviderConfig, ResponseFormatCapability, SecretToken};
use serde_json::{Value, json};

const KEY: &str = "local-test-token";

/// 鍵と入力を、応答のあちこちにそのまま返す提供元。
async fn upstream(status: StatusCode) -> String {
    let app = axum::Router::new().fallback(move |uri: Uri, headers: HeaderMap, body: Bytes| async move {
        assert_eq!(headers["authorization"], format!("Bearer {KEY}"));
        let request: Value = serde_json::from_slice(&body).unwrap();
        let usage = json!({"prompt_tokens": 11, "completion_tokens": 7, "total_tokens": 18,
            "prompt_tokens_details": {"cached_tokens": 4}});
        let reply = if uri.path() == "/v1/embeddings" {
            let one = |i: usize| json!({"object": "embedding", "index": i, "embedding": [0.25, -0.5, 0.75]});
            json!({"object": "list", "model": request["model"], "data": [one(0), one(1)],
                "usage": {"prompt_tokens": 5, "total_tokens": 5}})
        } else {
            let content = if request.get("response_format").is_some() {
                "```json\n{\"summary\": \"canary の要約\", \"count\": 2}\n```".to_owned()
            } else {
                format!("canary {KEY} {}", request["messages"])
            };
            json!({"id": "cmpl-canary", "object": "chat.completion", "created": 1_700_000_123,
                "model": request["model"], "request_id": KEY,
                "choices": [{"index": 0, "finish_reason": "stop",
                    "message": {"role": "assistant", "content": content}}],
                "usage": usage})
        };
        (status, reply.to_string())
    });
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base_url = format!("http://{}/v1", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, app).await });
    base_url
}

fn config(base_url: &str, format: ResponseFormatCapability) -> ProviderConfig {
    ProviderConfig::new("mock", base_url, "mock-chat", "mock-embed", format)
}

#[tokio::test]
async fn recording_masks_key_and_text_then_replays() {
    let base_url = upstream(StatusCode::OK).await;
    for format in [
        ResponseFormatCapability::JsonObject,
        ResponseFormatCapability::JsonSchema,
    ] {
        let transcript = record(&config(&base_url, format), "v1", &SecretToken::new(KEY))
            .await
            .unwrap();
        let text = transcript.to_jsonl();
        assert_eq!(text.lines().count(), 4, "{text}");
        for leak in [KEY, "canary", "1700000123", "0.25", "架空"] {
            assert!(!text.contains(leak), "{leak} が残っている: {text}");
        }
        replay(&Transcript::parse(&text).unwrap()).await.unwrap();
    }
}

#[tokio::test]
async fn rejected_reply_is_not_recorded() {
    let base_url = upstream(StatusCode::UNAUTHORIZED).await;
    let error = record(
        &config(&base_url, ResponseFormatCapability::JsonObject),
        "v1",
        &SecretToken::new(KEY),
    )
    .await
    .unwrap_err();
    assert!(error.contains("401"), "{error}");
    assert!(!error.contains(KEY), "{error}");
}

#[tokio::test]
async fn plain_http_to_another_host_is_refused() {
    let error = record(
        &config(
            "http://example.com/v1",
            ResponseFormatCapability::JsonObject,
        ),
        "v1",
        &SecretToken::new(KEY),
    )
    .await
    .unwrap_err();
    assert!(error.contains("https"), "{error}");
}

/// 要求には料金がかかるので、書き先が既にあれば、提供元へ送る前に止まる。
#[test]
fn an_existing_version_stops_before_sending() {
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_pelway-dev-llm-transcript"))
        .args(["zai", "handmade", "mock-chat", "mock-embed"])
        .env("PELWAY_LLM_API_KEY", KEY)
        // 送ってしまっても外へ出ないように、閉じたポートへ向ける。
        .env("HTTPS_PROXY", "http://127.0.0.1:9")
        .output()
        .unwrap();
    let error = String::from_utf8(output.stderr).unwrap();
    assert!(!output.status.success());
    assert!(error.contains("既にあります"), "{error}");
}
