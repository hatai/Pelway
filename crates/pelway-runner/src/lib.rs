//! runner-lite（#329）。サーバー内プロセスの進行管理として、
//! 「ハルへのメンション → タスク化 → 進捗投稿 → LLM で A/B 案 → 判断待ち」
//! 「決定 → LLM でメール下書き → 送信承認待ち」をメモリ上で回す。
//! LLM は [`LlmGateway`] trait 越しに差し替えられる（テストはフェイク。
//! 実提供元への接続と台本モードは [`demo`] モジュール。Issue #330）。
//!
//! 固定段階: メンション → タスク登録（Working）と「受付」の進捗 1 行 →
//! LLM 利用の根拠の検査（設定で受けた目的 ID。無ければ LLM を呼ばず停止投稿）
//! → LLM 呼び出し → 成功は A/B 案の投稿と判断待ち（#328）で AwaitingDecision。
//! 検証に失敗した応答は1回だけ再試行し、それでもだめなら台本の応答で進める
//! （フォールバック。タイムアウト・提供元の拒否など他の失敗も同様に台本へ落ちる。
//! 「台本の応答で進めます」の進捗行を出す）。決定の確定後は、決定された案を
//! 入力に LLM でメール下書きのデータ（宛先・件名・本文）を作り、宛先と中身を
//! 固定した承認カードを台帳に作って AwaitingSendApproval へ進める（#332）。
//! 以後の改訂・承認・疑似送信は台帳のカードが持ち、タスクの状態は動かさない。
//! LLM 呼び出しの間はどのロックも持たない。

pub mod demo;

use std::collections::HashMap;
use std::future::Future;
use std::pin::Pin;
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use pelway_contract::approval::Decider;
use pelway_contract::decision::{CreateDecisionRequest, DecisionOption, DecisionOutcome};
use pelway_contract::ids::{
    CardId, ChannelId, DecisionId, MemberId, MessageId, OptionId, WorkspaceId,
};
use pelway_contract::ledger::{ApprovalLedger, NewCard};
use pelway_contract::member::MemberKind;
use pelway_contract::reply_guard_pipeline::REPLY_GUARD_AI_REJECTION;
use pelway_contract::server_status::LlmMode;
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::store::{DataStore, NewMessage, PurposeId, StoreError, StoredMessage};
use pelway_contract::task::{ActionKind, TaskState};
use pelway_llm::{ChatMessage, ChatReply, ChatRequest, LlmError, LlmGateway, Usage};
use serde_json::Value;

/// 台本の A/B 案（合成）。LLM が失敗したときのフォールバックと台本モードの両方で使う
/// （フォールバックでは「台本の応答で進めます」の進捗行とともに投稿する）。
pub(crate) const SCRIPT_AB: &str =
    r#"{"option_a": "納期を2週間延ばす案", "option_b": "範囲を絞って納期を守る案"}"#;
/// 「受付」の進捗 1 行（固定段階）。
const STAGE_ACCEPTED: &str = "依頼を受け付けました。A/B 案を作成しています。";
/// 「下書き生成中」の進捗 1 行（固定段階。決定の確定後）。
const STAGE_DRAFTING: &str = "決定を受け付けました。メール下書きを作成しています。";
/// A/B 案の投稿の先頭行。
const PROPOSALS_LEAD: &str = "案を作成しました。どちらにするか判断をお願いします。";
/// メール下書きの投稿の先頭行。
const DRAFT_LEAD: &str = "メール下書きを作成しました。送信してよいか確認をお願いします。";
/// 定型の下書き（[`MailDraft::template`]）の投稿に付ける印の行。
pub const TEMPLATE_MARK: &str = "【定型】この下書きは AI 生成ではなく、定型の文面です。";
/// 疑似送信のときに、承認カードに固定する送信元（合成）。
pub const SIMULATED_ACCOUNT: &str = "acct-demo-mail";
/// 外部へ投稿してよい「応答を解釈できない」理由（内部の文字列は含めない）。
const REASON_INVALID: &str = "LLM の応答を解釈できません";
/// LLM 呼び出しが panic・キャンセルで中断したときの固定の理由（内部の値は出さない）。
const REASON_ABORTED: &str = "LLM の呼び出しが中断しました";

/// 根拠が確認できないときの停止理由（目的 ID は設定で受ける）。
fn stop_no_basis(basis: PurposeId) -> String {
    format!("LLM を呼ぶ根拠（{}）が確認できません", basis.as_str())
}

/// 台本へ落ちるときの進捗行（理由は投稿してよい形のものだけ）。
fn fallback_line(reason: &str) -> String {
    format!("LLM から応答を得られなかったため、台本の応答で進めます。（{reason}）")
}

/// runner が LLM を呼ぶ口。`LlmGateway` は `dyn` にできないため `chat` を箱に入れる（実装には自動適用）。
/// 台本の gateway は `LlmGateway` を実装せず、この trait を直接実装して [`Self::is_script`] を真にする。
pub trait DynChatGateway: Send + Sync {
    fn chat<'a>(
        &'a self,
        req: ChatRequest,
    ) -> Pin<Box<dyn Future<Output = Result<ChatReply, LlmError>> + Send + 'a>>;
    /// LLM を呼ばず、固定の応答を返す台本か。真なら下書きに定型の印が付く。
    fn is_script(&self) -> bool {
        false
    }
}

impl<T: LlmGateway> DynChatGateway for T {
    fn chat<'a>(
        &'a self,
        req: ChatRequest,
    ) -> Pin<Box<dyn Future<Output = Result<ChatReply, LlmError>> + Send + 'a>> {
        Box::pin(LlmGateway::chat(self, req))
    }
}

/// runner の設定。メンションを受ける AI Bot と、判断待ちの決定者を固定する。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RunnerConfig {
    /// メンションを受けてタスクを起こす AI Bot の member ID（デモ seed では `m-hal`）。
    pub bot_member_id: MemberId,
    /// 判断待ちの決定者。
    pub decider: MemberId,
    /// LLM を呼ぶ根拠の目的 ID（#330。コードやゲートに固定せず設定で受ける。
    /// デモの既定は P06。BYOK のため。hatai 決定 2026-11-16）。
    pub llm_basis: PurposeId,
    /// LLM の1呼び出しのタイムアウト（これを越えたら失敗として台本へ落ちる。
    /// 実提供元の HTTP タイムアウトとは別に runner 側でも区切る）。
    pub llm_timeout: Duration,
    /// 承認カードに固定する送信元。本物の送信が有効なら、サーバーの送信元と同じ値に
    /// する（違うカードは、承認しても送られない）。
    pub account: String,
    /// 下書きの宛先。あれば、台本や LLM が作った宛先の代わりに使う（#1730）。
    /// LLM への要求には入れない。
    pub draft_recipient: Option<String>,
}

/// runner が採番するタスク ID。サーバー付けで連番。
#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct RunnerTaskId(pub String);

/// runner が管理するタスク 1 件（メモリ上。永続化しない）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RunnerTask {
    pub task_id: RunnerTaskId,
    pub workspace_id: WorkspaceId,
    pub channel_id: ChannelId,
    /// 依頼メンションのメッセージ（判断待ちの `request_message_id` に写す）。
    pub request_message_id: MessageId,
    /// メンションを書いた人。
    pub requester: MemberId,
    /// 依頼本文（LLM への要求・判断待ちの論点に使う）。
    pub request_body: String,
    /// 状態。runner が触るのは Working → AwaitingDecision →
    /// Working（下書き生成）→ AwaitingSendApproval まで（失敗で Stopped。
    /// 台本フォールバックは Stopped を経由しない）。
    pub state: TaskState,
    /// Stopped のときの理由（停止メッセージに出したものと同じ）。
    pub stop_reason: Option<String>,
    /// runner が作った判断待ちの ID（作る前は `None`）。決定の確定通知は
    /// この ID と一致するときだけ受ける（同じ依頼メッセージを指す別の判断待ちの
    /// 確定ではタスクを進めない）。
    pub decision_id: Option<DecisionId>,
    /// 決定後に生成したメール下書きのデータ（#330）。生成前は `None`。カードを
    /// 直しても変わらない（直した後の本文は台帳のカードにある）。
    pub draft: Option<MailDraft>,
    /// 下書きから作った承認カード（#332）。作る前は `None`。
    pub card_id: Option<CardId>,
}

/// 決定後に生成するメール下書きのデータ（合成）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MailDraft {
    /// 宛先。台本では表示名、LLM では応答のまま。[`RunnerConfig::draft_recipient`] が
    /// あればその値。
    pub to: String,
    /// 件名。
    pub subject: String,
    /// 本文。
    pub body: String,
    /// AI 生成ではない定型の下書きか（LLM の応答が使えず台本に落ちたとき）。
    pub template: bool,
}

impl MailDraft {
    /// 承認カードに固定する操作の中身。
    fn payload(&self, account: &str) -> ActionPayload {
        ActionPayload {
            action_kind: ActionKind::CustomerSend,
            recipient: self.to.clone(),
            body: self.body.clone(),
            attachments: Vec::new(),
            account: account.to_owned(),
            scope: Vec::new(),
            reference_version: None,
            integration_version: None,
            subject: Some(self.subject.clone()),
        }
    }
}

/// runner の操作の失敗。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RunnerError {
    /// 指定したタスクが無い。
    TaskNotFound,
    /// タスクは停止状態ではない（フォールバックの差し替えは Stopped のタスクだけ）。
    TaskNotStopped,
    /// フォールバック応答を A/B の形に解釈できない、または判断待ちの作成が拒否された。
    InvalidReply(String),
}

/// タスクの帳簿（メモリ上のみ。`by_request` は依頼メッセージの再配達で二重起票しない索引）。
struct TaskBook {
    next: u64,
    tasks: HashMap<RunnerTaskId, RunnerTask>,
    by_request: HashMap<MessageId, RunnerTaskId>,
}

impl TaskBook {
    /// 依頼メッセージからタスクを採番して登録する。
    fn register(&mut self, message: &StoredMessage) -> RunnerTask {
        self.next += 1;
        let task = RunnerTask {
            task_id: RunnerTaskId(format!("task-{:08}", self.next)),
            workspace_id: message.workspace_id.clone(),
            channel_id: message.channel_id.clone(),
            request_message_id: message.message_id.clone(),
            requester: message.author_id.clone(),
            request_body: message.body.clone(),
            state: TaskState::Working,
            stop_reason: None,
            decision_id: None,
            draft: None,
            card_id: None,
        };
        self.by_request
            .insert(task.request_message_id.clone(), task.task_id.clone());
        self.tasks.insert(task.task_id.clone(), task.clone());
        task
    }
}

/// サーバー内プロセスの runner-lite。タスクごとにスレッドを立てて LLM を呼ぶ。
#[derive(Clone)]
pub struct Runner {
    inner: Arc<RunnerInner>,
}

struct RunnerInner {
    config: RunnerConfig,
    store: Arc<Mutex<DataStore>>,
    ledger: Arc<Mutex<ApprovalLedger>>,
    gateway: Arc<dyn DynChatGateway>,
    book: Mutex<TaskBook>,
}

impl Runner {
    /// runner を作る。`gateway` は trait 越しの差し替え（テストはフェイク。
    /// `LlmGateway` の実装ならそのまま渡せる）。
    #[must_use]
    pub fn new(
        config: RunnerConfig,
        store: Arc<Mutex<DataStore>>,
        ledger: Arc<Mutex<ApprovalLedger>>,
        gateway: Arc<dyn DynChatGateway>,
    ) -> Self {
        Self {
            inner: Arc::new(RunnerInner {
                config,
                store,
                ledger,
                gateway,
                book: Mutex::new(TaskBook {
                    next: 0,
                    tasks: HashMap::new(),
                    by_request: HashMap::new(),
                }),
            }),
        }
    }

    /// 投稿されたメッセージを runner に渡すフック。bot へのメンションならタスクを
    /// 起こして ID を返す（bot 自身の投稿・メンション無しでは起こさず、再配達では
    /// 処理済みの ID を返す）。設定の根拠が確認できるときだけスレッドで LLM を呼ぶ。
    #[must_use]
    pub fn on_message_posted(&self, message: &StoredMessage) -> Option<RunnerTaskId> {
        // bot 自身の投稿は起動しない（runner の投稿で再発火しない）。
        if message.member_kind == MemberKind::Bot
            || message.author_id == self.inner.config.bot_member_id
        {
            return None;
        }
        // bot へのメンションか（保存部のロックは読み取りだけの短い区間）。
        let mentioned = self
            .inner
            .store
            .lock()
            .ok()
            .map(|store| {
                store.mentioned_members(&message.workspace_id, &message.channel_id, &message.body)
            })
            .unwrap_or_default();
        if !mentioned.contains(&self.inner.config.bot_member_id) {
            return None;
        }
        // タスク登録（再配達は既存の ID を返す）。
        let task = {
            let mut book = self.inner.book.lock().ok()?;
            if let Some(id) = book.by_request.get(&message.message_id) {
                return Some(id.clone());
            }
            book.register(message)
        };
        // 設定の根拠の検査（ロックは読み取りだけの短い区間）。確認できなければ
        // LLM を呼ばずに止まる。ロックが取れないときも確認できなかったとする。
        let basis = self.inner.config.llm_basis;
        let has_basis = self
            .inner
            .store
            .lock()
            .map(|store| store.is_purpose_enabled(&message.workspace_id, basis, now_ms()))
            .unwrap_or(false);
        if !has_basis {
            self.stop(&task, &stop_no_basis(basis));
            return Some(task.task_id);
        }
        // 「受付」の進捗 1 行を出してから、LLM 呼び出し用のスレッドを立てる。
        let _ = self.post_stage(&task, STAGE_ACCEPTED);
        let runner = self.clone();
        let task_id = task.task_id.clone();
        std::thread::spawn(move || runner.run_task(task));
        Some(task_id)
    }

    /// AI Bot の応答の出どころ（画面の「台本モード」の印に使う）。
    #[must_use]
    pub fn llm_mode(&self) -> LlmMode {
        if self.inner.gateway.is_script() {
            LlmMode::Script
        } else {
            LlmMode::Live
        }
    }

    /// この runner が動かす AI Bot。
    #[must_use]
    pub fn bot_member_id(&self) -> &MemberId {
        &self.inner.config.bot_member_id
    }

    /// チャンネルで案か下書きを作っているタスクの数（#1747）。帳簿を読めなければ `None`。
    #[must_use]
    pub fn working_count(&self, channel_id: &ChannelId) -> Option<usize> {
        let book = self.inner.book.lock().ok()?;
        let working = book
            .tasks
            .values()
            .filter(|t| &t.channel_id == channel_id && t.state == TaskState::Working);
        Some(working.count())
    }

    /// タスク 1 件を読む。
    #[must_use]
    pub fn task(&self, task_id: &RunnerTaskId) -> Option<RunnerTask> {
        self.inner
            .book
            .lock()
            .ok()
            .and_then(|book| book.tasks.get(task_id).cloned())
    }

    /// 停止中のタスクにフォールバック応答を差し替える（#329）。LLM の応答と
    /// 同じ A/B 形式を取り、案の投稿と判断待ちの作成まで進み AwaitingDecision になる。
    ///
    /// # Errors
    /// タスクが無い・Stopped でない・応答が A/B の形でないとき。
    pub fn provide_fallback(
        &self,
        task_id: &RunnerTaskId,
        reply: ChatReply,
    ) -> Result<(), RunnerError> {
        let Some(task) = self.task(task_id) else {
            return Err(RunnerError::TaskNotFound);
        };
        if task.state != TaskState::Stopped {
            return Err(RunnerError::TaskNotStopped);
        }
        self.complete(&task, reply)
            .map_err(RunnerError::InvalidReply)
    }

    /// 決定が確定したときに HTTP 層から呼ばれるフック（#330）。依頼メッセージに
    /// 対応するタスクが判断待ちで、確定したのがそのタスク用に runner が作った
    /// 判断待ち（`outcome.decision_id` が一致）なら、決定された案を入力に LLM で
    /// メール下書きを作るスレッドを立てる（判断待ちでない・対応するタスクが無い・
    /// 別の判断待ちの確定の呼び出しは何もしない。冪等リプレイ・二重通知では走らない）。
    pub fn on_decision_made(&self, request_message_id: &MessageId, outcome: &DecisionOutcome) {
        let task = self.inner.book.lock().ok().and_then(|book| {
            book.by_request
                .get(request_message_id)
                .and_then(|id| book.tasks.get(id).cloned())
        });
        let Some(task) = task else { return };
        if task.decision_id.as_ref() != Some(&outcome.decision_id) {
            return;
        }
        // 判断待ち → 下書き生成中（Working）の遷移をアトミックに確かめる。
        if !self.transition(
            &task.task_id,
            TaskState::AwaitingDecision,
            TaskState::Working,
        ) {
            return;
        }
        let _ = self.post_stage(&task, STAGE_DRAFTING);
        let runner = self.clone();
        let chosen = outcome.selected.body.clone();
        std::thread::spawn(move || runner.run_draft(task, chosen));
    }

    /// タスク用スレッド: LLM を呼び、成功は案の投稿＋判断待ち、失敗は台本の
    /// 応答で案の投稿＋判断待ちへ（フォールバック。Stopped を経由しない）。
    /// 呼び出しの間はどのロックも持たない。
    fn run_task(&self, task: RunnerTask) {
        let request = ab_request(&task.request_body);
        match self.call_chat(&request, |r| parse_ab(&r.text).is_ok()) {
            Ok(reply) => {
                if let Err(reason) = self.complete(&task, reply) {
                    self.stop(&task, &reason);
                }
            }
            Err(reason) => {
                let _ = self.post_stage(&task, &fallback_line(&reason));
                if let Err(reason) = self.complete(&task, script_reply(SCRIPT_AB)) {
                    self.stop(&task, &reason);
                }
            }
        }
    }

    /// 下書き生成用スレッド: 決定された案を入力にメール下書きのデータを作り、
    /// 投稿して AwaitingSendApproval へ。失敗は台本の下書きで進める。
    fn run_draft(&self, task: RunnerTask, chosen_body: String) {
        let request = draft_request(&task.request_body, &chosen_body);
        let reply = self.call_chat(&request, |r| parse_draft(&r.text).is_ok());
        let Ok(reply) = reply.inspect_err(|reason| {
            let _ = self.post_stage(&task, &fallback_line(reason));
        }) else {
            // 決定された案を差し込んだ台本の下書きへ落ちる。
            self.complete_draft(&task, script_draft(&chosen_body));
            return;
        };
        match parse_draft(&reply.text) {
            Ok(mut draft) => {
                // 台本モードの下書きは AI 生成ではない（印は応答ではなく gateway で決める）。
                draft.template = self.inner.gateway.is_script();
                self.complete_draft(&task, draft);
            }
            Err(reason) => self.stop(&task, &reason),
        }
    }

    /// 下書きから承認カードを作り、投稿して AwaitingSendApproval へ進める。
    /// カードを作れなければ止まる。カードを作れたあとの投稿の失敗は無視する（カードが承認の正本）。
    fn complete_draft(&self, task: &RunnerTask, mut draft: MailDraft) {
        if let Some(to) = &self.inner.config.draft_recipient {
            draft.to.clone_from(to);
        }
        let body = format!(
            "{DRAFT_LEAD}{}\n\n宛先: {}\n件名: {}\n\n{}",
            if draft.template {
                format!("\n{TEMPLATE_MARK}")
            } else {
                String::new()
            },
            draft.to,
            draft.subject,
            draft.body
        );
        // 承認カードも人へ出る生成物なので、台帳へ書く前に出口検査を通す。
        if let Err(reason) = self.check_stage(task, &body) {
            return self.stop(task, &reason);
        }
        let card_id = match self.create_card(task, &draft) {
            Ok(card_id) => card_id,
            Err(reason) => return self.stop(task, &reason),
        };
        self.set_draft(&task.task_id, draft.clone(), card_id);
        let _ = self.post_stage(task, &body);
        self.set_state(&task.task_id, TaskState::AwaitingSendApproval, None);
    }

    /// 下書きの承認カードを台帳に作る（#332）。承認者は判断待ちの決定者と同じ人。
    /// カードの ID は依頼メッセージの ID から決まるので、1 つの依頼に 2 枚はできない。
    /// タスクの番号は再起動で最初に戻り、保存済みのカードと重なるので使わない（#1481）。
    fn create_card(&self, task: &RunnerTask, draft: &MailDraft) -> Result<CardId, String> {
        let card_id = CardId(format!("card-{}", task.request_message_id.as_str()));
        let mut ledger = self
            .inner
            .ledger
            .lock()
            .map_err(|_| "台帳のロックに失敗しました".to_owned())?;
        ledger
            .create_card(NewCard {
                workspace_id: task.workspace_id.clone(),
                channel_id: task.channel_id.clone(),
                card_id: card_id.clone(),
                payload: draft.payload(&self.inner.config.account),
                requester: task.requester.clone(),
                decider: Decider::Member(self.inner.config.decider.clone()),
                deadline: None,
            })
            .map_err(|_| "承認カードを作れませんでした".to_owned())?;
        if let Some(decision_id) = &task.decision_id {
            ledger.link_decision(card_id.clone(), decision_id.clone());
        }
        Ok(card_id)
    }

    /// LLM を1回呼ぶ。検証に失敗した応答（提供元の検証失敗 [`LlmError::Invalid`]
    /// または `is_valid` を満たさない応答）は1回だけ再試行する。タイムアウト・
    /// その他の失敗は再試行せず、投稿してよい形の理由で `Err` を返す。
    /// ランタイムはタスクごとに1つ作り、再試行でも使い回す。
    fn call_chat(
        &self,
        request: &ChatRequest,
        is_valid: impl Fn(&ChatReply) -> bool,
    ) -> Result<ChatReply, String> {
        let Ok(rt) = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        else {
            return Err("ランタイムを立てられません".to_owned());
        };
        let mut retried = false;
        let result = loop {
            match self.block_on_chat(&rt, request.clone()) {
                CallOutcome::Reply(reply) => {
                    if is_valid(&reply) {
                        break Ok(reply);
                    }
                    if retried {
                        break Err(REASON_INVALID.to_owned());
                    }
                    retried = true;
                }
                CallOutcome::Err(err) => {
                    if matches!(err, LlmError::Invalid(_)) && !retried {
                        retried = true;
                        continue;
                    }
                    break Err(llm_reason(&err));
                }
                CallOutcome::Timeout => {
                    break Err("LLM が時間内に応答しませんでした".to_owned());
                }
                CallOutcome::Aborted(reason) => break Err(reason),
            }
        };
        // タイムアウトで残った spawn 中の呼び出しを待たずに畳む（drop だと
        // reqwest の名前解決など spawn_blocking の終了を無期限に待つ）。
        rt.shutdown_background();
        result
    }

    /// `LlmGateway::chat` が返す Future を `rt` 上で動かす。呼び出しは別タスクに
    /// 入れて `JoinError` として拾う（gateway の Future が panic しても
    /// `block_on` を巻き戻ってタスクスレッドを終わらせず、台本へ落ちる理由に写す）。
    /// 設定のタイムアウトを越えた呼び出しは [`CallOutcome::Timeout`] にする。
    fn block_on_chat(&self, rt: &tokio::runtime::Runtime, request: ChatRequest) -> CallOutcome {
        let timeout = self.inner.config.llm_timeout;
        let gateway = Arc::clone(&self.inner.gateway);
        // `tokio::time::timeout` はタイマー要のため、ランタイム上の async ブロック内で
        // 組み立てる（外で作ると "no reactor running" で落ちる）。
        match rt.block_on(async move {
            tokio::time::timeout(
                timeout,
                tokio::spawn(async move { gateway.chat(request).await }),
            )
            .await
        }) {
            Err(_elapsed) => CallOutcome::Timeout,
            // panic・キャンセルのどちらでも中身は出さず固定の理由に写す。
            Ok(Err(_join)) => CallOutcome::Aborted(REASON_ABORTED.to_owned()),
            Ok(Ok(Err(err))) => CallOutcome::Err(err),
            Ok(Ok(Ok(reply))) => CallOutcome::Reply(reply),
        }
    }

    /// A/B の応答を案の投稿と判断待ちに写し、AwaitingDecision へ進める。
    fn complete(&self, task: &RunnerTask, reply: ChatReply) -> Result<(), String> {
        let (option_a, option_b) = parse_ab(&reply.text)?;
        self.post_stage(
            task,
            &format!("{PROPOSALS_LEAD}\n\n案A: {option_a}\n\n案B: {option_b}"),
        )?;
        // 判断待ちの作成とタスクへの `decision_id`・状態の保存を、book → 台帳の順に
        // 両方のロックを持ったまま行う。作成直後に確定されても、`on_decision_made`
        // は book のロックを待つので、保存済みの ID と AwaitingDecision を見る
        // （HTTP の decide は台帳のロックを離してから runner を呼ぶので、逆順の
        // 取得は無い）。
        let mut book = self
            .inner
            .book
            .lock()
            .map_err(|_| "タスク台帳のロックに失敗しました".to_owned())?;
        let mut ledger = self
            .inner
            .ledger
            .lock()
            .map_err(|_| "台帳のロックに失敗しました".to_owned())?;
        let decision_id = ledger
            .create_decision(
                task.workspace_id.clone(),
                CreateDecisionRequest {
                    channel_id: task.channel_id.clone(),
                    request_message_id: task.request_message_id.clone(),
                    requester: task.requester.clone(),
                    decider: self.inner.config.decider.clone(),
                    question: task.request_body.clone(),
                    options: vec![
                        DecisionOption {
                            option_id: OptionId::from("a"),
                            body: option_a,
                        },
                        DecisionOption {
                            option_id: OptionId::from("b"),
                            body: option_b,
                        },
                    ],
                },
                now_ms(),
            )
            .map_err(|_| "判断待ちを作れませんでした".to_owned())?
            .decision_id
            .clone();
        if let Some(task) = book.tasks.get_mut(&task.task_id) {
            task.decision_id = Some(decision_id);
            task.state = TaskState::AwaitingDecision;
            task.stop_reason = None;
        }
        drop(ledger);
        drop(book);
        Ok(())
    }

    /// 「止まっていることと理由」を投稿し、タスクを Stopped にする。
    fn stop(&self, task: &RunnerTask, reason: &str) {
        let _ = self.post_stage(task, &format!("止まりました: {reason}"));
        self.set_state(&task.task_id, TaskState::Stopped, Some(reason.to_owned()));
    }

    /// runner 段階の投稿（bot 発言）。ロックはこの書き込みだけの短い区間。
    fn post_stage(&self, task: &RunnerTask, body: &str) -> Result<(), String> {
        self.inner
            .store
            .lock()
            .map_err(|_| "保存部のロックに失敗しました".to_owned())?
            .add_message(
                NewMessage {
                    workspace_id: task.workspace_id.clone(),
                    channel_id: task.channel_id.clone(),
                    author_id: self.inner.config.bot_member_id.clone(),
                    member_kind: MemberKind::Bot,
                    purpose_id: PurposeId::P01,
                    body: body.to_owned(),
                    thread_root: None,
                    client_msg_id: None,
                    attachments: vec![],
                },
                now_ms(),
            )
            .map(|_| ())
            .map_err(|err| {
                if err == StoreError::ReplyGuardBlocked {
                    REPLY_GUARD_AI_REJECTION.to_owned()
                } else {
                    "発言を保存できませんでした".to_owned()
                }
            })
    }

    /// 保存以外の台帳へ出す前の出口検査。AI へ返す理由は固定の汎用文だけ。
    fn check_stage(&self, task: &RunnerTask, body: &str) -> Result<(), String> {
        self.inner
            .store
            .lock()
            .map_err(|_| "保存部のロックに失敗しました".to_owned())?
            .check_bot_body(&task.channel_id, body)
            .map_err(|_| REPLY_GUARD_AI_REJECTION.to_owned())
    }

    fn set_state(&self, task_id: &RunnerTaskId, state: TaskState, stop_reason: Option<String>) {
        if let Ok(mut book) = self.inner.book.lock()
            && let Some(task) = book.tasks.get_mut(task_id)
        {
            task.state = state;
            task.stop_reason = stop_reason;
        }
    }

    /// `from` のときだけ `to` に進める（二重の決定通知で下書き生成が
    /// 重複して走らないよう、確認と遷移を同じロックで行う）。
    fn transition(&self, task_id: &RunnerTaskId, from: TaskState, to: TaskState) -> bool {
        let Ok(mut book) = self.inner.book.lock() else {
            return false;
        };
        let Some(task) = book.tasks.get_mut(task_id) else {
            return false;
        };
        if task.state != from {
            return false;
        }
        task.state = to;
        true
    }

    fn set_draft(&self, task_id: &RunnerTaskId, draft: MailDraft, card_id: CardId) {
        if let Ok(mut book) = self.inner.book.lock()
            && let Some(task) = book.tasks.get_mut(task_id)
        {
            task.draft = Some(draft);
            task.card_id = Some(card_id);
        }
    }
}

/// LLM 呼び出しの結果（runner 内部用。応答本文など内部の値は残さない）。
enum CallOutcome {
    Reply(ChatReply),
    Err(LlmError),
    /// 設定のタイムアウトを越えた（応答は捨てる）。
    Timeout,
    /// 呼び出しタスクが panic・キャンセルで中断した。
    Aborted(String),
}

/// A/B 案の応答スキーマ（LLM への要求に使う）。
fn ab_schema() -> Value {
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

/// メール下書きの応答スキーマ（#330。宛先・件名・本文）。
pub(crate) fn draft_schema() -> Value {
    serde_json::json!({
        "type": "object",
        "required": ["to", "subject", "body"],
        "properties": {
            "to": {"type": "string"},
            "subject": {"type": "string"},
            "body": {"type": "string"}
        },
        "additionalProperties": false
    })
}

/// LLM への要求。応答は `schema` 指定の A/B JSON に固定し、runner 側でも同じ形に解釈する。
fn ab_request(request_body: &str) -> ChatRequest {
    ChatRequest {
        messages: vec![
            ChatMessage::system(
                "あなたは社内の AI Bot「ハル」です。依頼に対して案を A/B の2つ作ってください。",
            ),
            ChatMessage::user(request_body.to_owned()),
        ],
        schema: Some(ab_schema()),
    }
}

/// メール下書き生成の LLM への要求（#330）。決定された案を入力に、
/// B社宛ての下書きデータを `schema` 指定の JSON で受ける。
fn draft_request(request_body: &str, chosen_body: &str) -> ChatRequest {
    ChatRequest {
        messages: vec![
            ChatMessage::system(
                "あなたは社内の AI Bot「ハル」です。決定された案をもとに、\
                 取引先の B社宛てのメール下書き（宛先・件名・本文）を作ってください。",
            ),
            ChatMessage::user(format!(
                "依頼: {request_body}\n\n{CHOSEN_LABEL}{chosen_body}"
            )),
        ],
        schema: Some(draft_schema()),
    }
}

/// 下書き要求の user メッセージで、決定された案の直前に置く見出し
/// （台本モードの gateway が決定された案を取り出すのにも使う）。
const CHOSEN_LABEL: &str = "決定された案: ";

/// 台本のメール下書き（合成）。件名・宛先は固定で、本文では決定された案を
/// 独立した段落に全文で示す（実 LLM 失敗時のフォールバックと台本モードの両方で使う）。
pub(crate) fn script_draft(chosen_body: &str) -> MailDraft {
    MailDraft {
        to: "B社 ご担当者".to_owned(),
        subject: "案件B 納期のご相談".to_owned(),
        body: format!(
            "お世話になっております。案件Bの納期について、以下の案で調整させていただけますでしょうか。\n\n{chosen_body}\n\nご検討のほど、よろしくお願いいたします。"
        ),
        template: true,
    }
}

/// 下書き要求から決定された案を取り出す（台本モード用。見つからなければ空）。
pub(crate) fn chosen_from_draft_request(req: &ChatRequest) -> &str {
    req.messages
        .iter()
        .rev()
        .find_map(|m| m.content.split_once(CHOSEN_LABEL).map(|(_, chosen)| chosen))
        .unwrap_or_default()
}

/// 台本の応答（フォールバック用。`usage` は 0 のまま）。
fn script_reply(text: &'static str) -> ChatReply {
    ChatReply {
        text: text.to_owned(),
        usage: Usage::default(),
    }
}

/// 外部へ投稿してよい LLM 失敗の理由。内部の文字列（提供元の応答本文など）は含めない。
fn llm_reason(err: &LlmError) -> String {
    match err {
        LlmError::NotSent(_) => "LLM へ送信できませんでした".to_owned(),
        LlmError::OutcomeUnknown(_) => "LLM の結果が不明です".to_owned(),
        LlmError::Rejected { status, .. } => format!("提供元が拒否しました（status {status}）"),
        LlmError::Invalid(_) => REASON_INVALID.to_owned(),
    }
}

/// 応答本文を A/B の形に解釈する。`option_a`・`option_b` の非空白文字列が必須。
fn parse_ab(text: &str) -> Result<(String, String), String> {
    let value: serde_json::Value = serde_json::from_str(text).map_err(|_| invalid_ab())?;
    let pick = |key: &str| pick_str(&value, key).ok_or_else(invalid_ab);
    Ok((pick("option_a")?, pick("option_b")?))
}

fn invalid_ab() -> String {
    "応答を A/B の形に解釈できません".to_owned()
}

/// 応答本文をメール下書きの形に解釈する。`to`・`subject`・`body` の
/// 非空白文字列が必須。承認カードに入れられない件名（改行入りなど）も断る。
fn parse_draft(text: &str) -> Result<MailDraft, String> {
    let invalid = || "応答をメール下書きの形に解釈できません".to_owned();
    let value: serde_json::Value = serde_json::from_str(text).map_err(|_| invalid())?;
    let pick = |key: &str| pick_str(&value, key).ok_or_else(invalid);
    let draft = MailDraft {
        to: pick("to")?,
        subject: pick("subject")?,
        body: pick("body")?,
        template: false,
    };
    draft
        .payload(SIMULATED_ACCOUNT)
        .check_subject()
        .map_err(|_| invalid())?;
    Ok(draft)
}

/// `value` から `key` の非空白文字列を取り出す。
fn pick_str(value: &Value, key: &str) -> Option<String> {
    value
        .get(key)
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

/// サーバーが付ける現在時刻（UNIX エポックからのミリ秒）。
fn now_ms() -> u64 {
    u64::try_from(
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0),
    )
    .unwrap_or(u64::MAX)
}
