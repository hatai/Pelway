//! 記録するコマンドの試験。提供元の代わりに、ループバックの偽サーバーへつなぐ。

use std::time::Duration;

use axum::body::Bytes;
use axum::http::{HeaderMap, StatusCode, Uri};
use pelway_dev_llm_transcript::{Scenario, Transcript, record, record_to, replay};
use pelway_llm::{ProviderConfig, ResponseFormatCapability, SecretToken};
use serde_json::{Value, json};

const KEY: &str = "local-test-token";

/// 鍵と入力を、応答のあちこちにそのまま返す提供元。`count` は、スキーマ付きの応答の値。
async fn upstream(status: StatusCode, count: &'static str) -> String {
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
                format!("```json\n{{\"summary\": \"canary の要約\", \"count\": {count}}}\n```")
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
    let base_url = upstream(StatusCode::OK, "2").await;
    for format in [
        ResponseFormatCapability::JsonObject,
        ResponseFormatCapability::JsonSchema,
    ] {
        let (transcript, unhandled) =
            record(&config(&base_url, format), "v1", &SecretToken::new(KEY))
                .await
                .unwrap();
        assert_eq!(unhandled, []);
        let text = transcript.to_jsonl();
        assert_eq!(text.lines().count(), 4, "{text}");
        for leak in [KEY, "canary", "1700000123", "0.25", "架空"] {
            assert!(!text.contains(leak), "{leak} が残っている: {text}");
        }
        replay(&Transcript::parse(&text).unwrap()).await.unwrap();
    }
}

/// 環境のプロキシ設定は起動時に決まるので、自分自身を子プロセスで動かす。
#[test]
fn a_loopback_provider_ignores_the_system_proxy() {
    let mut child = std::process::Command::new(std::env::current_exe().unwrap());
    child.args(["--exact", "recording_masks_key_and_text_then_replays"]);
    for name in ["HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"] {
        child.env(name, closing_server());
    }
    child.env_remove("NO_PROXY").env_remove("no_proxy");
    let output = child.output().unwrap();
    assert!(output.status.success(), "{output:?}");
    assert!(String::from_utf8_lossy(&output.stdout).contains("1 passed"));
}

/// 伏せると小数も 0.0 になり、再生は通る。元の応答で扱えなかったことを知らせる。
#[tokio::test]
async fn a_reply_the_gateway_refused_is_reported() {
    let base_url = upstream(StatusCode::OK, "2.5").await;
    let config = config(&base_url, ResponseFormatCapability::JsonObject);
    let (transcript, unhandled) = record(&config, "v1", &SecretToken::new(KEY)).await.unwrap();
    assert_eq!(unhandled, [Scenario::ChatSchema]);
    replay(&transcript).await.unwrap();
}

#[tokio::test]
async fn rejected_reply_is_not_recorded_and_leaves_no_server() {
    let base_url = upstream(StatusCode::UNAUTHORIZED, "2").await;
    let tasks = || {
        tokio::runtime::Handle::current()
            .metrics()
            .num_alive_tasks()
    };
    let before = tasks();
    let config = config(&base_url, ResponseFormatCapability::JsonObject);
    let error = record(&config, "v1", &SecretToken::new(KEY))
        .await
        .unwrap_err();
    assert!(error.contains("401"), "{error}");
    assert!(!error.contains(KEY), "{error}");
    // 鍵を持つ待ち受けのタスクが残らない。接続の後始末が終わるまで少し待つ。
    for _ in 0..100 {
        if tasks() == before {
            return;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    panic!("タスクが残っている: {before} → {}", tasks());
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

/// つながった相手をすぐ切るサーバー。プロキシに指定し、外へ出さずに通信を失敗させる。
fn closing_server() -> String {
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());
    std::thread::spawn(move || listener.incoming().for_each(drop));
    url
}

/// 要求には料金がかかるので、書き先が既にあれば、提供元へ送る前に止まる。
#[test]
fn an_existing_version_stops_before_sending() {
    let proxy = closing_server();
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_pelway-dev-llm-transcript"))
        .args(["zai", "handmade", "mock-chat", "mock-embed"])
        .env("PELWAY_LLM_API_KEY", KEY)
        .env("HTTPS_PROXY", &proxy)
        .env("https_proxy", &proxy)
        .env_remove("NO_PROXY")
        .env_remove("no_proxy")
        .output()
        .unwrap();
    assert!(!output.status.success());
    let error = String::from_utf8(output.stderr).unwrap();
    assert!(error.contains("を作れません"), "{error}");
}

/// `transcripts/` は並行して走る再生の試験が読むので、別の場所に書く。
#[tokio::test]
async fn only_a_successful_recording_leaves_a_file() {
    let path = std::path::Path::new(env!("CARGO_TARGET_TMPDIR"))
        .join(format!("llm-record-{}.jsonl", std::process::id()));
    for (status, left) in [(StatusCode::UNAUTHORIZED, false), (StatusCode::OK, true)] {
        let base_url = upstream(status, "2").await;
        let config = config(&base_url, ResponseFormatCapability::JsonObject);
        let result = record_to(&path, &config, "v1", &SecretToken::new(KEY)).await;
        assert_eq!(result.is_ok(), left);
        assert_eq!(path.exists(), left);
    }
    Transcript::parse(&std::fs::read_to_string(&path).unwrap()).unwrap();
    std::fs::remove_file(&path).unwrap();
}
