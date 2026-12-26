//! `mise run llm-record` の本体。人が自分のトークンで提供元へつなぎ、記録を 1 件作る。
//! 手順は `docs/testing/llm-transcripts.md`。

use std::process::ExitCode;

use pelway_dev_llm_transcript::{record_to, replay, transcripts_dir};
use pelway_llm::{FnoxEnvTokenSource, ProviderConfig, TokenSource};

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args).await {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("llm-record: {message}");
            ExitCode::FAILURE
        }
    }
}

async fn run(args: &[String]) -> Result<(), String> {
    let [provider, version, chat_model, embed_model] = args else {
        return Err(
            "使い方: llm-record <zai|openai> <版> <チャットのモデル> <埋め込みのモデル>".into(),
        );
    };
    let config = match provider.as_str() {
        "zai" => ProviderConfig::zai(chat_model, embed_model),
        "openai" => ProviderConfig::openai(chat_model, embed_model),
        _ => return Err("提供元は zai か openai".into()),
    };
    let key = FnoxEnvTokenSource::new()
        .token()
        .map_err(|e| e.to_string())?;
    let path = transcripts_dir()
        .join(provider)
        .join(format!("{version}.jsonl"));
    let (transcript, unhandled) = record_to(&path, &config, version, &key).await?;
    println!("記録しました: {}", path.display());
    if !unhandled.is_empty() {
        return Err(format!(
            "記録は残しましたが、ゲートウェイが応答を扱えませんでした: {unhandled:?}"
        ));
    }
    replay(&transcript)
        .await
        .map_err(|e| format!("記録は残しましたが、再生が食い違います: {e}"))
}
