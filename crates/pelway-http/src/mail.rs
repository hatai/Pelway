//! 承認したメールを本当に送るときの、許可リストと、承認から送信までの順序（#1438）。
//! 決まりは `docs/adr/0016-external-email-sending.md`。

use std::collections::HashSet;
use std::sync::MutexGuard;

use pelway_contract::approval::{ApproveError, ApproveOutcome, ApproveRequest, SendResult};
use pelway_contract::ids::{MemberId, OperationId};
use pelway_contract::ledger::{ApprovalLedger, BeginApproval};
use pelway_contract::member::MemberKind;
use pelway_contract::snapshot::ActionPayload;
use pelway_mail::{Mail, MailClient, NotSentReason, SendOutcome, UnknownReason};
use tokio::runtime::{Builder, Runtime};

use crate::{SharedLedger, now_ms};

/// 送信元のアドレス。
pub const FROM_ENV: &str = "PELWAY_MAIL_FROM";
/// 送ってよい宛先。カンマ区切り。
pub const ALLOWED_ENV: &str = "PELWAY_MAIL_ALLOWED_RECIPIENTS";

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

    /// 承認した内容を、このサーバーから送ってよいか。
    fn check(&self, payload: &ActionPayload) -> Result<Mail, ApproveError> {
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
