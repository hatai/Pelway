//! 再生の契約試験。ループバックの偽サーバーだけを使い、外部のネットワークに出ない。

use std::path::Path;

use pelway_dev_llm_transcript::{Transcript, replay, transcripts_dir};
use serde_json::{Value, json};

fn committed() -> Vec<(String, Transcript)> {
    let mut found = Vec::new();
    for provider in std::fs::read_dir(transcripts_dir()).unwrap() {
        for file in std::fs::read_dir(provider.unwrap().path()).unwrap() {
            let path = file.unwrap().path();
            // 記録の最中にだけある、書きかけのファイル。
            if path.extension().is_some_and(|e| e == "partial") {
                continue;
            }
            let text = std::fs::read_to_string(&path).unwrap();
            let transcript =
                Transcript::parse(&text).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
            assert_eq!(path, transcript.path(), "置き場所と 1 行目が食い違う");
            found.push((path.display().to_string(), transcript));
        }
    }
    found
}

fn handmade(provider: &str) -> Transcript {
    let path = Path::new(&transcripts_dir())
        .join(provider)
        .join("handmade.jsonl");
    Transcript::parse(&std::fs::read_to_string(path).unwrap()).unwrap()
}

#[tokio::test]
async fn every_committed_transcript_is_redacted_and_replays() {
    let transcripts = committed();
    assert!(!transcripts.is_empty());
    for (path, transcript) in transcripts {
        // 伏せ忘れは parse が拒否する（check_rejects_an_unredacted_transcript）。
        replay(&transcript)
            .await
            .unwrap_or_else(|e| panic!("{path}: {e}"));
    }
}

/// 環境のプロキシ設定は起動時に決まるので、自分自身を子プロセスで動かす。
#[test]
fn replay_ignores_the_system_proxy() {
    let mut child = std::process::Command::new(std::env::current_exe().unwrap());
    child.args([
        "--exact",
        "every_committed_transcript_is_redacted_and_replays",
    ]);
    for name in ["HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"] {
        child.env(name, "http://127.0.0.1:9");
    }
    child.env_remove("NO_PROXY").env_remove("no_proxy");
    let output = child.output().unwrap();
    assert!(output.status.success(), "{output:?}");
    assert!(String::from_utf8_lossy(&output.stdout).contains("1 passed"));
}

/// `line` 行目（0 は 1 行目の設定）の `pointer` の値を差し替えた記録。
fn edited(good: &Transcript, line: usize, pointer: &str, value: Value) -> Transcript {
    let mut bad = good.clone();
    let set = |mut json: Value| {
        *json.pointer_mut(pointer).expect(pointer) = value;
        json
    };
    match line {
        0 => bad.header = serde_json::from_value(set(json!(good.header))).unwrap(),
        _ => {
            let exchange = set(json!(good.exchanges[line - 1]));
            bad.exchanges[line - 1] = serde_json::from_value(exchange).unwrap();
        }
    }
    bad
}

#[test]
fn check_rejects_an_unredacted_transcript() {
    let good = handmade("zai");
    assert!(Transcript::parse(&good.to_jsonl()).is_ok());
    let choice = "/response/choices/0";
    for (line, pointer, value) in [
        (
            1,
            format!("{choice}/message/content"),
            json!("伏せ忘れの返事"),
        ),
        (
            1,
            "/request/messages/0/content".into(),
            json!("伏せ忘れの入力"),
        ),
        (
            1,
            "/response/usage".into(),
            json!({"prompt_tokens": 1, "seat": 42}),
        ),
        (1, format!("{choice}/finish_reason"), json!("tanaka")),
        (
            1,
            format!("{choice}/message"),
            json!({"annotations": [{"index": 4242}]}),
        ),
        (1, "/path".into(), json!("/chat/completions?key=abc")),
        (0, "/chat_model".into(), json!("ft:base:会社名")),
        (0, "/version".into(), json!("../outside")),
    ] {
        let bad = edited(&good, line, &pointer, value);
        assert!(Transcript::parse(&bad.to_jsonl()).is_err(), "{pointer}");
    }
}

#[tokio::test]
async fn replay_fails_when_the_wire_shape_drifts() {
    let good = handmade("openai");
    replay(&good).await.unwrap();
    let choices = &good.exchanges[0].response["choices"];
    for (line, pointer, value) in [
        (1, "/response", json!({"outputs": choices})),
        (
            1,
            "/response/usage",
            json!({"input_tokens": 11, "output_tokens": 7}),
        ),
        (
            2,
            "/response/choices/0/message/content",
            json!(r#"{"summary":"<redacted>"}"#),
        ),
        (
            3,
            "/response/data",
            json!([good.exchanges[2].response["data"][0]]),
        ),
        (1, "/request/messages", json!([])),
        (
            2,
            "/request/response_format/json_schema/schema/required",
            json!(["count", "count"]),
        ),
        (3, "/path", json!("/v2/embeddings")),
        (1, "/status", json!(429)),
    ] {
        let bad = edited(&good, line, pointer, value);
        assert!(
            replay(&bad).await.is_err(),
            "{pointer} の食い違いを見逃した"
        );
    }
    let mut short = good.clone();
    short.exchanges.pop();
    assert!(replay(&short).await.is_err(), "往復の不足を見逃した");
}
