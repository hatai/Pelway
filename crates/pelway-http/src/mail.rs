//! 承認したメールを本当に送るための設定と、承認から送信までの順序（#1438）。
//! 決まりは `docs/adr/0016-external-email-sending.md`、設定の手順は
//! `docs/dev-environment.md` の「本物のメール送信」。
//!
//! 既定では無効で、[`Mailer::from_vars`] が `None` を返す。有効にしたのに足りない設定が
//! あれば、疑似送信には切り替えずエラーにする。エラーの文に、設定の値は出さない。

use std::collections::HashSet;
use std::ffi::OsString;
use std::net::SocketAddr;
use std::sync::MutexGuard;
use std::time::Duration;

use pelway_contract::approval::{
    ApprovalCard, ApproveError, ApproveOutcome, ApproveRequest, SendResult, SendRoute,
};
use pelway_contract::ids::{MemberId, OperationId};
use pelway_contract::ledger::{ApprovalLedger, BeginApproval};
use pelway_contract::member::MemberKind;
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::task::ActionKind;
use pelway_mail::{ConfigError, Mail, MailClient, NotSentReason, SendOutcome, UnknownReason};
use tokio::runtime::{Builder, Runtime};

use crate::{SharedLedger, now_ms};

/// 本物の送信を有効にする変数。`true` のときだけ有効になる。
pub const ENABLED_ENV: &str = "PELWAY_MAIL_SEND_ENABLED";
/// 提供元の API トークン。
pub const TOKEN_ENV: &str = "PELWAY_MAIL_API_TOKEN";
/// 提供元のアカウント ID。
pub const ACCOUNT_ENV: &str = "PELWAY_MAIL_ACCOUNT_ID";
/// 送信元のアドレス。
pub const FROM_ENV: &str = "PELWAY_MAIL_FROM";
/// 送ってよい宛先。カンマ区切り。
pub const ALLOWED_ENV: &str = "PELWAY_MAIL_ALLOWED_RECIPIENTS";
/// AI の下書きの宛先にするアドレス。許可リストに要る。
pub const DRAFT_RECIPIENT_ENV: &str = "PELWAY_MAIL_DRAFT_RECIPIENT";
/// 模擬サーバーの `127.0.0.1:<port>`。あれば、本物の提供元の代わりにここへ送る。
/// 空の値はエラーにする。
pub const LOOPBACK_ENV: &str = "PELWAY_MAIL_LOOPBACK_ADDR";
/// デモの保存先の PostgreSQL の接続先を渡す変数。
pub const DATABASE_URL_ENV: &str = "PELWAY_DEMO_DATABASE_URL";

const LOOPBACK_TIMEOUT: Duration = Duration::from_secs(5);

/// 許可リストの宛先にだけ、承認済みのメールを送る。
#[derive(Debug)]
pub struct Mailer {
    client: MailClient,
    from: String,
    /// [`normalize_address`] を通した宛先。
    allowed: HashSet<String>,
    runtime: Runtime,
}

impl Mailer {
    /// # Errors
    /// 送信元か許可リストの値がアドレスでないとき、許可リストが空のとき、送信用の
    /// ランタイムを作れないとき。
    pub fn new(client: MailClient, from: &str, allowed: &[&str]) -> Result<Self, String> {
        if normalize_address(from).is_none() {
            return Err(format!("{FROM_ENV} がメールアドレスの形ではありません"));
        }
        let allowed: HashSet<String> = allowed
            .iter()
            .map(|a| normalize_address(a))
            .collect::<Option<_>>()
            .ok_or_else(|| format!("{ALLOWED_ENV} にメールアドレスの形でない値があります"))?;
        if allowed.is_empty() {
            return Err(format!("{ALLOWED_ENV} に宛先がありません"));
        }
        let runtime = Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .map_err(|e| format!("メール送信の準備に失敗しました: {e}"))?;
        Ok(Self {
            client,
            from: from.to_owned(),
            allowed,
            runtime,
        })
    }

    /// 送信元のアドレス。承認カードの `account` は、これと同じでなければ送らない。
    #[must_use]
    pub fn from_address(&self) -> &str {
        &self.from
    }

    /// 起動時に出す、送り先の種類。
    #[must_use]
    pub fn mode(&self) -> &'static str {
        if self.client.is_loopback() {
            "loopback"
        } else {
            "live"
        }
    }

    fn route(&self) -> SendRoute {
        let from = self.from.clone();
        if self.client.is_loopback() {
            SendRoute::Loopback { from }
        } else {
            SendRoute::Live { from }
        }
    }

    /// 変数から組み立てる。無効なら `None`。`get` で変数を読む。
    ///
    /// # Errors
    /// 有効なのに、足りない設定か使えない値があるとき。保存先が無い場合も含む。再起動の
    /// 後に同じ承認で 2 回送らないためには、開始の記録が残っている必要があるため。
    pub fn from_vars(get: impl Fn(&str) -> Option<OsString>) -> Result<Option<Self>, String> {
        let var = |name: &str| non_blank_var(&get, name);
        match var(ENABLED_ENV)?.as_deref() {
            None | Some("false") => return Ok(None),
            Some("true") => {}
            Some(_) => {
                return Err(format!(
                    "{ENABLED_ENV} には true か false を指定してください"
                ));
            }
        }
        let required = |name: &str| {
            var(name)?.ok_or_else(|| format!("{ENABLED_ENV}=true のときは {name} が要ります"))
        };
        required(DATABASE_URL_ENV)?;
        let account = required(ACCOUNT_ENV)?;
        let from = required(FROM_ENV)?;
        let allowed = required(ALLOWED_ENV)?;
        let allowed: Vec<&str> = allowed
            .split(',')
            .map(str::trim)
            .filter(|a| !a.is_empty())
            .collect();
        // 空でも未設定とみなさない。模擬サーバーのつもりで、本物へ送ることになるため。
        let loopback = utf8_var(&get, LOOPBACK_ENV)?;
        let client = match &loopback {
            Some(addr) => {
                let addr: SocketAddr = addr.parse().map_err(|_| {
                    format!("{LOOPBACK_ENV} は 127.0.0.1:<port> の形で指定してください")
                })?;
                // 平文の HTTP なので、本物のトークンは読まず、渡さない。
                MailClient::for_loopback(addr, &account, "loopback", LOOPBACK_TIMEOUT)
            }
            None => MailClient::new(&account, &required(TOKEN_ENV)?),
        }
        .map_err(|e| match e {
            ConfigError::InvalidAccountId => format!("{ACCOUNT_ENV} の形が正しくありません"),
            ConfigError::InvalidToken => format!("{TOKEN_ENV} はヘッダーに載せられない値です"),
            ConfigError::NotLoopback => format!("{LOOPBACK_ENV} はループバックにしてください"),
            ConfigError::HttpClient => format!("メール送信の準備に失敗しました: {e}"),
        })?;
        Self::new(client, from.trim(), &allowed).map(Some)
    }

    /// 承認した内容を、このサーバーから送ってよいか。
    fn check(&self, payload: &ActionPayload) -> Result<Mail, ApproveError> {
        // 承認者が見た送信元と違うアドレスから送らない。
        if payload.account != self.from {
            return Err(ApproveError::SenderMismatch);
        }
        let to =
            normalize_address(&payload.recipient).ok_or(ApproveError::RecipientNotAnAddress)?;
        if !self.allowed.contains(&to) {
            return Err(ApproveError::RecipientNotAllowed);
        }
        // 添付は送れない。黙って落とすと、承認した内容と違うメールになる。
        let subject = payload.subject.clone().filter(|s| !s.trim().is_empty());
        let (Some(subject), true) = (subject, payload.attachments.is_empty()) else {
            return Err(ApproveError::MailContentUnsupported);
        };
        Ok(Mail {
            from: self.from.clone(),
            to: payload.recipient.clone(),
            subject,
            body: payload.body.clone(),
        })
    }
}

/// AI の下書きの宛先を変数から読む。未設定なら `None`。`get` で変数を読む。
///
/// # Errors
/// 送信が無効のとき（送れるつもりで疑似送信になるのを防ぐ）と、許可リストに無いとき。
pub fn draft_recipient_from_vars(
    mailer: Option<&Mailer>,
    get: impl Fn(&str) -> Option<OsString>,
) -> Result<Option<String>, String> {
    let Some(to) = non_blank_var(&get, DRAFT_RECIPIENT_ENV)? else {
        return Ok(None);
    };
    let to = to.trim();
    let Some(mailer) = mailer else {
        return Err(format!(
            "{DRAFT_RECIPIENT_ENV} は {ENABLED_ENV}=true のときだけ使えます"
        ));
    };
    if !normalize_address(to).is_some_and(|to| mailer.allowed.contains(&to)) {
        return Err(format!(
            "{DRAFT_RECIPIENT_ENV} の宛先が {ALLOWED_ENV} にありません"
        ));
    }
    Ok(Some(to.to_owned()))
}

fn utf8_var(get: &impl Fn(&str) -> Option<OsString>, name: &str) -> Result<Option<String>, String> {
    get(name)
        .map(|v| {
            v.into_string()
                .map_err(|_| format!("{name} が UTF-8 ではありません"))
        })
        .transpose()
}

/// 空白だけの値は未設定とみなす。
fn non_blank_var(
    get: &impl Fn(&str) -> Option<OsString>,
    name: &str,
) -> Result<Option<String>, String> {
    Ok(utf8_var(get, name)?.filter(|v| !v.trim().is_empty()))
}

/// このカードを承認したときに使う送信の部品。メールとして送るのは顧客への送信だけで、
/// ほかの操作は疑似送信のまま（`None`）。
pub(crate) fn mailer_for<'a>(
    mailer: Option<&'a Mailer>,
    card: &ApprovalCard,
) -> Option<&'a Mailer> {
    mailer.filter(|_| card.payload.action_kind == ActionKind::CustomerSend)
}

/// このカードを承認したときの送り方。
pub(crate) fn send_route(mailer: Option<&Mailer>, card: &ApprovalCard) -> SendRoute {
    mailer_for(mailer, card).map_or(SendRoute::Simulated, Mailer::route)
}

/// 承認の結果と、この要求で送信したときの結果の種類。
pub(crate) type Approved = (ApproveOutcome, Option<SendOutcome>);

/// 承認を予約し、開始を保存し、台帳のロックを離してから 1 回だけ送り、結果を記録する。
/// 送れない内容なら予約を取り消し、カードを変えない。
pub(crate) fn approve_and_send(
    mailer: &Mailer,
    shared: &SharedLedger,
    mut ledger: MutexGuard<'_, ApprovalLedger>,
    req: &ApproveRequest,
    operator: &MemberId,
    kind: MemberKind,
) -> Result<Approved, ApproveError> {
    let ticket = match ledger.begin_approve(req, operator)? {
        BeginApproval::Replay(outcome) => return Ok((outcome, None)),
        BeginApproval::Reserved(ticket) => ticket,
    };
    let now = now_ms();
    let checked = match ledger.card(&req.card_id) {
        _ if kind != MemberKind::Human => Err(ApproveError::NotHuman),
        None => Err(ApproveError::CardNotFound),
        _ if req.send_route != mailer.route().kind() => Err(ApproveError::SendRouteMismatch),
        Some(card) if card.deadline.is_some_and(|d| d <= now) => Err(ApproveError::Expired),
        Some(card) => mailer.check(&card.payload),
    }
    .and_then(|mail| Ok((mail, new_operation_id()?)));
    let (mail, operation_id) = match checked {
        Ok(ready) => ready,
        Err(e) => {
            ledger.abort_before_send(ticket);
            return Err(e);
        }
    };
    let started = ledger.start_send(ticket, operation_id.clone(), now)?;
    drop(ledger);

    let span = tracing::info_span!(
        "send_mail",
        trace_id = %pelway_contract::trace::trace_id_for_card(&req.card_id),
        card = %req.card_id,
    );
    let sent = span.in_scope(|| {
        mailer
            .runtime
            .block_on(mailer.client.send(&mail, operation_id.as_str()))
    });
    // ここで失敗しても、開始の記録が残っているので、再起動すると結果不明になる。
    let mut ledger = shared.lock().map_err(|_| ApproveError::Unavailable)?;
    let outcome = ledger.finish_send(started, to_result(&sent))?;
    Ok((outcome, Some(sent)))
}

fn new_operation_id() -> Result<OperationId, ApproveError> {
    let bytes = crate::log::read_salt_from(std::path::Path::new(crate::log::SALT_SOURCE))
        .map_err(|_| ApproveError::Unavailable)?;
    let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
    Ok(OperationId::from(format!("op-{hex}").as_str()))
}

fn to_result(outcome: &SendOutcome) -> SendResult {
    let not_sent = |reason: String| SendResult::NotSent { reason };
    let unknown = |reason: String| SendResult::Unknown { reason };
    match outcome {
        SendOutcome::Accepted { message_id } => SendResult::Sent {
            provider_message_id: message_id.clone(),
        },
        SendOutcome::NotSent(reason) => not_sent(match reason {
            NotSentReason::InvalidOperationId => "invalid_operation_id".to_owned(),
            NotSentReason::ConnectFailed => "connect_failed".to_owned(),
            NotSentReason::Rejected { status, code } => format!("rejected_{status}_{code}"),
            NotSentReason::Bounced => "bounced".to_owned(),
            NotSentReason::Suppressed => "suppressed".to_owned(),
        }),
        SendOutcome::Unknown(reason) => unknown(match reason {
            UnknownReason::NoResponse => "no_response".to_owned(),
            UnknownReason::UnreadableResponse { status } => format!("unreadable_response_{status}"),
            UnknownReason::RecipientUnclear => "recipient_unclear".to_owned(),
            UnknownReason::UnexpectedResponse { status } => format!("unexpected_response_{status}"),
        }),
    }
}

/// 表示名の無いアドレス 1 件だけを受け取り、比較用にドメインを小文字にして返す。
/// `@` の前は、大文字と小文字を区別する提供元がありうるので変えない。
fn normalize_address(address: &str) -> Option<String> {
    let (local, domain) = address.split_once('@')?;
    let local_ok = !local.is_empty()
        && local
            .bytes()
            .all(|b| b.is_ascii_graphic() && !br#"<>()[],;:\"@"#.contains(&b));
    let domain_ok = domain.split('.').all(|label| {
        !label.is_empty()
            && label
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-')
    });
    (local_ok && domain_ok).then(|| format!("{local}@{}", domain.to_ascii_lowercase()))
}
