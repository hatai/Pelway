//! 再生の契約試験。ループバックの偽サーバーだけを使い、外部のネットワークに出ない。

use std::path::Path;

use pelway_dev_llm_transcript::{Transcript, replay, transcripts_dir};
use serde_json::json;

fn committed() -> Vec<(String, Transcript)> {
    let mut found = Vec::new();
    for provider in std::fs::read_dir(transcripts_dir()).unwrap() {
        for file in std::fs::read_dir(provider.unwrap().path()).unwrap() {
            let path = file.unwrap().path();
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

#[test]
fn check_rejects_an_unredacted_transcript() {
    let good = handmade("zai");
    assert!(Transcript::parse(&good.to_jsonl()).is_ok());

    let mut reply = good.clone();
    reply.exchanges[0].response["choices"][0]["message"]["content"] = json!("伏せ忘れの返事");
    let mut request = good.clone();
    request.exchanges[0].request["messages"][0]["content"] = json!("伏せ忘れの入力");
    let mut path = good.clone();
    path.exchanges[0].path = "/chat/completions?key=abc".to_owned();
    let mut model = good.clone();
    model.header.chat_model = "ft:base:会社名".to_owned();
    let mut version = good.clone();
    version.header.version = "../outside".to_owned();
    for bad in [reply, request, path, model, version] {
        assert!(Transcript::parse(&bad.to_jsonl()).is_err(), "{bad:?}");
    }
}

#[tokio::test]
async fn replay_fails_when_the_wire_shape_drifts() {
    let good = handmade("openai");
    replay(&good).await.unwrap();

    let mut renamed_reply = good.clone();
    let choices = renamed_reply.exchanges[0].response["choices"].take();
    renamed_reply.exchanges[0].response = json!({"outputs": choices});
    let mut no_usage = good.clone();
    no_usage.exchanges[0].response["usage"] = json!({"input_tokens": 11, "output_tokens": 7});
    let mut broken_schema = good.clone();
    broken_schema.exchanges[1].response["choices"][0]["message"]["content"] =
        json!(r#"{"summary":"<redacted>"}"#);
    let mut missing_vector = good.clone();
    missing_vector.exchanges[2].response["data"]
        .as_array_mut()
        .unwrap()
        .pop();
    let mut other_request = good.clone();
    other_request.exchanges[0].request["max_tokens"] = json!(0);
    let mut other_path = good.clone();
    other_path.exchanges[2].path = "/v2/embeddings".to_owned();
    let mut rejected = good.clone();
    rejected.exchanges[0].status = 429;
    let mut short = good.clone();
    short.exchanges.pop();
    for (name, bad) in [
        ("応答の項目名", renamed_reply),
        ("利用量の項目名", no_usage),
        ("スキーマ", broken_schema),
        ("ベクトルの数", missing_vector),
        ("要求の本文", other_request),
        ("要求のパス", other_path),
        ("拒否", rejected),
        ("往復の不足", short),
    ] {
        assert!(replay(&bad).await.is_err(), "{name} の食い違いを見逃した");
    }
}
