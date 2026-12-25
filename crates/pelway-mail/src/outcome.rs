//! 提供元の応答を「送信済み」「送られていない」「結果不明」に分ける。
//! 分け方の正本は ADR 0016 の「失敗の分け方」。

use serde::Deserialize;

/// 1 回の送信の結果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SendOutcome {
    /// 提供元が受理した。相手に届いたという意味ではない。
    Accepted { message_id: String },
    /// 送られていない、または届かなかったことがはっきりしている。
    NotSent(NotSentReason),
    /// 送られたかどうか分からない。再送せず、人が確かめる。
    Unknown(UnknownReason),
}

impl SendOutcome {
    /// ログに出してよい、結果の種類の名前。
    #[must_use]
    pub fn kind(&self) -> &'static str {
        match self {
            Self::Accepted { .. } => "accepted",
            Self::NotSent(_) => "not_sent",
            Self::Unknown(_) => "unknown",
        }
    }
}

/// 送られていない理由。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NotSentReason {
    /// 操作の ID がヘッダーに入れられない形。要求を出していない。
    InvalidOperationId,
    /// 提供元との接続を確立できなかった。
    ConnectFailed,
    /// 提供元が要求を拒否した。`code` は提供元のエラーのコード。
    Rejected { status: u16, code: u32 },
    /// 宛先に届かないと提供元が確定した。
    Bounced,
    /// 宛先が提供元の配信停止の一覧にある。
    Suppressed,
}

/// 結果が分からない理由。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UnknownReason {
    /// 要求が届いた可能性があるが、応答が無い（切断、時間切れ）。
    NoResponse,
    /// 応答の本文を最後まで読めない、または決まった形でない。
    UnreadableResponse { status: u16 },
    /// 受理されたが、宛先の結果が無いか、食い違っている。
    RecipientUnclear,
    /// 提供元のエラーの一覧に無い応答（5xx とリダイレクトを含む）。
    UnexpectedResponse { status: u16 },
}

/// 要求が拒否され、送られていないと言える番号とコードの組。
/// 出典: <https://developers.cloudflare.com/email-service/api/send-emails/rest-api/#error-responses>
/// 5xx は ADR 0016 のとおり結果不明にするので、ここに入れない。
const REJECTIONS: &[(u16, u32)] = &[
    (400, 10001),
    (400, 10200),
    (400, 10201),
    (400, 10202),
    (400, 10205),
    (401, 10101),
    (401, 10103),
    (403, 10102),
    (403, 10105),
    (403, 10203),
    (403, 10204),
    (403, 10207),
    (403, 10208),
    (404, 10000),
    (409, 10206),
    (429, 10004),
];

#[derive(Deserialize)]
struct Success {
    success: bool,
    result: Delivery,
}

#[derive(Deserialize)]
struct Delivery {
    message_id: String,
    delivered: Vec<String>,
    queued: Vec<String>,
    permanent_bounces: Vec<String>,
    suppressed_recipients: Vec<String>,
}

#[derive(Deserialize)]
struct Failure {
    success: bool,
    errors: Vec<ApiError>,
}

#[derive(Deserialize)]
struct ApiError {
    code: u32,
}

pub(crate) fn classify(status: u16, body: &[u8], recipient: &str) -> SendOutcome {
    if status == 200 {
        return match serde_json::from_slice::<Success>(body) {
            Ok(Success {
                success: true,
                result,
            }) => classify_delivery(result, recipient),
            _ => SendOutcome::Unknown(UnknownReason::UnreadableResponse { status }),
        };
    }
    let unexpected = SendOutcome::Unknown(UnknownReason::UnexpectedResponse { status });
    let Ok(Failure {
        success: false,
        errors,
    }) = serde_json::from_slice(body)
    else {
        return unexpected;
    };
    // 1 つでも一覧に無いコードがあれば、拒否だけだったとは言い切れない。
    match errors.first() {
        Some(first)
            if errors
                .iter()
                .all(|e| REJECTIONS.contains(&(status, e.code))) =>
        {
            SendOutcome::NotSent(NotSentReason::Rejected {
                status,
                code: first.code,
            })
        }
        _ => unexpected,
    }
}

fn classify_delivery(result: Delivery, recipient: &str) -> SendOutcome {
    let listed = |list: &[String]| {
        list.iter()
            .any(|a| a.trim().eq_ignore_ascii_case(recipient.trim()))
    };
    let accepted = listed(&result.delivered) || listed(&result.queued);
    let bounced = listed(&result.permanent_bounces);
    let suppressed = listed(&result.suppressed_recipients);
    match (accepted, bounced, suppressed) {
        (true, false, false) => SendOutcome::Accepted {
            message_id: result.message_id,
        },
        (false, true, _) => SendOutcome::NotSent(NotSentReason::Bounced),
        (false, false, true) => SendOutcome::NotSent(NotSentReason::Suppressed),
        // どの一覧にも無い、または受理と不達の両方にある。
        _ => SendOutcome::Unknown(UnknownReason::RecipientUnclear),
    }
}
