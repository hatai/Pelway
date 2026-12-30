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

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use pelway_contract::decision::DecideRequest;
use pelway_contract::ids::{ChannelId, MemberId, OptionId, WorkspaceId};
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::member::MemberKind;
use pelway_contract::store::{
    DEMO_CHANNEL_ID, DEMO_HAL_MEMBER_ID, DEMO_WORKSPACE_ID, DataStore, NewMessage, PurposeId,
};
use pelway_contract::task::TaskState;
use pelway_llm::{ChatMessage, ChatReply, ChatRequest, EmbedReply, LlmError, LlmGateway, Usage};
use pelway_runner::demo::{DemoLlmConfig, MODE_ENV, ScriptGateway};
use pelway_runner::{
    DynChatGateway, Runner, RunnerConfig, RunnerTask, RunnerTaskId, SIMULATED_ACCOUNT,
};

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

fn now_ms() -> u64 {
    let ms = SystemTime::now().duration_since(UNIX_EPOCH).expect("clock");
    u64::try_from(ms.as_millis()).unwrap_or(u64::MAX)
}

/// タスクが `state` になるまで待つ。止まるか `limit` を過ぎたら理由を返す。
fn wait_task(
    runner: &Runner,
    id: &RunnerTaskId,
    state: TaskState,
    limit: Duration,
) -> Result<RunnerTask, String> {
    let deadline = Instant::now() + limit;
    loop {
        let task = runner.task(id).ok_or("タスクが無い")?;
        if task.state == state {
            return Ok(task);
        }
        if task.state == TaskState::Stopped || Instant::now() > deadline {
            let (now, reason) = (task.state, task.stop_reason);
            return Err(format!("{state:?} にならない: {now:?} {reason:?}"));
        }
        std::thread::sleep(Duration::from_millis(5));
    }
}

/// デモと同じ runner で、依頼 → 案 → 決定 → メール下書きまで進める。途中で台本へ落ちたか、
/// 下書きが LLM のものでなければ理由を返す。理由に応答の本文は入れない。
fn draft_through_runner(
    gateway: Arc<dyn DynChatGateway>,
    llm_basis: PurposeId,
    llm_timeout: Duration,
) -> Result<(), String> {
    let (workspace, channel) = (
        WorkspaceId::from(DEMO_WORKSPACE_ID),
        ChannelId::from(DEMO_CHANNEL_ID),
    );
    let decider = MemberId::from("m-yamamoto");
    let store = Arc::new(Mutex::new(DataStore::new_demo_seeded_with_basis(
        now_ms(),
        llm_basis,
    )));
    let ledger = Arc::new(Mutex::new(ApprovalLedger::new()));
    let config = RunnerConfig {
        bot_member_id: MemberId::from(DEMO_HAL_MEMBER_ID),
        decider: decider.clone(),
        llm_basis,
        llm_timeout,
        account: SIMULATED_ACCOUNT.to_owned(),
        draft_recipient: None,
    };
    let runner = Runner::new(config, Arc::clone(&store), Arc::clone(&ledger), gateway);
    // 1 段で LLM を 2 回まで呼ぶ（形を満たさない応答は 1 回だけ再試行する）。
    let limit = llm_timeout * 2 + Duration::from_secs(5);
    // 台本へ落ちた進捗行。投稿してよい理由だけが入っている。
    let fallback = || {
        let store = store.lock().expect("store");
        let posts = store.channel_messages(&channel);
        posts
            .into_iter()
            .map(|m| m.body.clone())
            .find(|body| body.starts_with("LLM から応答を得られなかったため"))
    };

    let message = store
        .lock()
        .expect("store")
        .post_message(
            NewMessage {
                workspace_id: workspace.clone(),
                channel_id: channel.clone(),
                author_id: MemberId::from("m-tanaka"),
                member_kind: MemberKind::Human,
                purpose_id: PurposeId::P01,
                body: "@ハル 案件Bの納期が遅れそうです。B社に相談する案を2つ作ってください。"
                    .to_owned(),
                thread_root: None,
                client_msg_id: None,
                attachments: vec![],
            },
            now_ms(),
        )
        .expect("post");
    let task_id = runner.on_message_posted(&message).ok_or("依頼を受けない")?;
    wait_task(&runner, &task_id, TaskState::AwaitingDecision, limit)?;
    if let Some(line) = fallback() {
        return Err(format!("案の段で台本へ落ちた: {line}"));
    }

    let outcome = {
        let mut ledger = ledger.lock().expect("ledger");
        let items = ledger.pending_decisions(&workspace, &decider, now_ms());
        let item = items.first().ok_or("判断待ちが無い")?;
        let request = DecideRequest {
            decision_id: item.decision_id.clone(),
            version: item.version,
            option_id: OptionId::from("a"),
        };
        ledger.decide(request, &decider, now_ms()).expect("decide")
    };
    runner.on_decision_made(&message.message_id, &outcome);
    let task = wait_task(&runner, &task_id, TaskState::AwaitingSendApproval, limit)?;
    if let Some(line) = fallback() {
        return Err(format!("下書きの段で台本へ落ちた: {line}"));
    }
    // 宛先・件名・本文が空でないことは、runner が下書きを受け取るときに確かめている。
    match task.draft {
        Some(draft) if !draft.template => Ok(()),
        Some(_) => Err("下書きが定型の文面になっている".to_owned()),
        None => Err("下書きが無い".to_owned()),
    }
}

/// 案には正しい応答を、下書きには `draft` を返すフェイク。
struct FakeDraft {
    draft: Result<&'static str, LlmError>,
}

impl LlmGateway for FakeDraft {
    async fn chat(&self, req: ChatRequest) -> Result<ChatReply, LlmError> {
        let text = if req.schema == Some(ab_schema()) {
            r#"{"option_a": "canary-案A", "option_b": "canary-案B"}"#
        } else {
            self.draft.clone()?
        };
        Ok(ChatReply {
            text: text.to_owned(),
            usage: Usage::default(),
        })
    }

    async fn embed(&self, _texts: Vec<String>) -> Result<EmbedReply, LlmError> {
        Err(LlmError::NotSent("使わない".to_owned()))
    }
}

/// 手動の確認が、LLM の下書きだけを合格にすることをフェイクで確かめる（CI で動く）。
#[test]
fn draft_check_passes_only_for_an_llm_draft() {
    let check = |gateway: Arc<dyn DynChatGateway>| {
        draft_through_runner(gateway, PurposeId::P06, Duration::from_secs(5))
    };
    let fake = |draft| check(Arc::new(FakeDraft { draft }));
    let good = r#"{"to": "B社", "subject": "納期", "body": "canary-本文"}"#;
    assert_eq!(fake(Ok(good)), Ok(()));

    let rejected = LlmError::Rejected {
        status: 429,
        body: "canary-提供元の本文".to_owned(),
    };
    for (result, expected) in [
        (
            fake(Ok(
                r#"{"to": "B社", "subject": "canary-件名", "body": " "}"#,
            )),
            "下書きの段",
        ),
        (fake(Ok("canary-JSON ではない")), "下書きの段"),
        (fake(Err(rejected)), "status 429"),
        (check(Arc::new(ScriptGateway)), "定型の文面"),
    ] {
        let message = result.expect_err(expected);
        assert!(message.contains(expected), "{expected} が無い: {message}");
        assert!(!message.contains("canary"), "本文が出ている: {expected}");
    }
}

/// 本物の LLM で、決定の後のメール下書きがデモと同じ経路でできること（#1180）。
/// 確かめるのは形だけで、文面のよしあしは見ない。
#[test]
#[ignore = "実 LLM 接続の手動確認用。fnox でキーを注入して実行する"]
fn real_llm_generates_mail_draft_after_decision() {
    let mut config = DemoLlmConfig::from_env().expect("env config");
    if let Err(message) = require_real_llm(&config, |name| std::env::var(name).ok()) {
        panic!("{message}");
    }
    // 既定の待ち時間では、下書きが間に合わないことがある。
    config.timeout = config.timeout.max(Duration::from_secs(60));
    eprintln!("chat_model={}", config.provider.chat_model);
    if let Err(message) =
        draft_through_runner(config.build_gateway(), config.llm_basis, config.timeout)
    {
        panic!("{message}");
    }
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
