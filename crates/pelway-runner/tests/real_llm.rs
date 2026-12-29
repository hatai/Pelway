//! 実 LLM（GLM-5.3 Flash / 予備の提供元）への接続確認（#330）。手動実行専用。
//!
//! 実行手順（fnox でキーを注入。値はリポジトリ・CI に置かない）:
//! ```sh
//! mise exec -- fnox exec -- cargo nextest run -p pelway-runner --test real_llm --run-ignored only
//! ```
//! 台本モードになる設定（キーが無い、キーが使えない形、台本モードの指定）では、本物に問い合わせていない
//! 実行を合格と取り違えないように失敗する（台本モードの確認は `tests/runner.rs` のフェイクで
//! 済んでいる）。予備の GPT Luna の確認は
//! `PELWAY_LLM_PROVIDER=openai PELWAY_LLM_BASE_URL=... PELWAY_LLM_CHAT_MODEL=...`
//! を差し替えて同じコマンドを1回動かす（docs/dev-environment.md「デモの LLM 接続」）。
//!
//! キーを CI には置かない（実 LLM につなぐテストは ignored のため、CI は実 LLM に接続しない）。

use std::time::Duration;

use pelway_contract::store::PurposeId;
use pelway_llm::{ChatMessage, ChatRequest, LlmError};
use pelway_runner::demo::{DemoLlmConfig, MODE_ENV};

/// 本物の LLM につながる設定かを確かめる。台本モードになるなら理由と直し方を返す（キーの値は入れない）。
fn require_real_llm(
    config: &DemoLlmConfig,
    get: impl Fn(&str) -> Option<String>,
) -> Result<(), String> {
    let var = &config.api_key_env;
    let reason = if config.force_script {
        format!("{MODE_ENV} で台本モードが選ばれている（外して実行する）")
    } else {
        match get(var) {
            None => format!("キーの環境変数 {var} が無い"),
            Some(key) if config.build_gateway_with(|_| Some(key.clone())).is_script() => {
                format!("キーの環境変数 {var} の値が使えない形になっている")
            }
            Some(_) => return Ok(()),
        }
    };
    Err(format!(
        "本物の LLM に問い合わせていない: {reason}\n\
         キーの登録: fnox set PELWAY_LLM_API_KEY\n\
         再実行: mise exec -- fnox exec -- cargo nextest run -p pelway-runner --test real_llm --run-ignored only"
    ))
}

#[test]
fn unusable_key_or_script_mode_is_an_error() {
    let default_var = "PELWAY_LLM_API_KEY";
    let check = |vars: &[(&str, &str)]| {
        let get = |name: &str| {
            vars.iter()
                .find(|(key, _)| *key == name)
                .map(|(_, value)| (*value).to_owned())
        };
        let config = DemoLlmConfig::from_vars(get).expect("config");
        require_real_llm(&config, get)
    };
    let renamed = ("PELWAY_LLM_KEY_ENV", "OTHER_KEY");
    let usable = (default_var, "dummy-secret");
    let unusable = |key| (vec![(default_var, key)], default_var, "使えない形");
    let cases = [
        (vec![], default_var, "が無い"),
        unusable(""),
        unusable(" \t "),
        unusable("dummy-secret\u{7}"),
        unusable("dummy-secret-鍵"),
        // 差し替えた変数を見る。既定の変数にキーがあっても合格にしない。
        (vec![renamed, usable], "OTHER_KEY", "が無い"),
        (vec![(MODE_ENV, "script"), usable], MODE_ENV, "台本モード"),
    ];
    for (vars, name, reason) in cases {
        let message = check(&vars).expect_err(reason);
        for part in [
            name,
            reason,
            "fnox set PELWAY_LLM_API_KEY",
            "mise exec -- fnox exec -- cargo nextest run -p pelway-runner --test real_llm --run-ignored only",
        ] {
            assert!(message.contains(part), "{part} が無い: {message}");
        }
        assert!(!message.contains("dummy-secret"), "キーの値が出ている");
    }
    assert_eq!(check(&[usable]), Ok(()));
    assert_eq!(check(&[renamed, ("OTHER_KEY", "dummy-secret")]), Ok(()));
}

/// 失敗の種類だけを書く。[`LlmError`] の中身には応答の本文が入ることがあるので出さない。
fn failure_kind(error: &LlmError) -> String {
    match error {
        LlmError::NotSent(_) => "LLM に送れていない".to_owned(),
        LlmError::OutcomeUnknown(_) => "LLM に送ったが、結果が分からない".to_owned(),
        LlmError::Rejected { status, .. } => format!("LLM の提供元が拒否した（status {status}）"),
        LlmError::Invalid(_) => "LLM の応答が不正（解釈の失敗かスキーマ違反）".to_owned(),
    }
}

#[test]
fn failure_kind_hides_the_reply_body() {
    let body = || "応答の本文".to_owned();
    for (error, expected) in [
        (LlmError::NotSent(body()), "送れていない"),
        (LlmError::OutcomeUnknown(body()), "結果が分からない"),
        (
            LlmError::Rejected {
                status: 429,
                body: body(),
            },
            "status 429",
        ),
        (LlmError::Invalid(body()), "応答が不正"),
    ] {
        let message = failure_kind(&error);
        assert!(message.contains(expected), "{expected} が無い: {message}");
        assert!(!message.contains(&body()), "本文が出ている: {expected}");
    }
}

/// A/B 案の応答スキーマ（runner と同じ形）。
fn ab_schema() -> serde_json::Value {
    serde_json::json!({
        "type": "object",
        "required": ["option_a", "option_b"],
        "properties": {
            "option_a": {"type": "string"},
            "option_b": {"type": "string"}
        },
        "additionalProperties": false
    })
}

/// 実キーで A/B 案が生成され、スキーマの検証を通ること（受け入れ: 実 LLM で
/// 1回完走）。`--run-ignored only` で明示的に実行する。
#[test]
#[ignore = "実 LLM 接続の手動確認用。fnox でキーを注入して実行する"]
fn real_llm_generates_ab_proposals_passing_schema() {
    let config = DemoLlmConfig::from_env().expect("env config");
    if let Err(message) = require_real_llm(&config, |name| std::env::var(name).ok()) {
        panic!("{message}");
    }
    let gateway = config.build_gateway();
    let request = ChatRequest {
        messages: vec![
            ChatMessage::system(
                "あなたは社内の AI Bot「ハル」です。依頼に対して案を A/B の2つ作ってください。",
            ),
            ChatMessage::user("案件Bの納期が遅れそうです。対応案を出してください。"),
        ],
        schema: Some(ab_schema()),
    };
    let reply = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .expect("rt")
        .block_on(async move {
            tokio::time::timeout(Duration::from_secs(60), gateway.chat(request)).await
        })
        .expect("timeout")
        .unwrap_or_else(|error| panic!("{}", failure_kind(&error)));

    // 応答は A/B の形（非空白の option_a / option_b）を満たす。
    let value: serde_json::Value = serde_json::from_str(&reply.text).expect("JSON");
    for key in ["option_a", "option_b"] {
        let text = value[key].as_str().unwrap_or("");
        assert!(!text.trim().is_empty(), "{key} が空か、文字列でない");
    }
    // 応答の中身は出さない（本文をログに残さない決まり）。利用量だけ確認する。
    assert!(reply.usage.calls >= 1);
}

/// 設定の確認（実キー無しでも組み立てられる。既定は Z.ai + GLM-5.3 Flash + P06）。
#[test]
#[ignore = "手動確認用"]
fn real_llm_config_is_explicit() {
    let config = DemoLlmConfig::from_env().expect("env config");
    eprintln!(
        "{} chat_model={} timeout={:?} basis={}",
        config.endpoint_log_line(),
        config.provider.chat_model,
        config.timeout,
        config.llm_basis.as_str()
    );
    assert_eq!(config.llm_basis, PurposeId::P06);
}
