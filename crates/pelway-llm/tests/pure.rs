//! `pelway-llm` の単体試験（外部との通信なし）。
//! 公開 API と純粋ロジック（設定・トークン・エラー分類・スキーマ検証）を確かめる。
//! rig-core を使った接続の結合試験は tests/gateway.rs（後続の差分）が担う。

use pelway_llm::config::{ProviderConfig, ResponseFormatCapability};
use pelway_llm::token::{FnoxEnvTokenSource, SecretToken, TokenSource};
use pelway_llm::{LlmError, SecretToken as ReexportedSecretToken};
use rig_core::error::{LinkError, ProviderError, ResponseFault};
use rig_core::{ProviderResponseError, http_client::StatusCode};

/// `config.rs` は demo-check external-refs の走査から外れているので、接続先が増えたことをここで見つける。
#[test]
fn config_declares_only_the_known_endpoints() {
    let urls: Vec<&str> = include_str!("../src/config.rs")
        .lines()
        .filter(|line| !line.trim_start().starts_with("//"))
        .flat_map(|line| line.split('"'))
        .filter(|text| text.contains("://"))
        .collect();
    assert_eq!(
        urls,
        [
            pelway_llm::config::ZAI_BASE_URL,
            pelway_llm::config::OPENAI_BASE_URL
        ]
    );
}

/// 提供元プリセット（Z.ai・OpenAI）は必須項目を満たし、モデル名は
/// 呼び出し側の設定で決める（例の設定は残さない。Issue #330）。
#[test]
fn provider_config_presets() {
    let zai = ProviderConfig::zai("glm-5.3-flash", "embedding-3");
    assert_eq!(zai.base_url, pelway_llm::config::ZAI_BASE_URL);
    assert_eq!(zai.response_format, ResponseFormatCapability::JsonObject);
    assert_eq!(zai.chat_model, "glm-5.3-flash");
    assert_eq!(zai.embed_model, "embedding-3");
    let openai = ProviderConfig::openai("gpt-6-luna", "text-embedding-3-small");
    assert_eq!(openai.base_url, pelway_llm::config::OPENAI_BASE_URL);
    assert_eq!(openai.response_format, ResponseFormatCapability::JsonSchema);
    // カスタム提供元も同じ形で受け取れる。
    let custom = ProviderConfig::new(
        "mock",
        "http://127.0.0.1:9/v1",
        "chat",
        "embed",
        ResponseFormatCapability::JsonSchema,
    );
    assert_eq!(custom.name, "mock");
}

/// トークンは Debug 出力に出ない。
#[test]
fn secret_token_never_appears_in_debug() {
    let secret = SecretToken::new("sk-secret-do-not-print-1234");
    let debug = format!("{secret:?}");
    assert!(debug.contains("redacted"), "{debug}");
    assert!(!debug.contains("sk-secret-do-not-print-1234"), "{debug}");
    // タプルや構造体に入れても同じ（Debug の伝播）。
    let wrapped = format!("{:?}", (1, secret.clone()));
    assert!(
        !wrapped.contains("sk-secret-do-not-print-1234"),
        "{wrapped}"
    );
    // 値そのものは expose で取り出せる。
    assert_eq!(secret.expose(), "sk-secret-do-not-print-1234");
    // 再エクスポートも同じ型。
    let _: ReexportedSecretToken = ReexportedSecretToken::new("x");
}

/// 子プロセスで動かす場面の名前を渡す環境変数。
const CHILD_CASE: &str = "PELWAY_TEST_FNOX_ENV_CASE";

/// このテストバイナリの `name` だけを、`PELWAY_LLM_API_KEY` を `token` にした子プロセスで動かす。
/// 環境変数の変更はプロセス全体に効き、並行するほかのスレッドの読み取りとぶつかるため、
/// このプロセスの環境は変えない。
fn run_in_child(name: &str, case: &str, token: Option<&str>) {
    let mut child = std::process::Command::new(std::env::current_exe().expect("exe"));
    child
        .args(["--exact", name, "--nocapture"])
        .env(CHILD_CASE, case)
        .env_remove("PELWAY_LLM_API_KEY");
    if let Some(token) = token {
        child.env("PELWAY_LLM_API_KEY", token);
    }
    let output = child.output().expect("子を起動できる");
    let stdout = String::from_utf8_lossy(&output.stdout);
    // 名前が合わず 1 件も動かなかったときも、子は成功で終わる。
    assert!(
        output.status.success() && stdout.contains("1 passed"),
        "{case}: {}\n{stdout}\n{}",
        output.status,
        String::from_utf8_lossy(&output.stderr)
    );
}

/// fnox の環境変数（PELWAY_LLM_API_KEY）からトークンを取る。
/// 未設定と設定済みの場面を、それぞれ子プロセスで確かめる。
#[test]
fn fnox_env_token_source_reads_pelway_llm_api_key() {
    let source = FnoxEnvTokenSource::new();
    assert_eq!(source.var, "PELWAY_LLM_API_KEY");
    match std::env::var(CHILD_CASE).as_deref() {
        // 未設定なら未送信として失敗する。
        Ok("unset") => assert!(matches!(source.token(), Err(LlmError::NotSent(_)))),
        Ok("set") => assert_eq!(source.token().unwrap().expose(), "env-token-value"),
        _ => {
            let name = "fnox_env_token_source_reads_pelway_llm_api_key";
            run_in_child(name, "unset", None);
            run_in_child(name, "set", Some("env-token-value"));
        }
    }
}

/// エラーの分類: 拒否（ProviderResponse）はステータスと本文を保つ。
#[test]
fn error_mapping_rejected_keeps_status_and_body() {
    let error = ProviderError::ProviderResponse(ProviderResponseError::new(
        StatusCode::TOO_MANY_REQUESTS,
        "rate limited",
    ));
    match LlmError::from(error) {
        LlmError::Rejected { status, body } => {
            assert_eq!(status, 429);
            assert_eq!(body, "rate limited");
        }
        other => panic!("Rejected になるべき: {other:?}"),
    }
}

/// エラーの分類: 応答の解釈失敗は「応答が不正」。
#[test]
fn error_mapping_invalid_for_parse_and_shape_failures() {
    let json_error: serde_json::Error = serde_json::from_str::<serde_json::Value>("{").unwrap_err();
    assert!(matches!(
        LlmError::from(ProviderError::Json(std::sync::Arc::new(json_error))),
        LlmError::Invalid(_)
    ));
    assert!(matches!(
        LlmError::from(ProviderError::Response(
            ResponseFault::Missing.error("missing usage")
        )),
        LlmError::Invalid(_)
    ));
    assert!(matches!(
        LlmError::from(ProviderError::Truncated),
        LlmError::Invalid(_)
    ));
}

/// エラーの分類: rig 0.48 で増えた期限切れ・応答サイズ超過・リンク失敗を4分類へ写す。
/// 送信後の失敗を除外できないものは結果不明、読み切れなかった応答は不正。
#[test]
fn error_mapping_new_rig_048_variants() {
    assert!(matches!(
        LlmError::from(ProviderError::TimedOut(std::time::Duration::from_millis(1))),
        LlmError::OutcomeUnknown(_)
    ));
    assert!(matches!(
        LlmError::from(ProviderError::TooLarge { limit: 64 * 1024 }),
        LlmError::Invalid(_)
    ));
    assert!(matches!(
        LlmError::from(ProviderError::Link(LinkError::unsupported("send"))),
        LlmError::OutcomeUnknown(_)
    ));
}

/// エラーの分類: 送る前の段階の失敗は「送っていない」。
#[test]
fn error_mapping_not_sent_for_pre_send_failures() {
    let url_error = "::::".parse::<url::Url>().unwrap_err();
    assert!(matches!(
        LlmError::from(ProviderError::Url(url_error)),
        LlmError::NotSent(_)
    ));
}

/// 接続先 URL のログ向けの伏せ（Issue #404）。userinfo は丸ごと、クエリの
/// `key` / `token` などの値は値だけ伏せ、どちらも無い URL はそのまま返る。
#[test]
fn redact_url_for_log_redacts_userinfo_and_secret_query_values() {
    // userinfo あり: user も password も出ず、伏せの `***@` だけが残る。
    let redacted = pelway_llm::config::redact_url_for_log("https://user:pass@example.com/v1");
    assert_eq!(redacted, "https://***@example.com/v1");
    // password だけの URL（`user:@` と同形）でも userinfo は残さない。
    let redacted = pelway_llm::config::redact_url_for_log("https://:pass@example.com/v1");
    assert_eq!(redacted, "https://***@example.com/v1");

    // クエリに key/token あり: 値は伏せ、キー名は残す。秘密でない値は残る。
    let redacted = pelway_llm::config::redact_url_for_log(
        "https://example.com/v1?key=abc&token=def&api_key=ghi&access_token=jkl&other=1",
    );
    assert_eq!(
        redacted,
        "https://example.com/v1?key=***&token=***&api_key=***&access_token=***&other=1"
    );
    assert!(!redacted.contains("abc"), "{redacted}");
    assert!(!redacted.contains("jkl"), "{redacted}");
    // キー名の正規化（大文字・`-`・キャメルケース）でも秘密キーと判定する。
    let redacted = pelway_llm::config::redact_url_for_log(
        "https://example.com/v1?Access-Token=t&client-secret=s&apiKey=k",
    );
    assert_eq!(
        redacted,
        "https://example.com/v1?Access-Token=***&client-secret=***&apiKey=***"
    );
    // 資格情報の名前（auth・credential。review round 2 の must-fix）も伏せる
    // （`authorization`・`credentials` などの表記ゆれも含む一致でカバー）。
    let redacted = pelway_llm::config::redact_url_for_log(
        "https://example.com/v1?auth=Bearer%20xyz&credential=abc&other=1",
    );
    assert_eq!(
        redacted,
        "https://example.com/v1?auth=***&credential=***&other=1"
    );
    let redacted = pelway_llm::config::redact_url_for_log(
        "https://example.com/v1?Authorization=Basic%20abc&client-credentials=cc",
    );
    assert_eq!(
        redacted,
        "https://example.com/v1?Authorization=***&client-credentials=***"
    );

    // どちらもなし: 既知の接続先はそのまま返る（不要な伏せをしない）。
    for url in [
        pelway_llm::config::ZAI_BASE_URL,
        pelway_llm::config::OPENAI_BASE_URL,
        "http://127.0.0.1:9/v1",
        "http://[::1]:9/v1",
    ] {
        assert_eq!(pelway_llm::config::redact_url_for_log(url), url);
    }

    // fragment は丸ごと落とす（`#access_token=...` など OAuth implicit flow の
    // 秘密の載せ場所。review round 1 の must-fix）。
    let redacted =
        pelway_llm::config::redact_url_for_log("https://example.com/v1#access_token=sk-xyz");
    assert_eq!(redacted, "https://example.com/v1");
    assert!(!redacted.contains("sk-xyz"), "{redacted}");
    // ユーザーが確認用に付けた無害な fragment も落とす（中身を見て判断しない）。
    assert_eq!(
        pelway_llm::config::redact_url_for_log("http://127.0.0.1:9/v1#section"),
        "http://127.0.0.1:9/v1"
    );

    // URL として解釈できないものは中身を出さない。
    assert_eq!(pelway_llm::config::redact_url_for_log("not a url"), "***");
}

/// スキーマ検証（部分実装）の確認。
#[test]
fn schema_validation_subset() {
    let schema = serde_json::json!({
        "type": "object",
        "properties": {"n": {"type": "integer"}, "tag": {"enum": ["a", "b"]}},
        "required": ["n"],
        "additionalProperties": false
    });
    assert!(
        pelway_llm::schema::validate(&serde_json::json!({"n": 3, "tag": "a"}), &schema).is_ok()
    );
    // JSON Schema では整数値の 5.0 も integer とみなす。
    assert!(pelway_llm::schema::validate(&serde_json::json!({"n": 5.0}), &schema).is_ok());
    assert!(pelway_llm::schema::validate(&serde_json::json!({"n": 1.5}), &schema).is_err());
    assert!(pelway_llm::schema::validate(&serde_json::json!({"tag": "a"}), &schema).is_err());
    assert!(pelway_llm::schema::validate(&serde_json::json!({"n": 1, "x": 2}), &schema).is_err());
    assert!(
        pelway_llm::schema::validate(&serde_json::json!({"n": 1, "tag": "c"}), &schema).is_err()
    );
    // 配列と複数 type。
    let array_schema = serde_json::json!({"type": "array", "items": {"type": "string"}});
    assert!(pelway_llm::schema::validate(&serde_json::json!(["a", "b"]), &array_schema).is_ok());
    assert!(pelway_llm::schema::validate(&serde_json::json!([1]), &array_schema).is_err());
}

/// 未対応の type 名はスキーマエラーになる（fail-closed）。
/// `type_matches` が未知の名前に常に一致すると、誤記を含むスキーマが
/// すべての値を通してしまう（PR #163 の must-fix）。
#[test]
fn schema_validation_rejects_unknown_type_names() {
    let typo = serde_json::json!({"type": "not-a-type", "properties": {}});
    assert!(pelway_llm::schema::validate(&serde_json::json!("x"), &typo).is_err());
    let partially_unknown = serde_json::json!({"type": ["string", "also-not-a-type"]});
    assert!(pelway_llm::schema::validate(&serde_json::json!("x"), &partially_unknown).is_err());
    // 入れ子のスキーマでも同じように拒否する。
    let nested = serde_json::json!({
        "type": "object",
        "properties": {"a": {"type": "unknown"}},
        "required": ["a"]
    });
    assert!(pelway_llm::schema::validate(&serde_json::json!({"a": true}), &nested).is_err());
}

/// `type` に来うる形をすべて挙げる。許されるのは「知っている型名の文字列」か
/// 「知っている型名だけの空でない配列」だけで、それ以外はすべてスキーマエラー
/// （PR #163 の must-fix: 不正な形で型の検証を黙って省かない）。
#[test]
fn schema_validation_rejects_malformed_type_shapes() {
    use pelway_llm::schema::validate;
    let value = serde_json::json!("x");
    // 正当な形: 知っている型名の文字列。
    assert!(validate(&value, &serde_json::json!({"type": "string"})).is_ok());
    // 正当な形: 知っている型名だけの空でない配列。
    assert!(validate(&value, &serde_json::json!({"type": ["string", "null"]})).is_ok());
    // type キーなし: 型の検証は行わない（正当）。
    assert!(validate(&value, &serde_json::json!({"enum": ["x", "y"]})).is_ok());

    let malformed = [
        // 空配列。
        serde_json::json!({"type": []}),
        // 文字列でない要素を含む配列。
        serde_json::json!({"type": ["string", 3]}),
        serde_json::json!({"type": [3]}),
        serde_json::json!({"type": [null]}),
        serde_json::json!({"type": [true]}),
        serde_json::json!({"type": [{"type": "string"}]}),
        // 数値・真偽値・null・オブジェクト。
        serde_json::json!({"type": 3}),
        serde_json::json!({"type": 1.5}),
        serde_json::json!({"type": true}),
        serde_json::json!({"type": null}),
        serde_json::json!({"type": {"object": "string"}}),
    ];
    for schema in &malformed {
        assert!(
            validate(&value, schema).is_err(),
            "不正な type の形が通りました: {schema}"
        );
    }
}
