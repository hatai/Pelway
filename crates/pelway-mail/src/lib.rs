//! 承認済みのメール 1 通を Cloudflare Email Service に渡し、結果を 3 つに分ける部品
//! （#1437）。決まりは `docs/adr/0016-external-email-sending.md`。
//!
//! - 1 回の [`MailClient::send`] で出す要求は最大 1 件。再送もリダイレクトの追跡も
//!   しない。提供元に冪等キーの記載が無く、やり直すと二重に届くおそれがあるため。
//! - 送られていないと言い切れないものは、すべて [`SendOutcome::Unknown`] にする。
//! - 宛先の許可リスト、承認の確認、送信の開始の記録は、呼び出す側（`pelway-http` の `mail`）の責務。
//! - トークン・宛先・件名・本文は、`Debug` にもログにも出さない。

#![forbid(unsafe_code)]

mod outcome;

use std::net::SocketAddr;
use std::time::Duration;

use reqwest::header::{AUTHORIZATION, HeaderMap, HeaderValue};
use serde_json::json;

pub use outcome::{NotSentReason, SendOutcome, UnknownReason};

const API_BASE: &str = "https://api.cloudflare.com/client/v4";
const OPERATION_ID_HEADER: &str = "X-Pelway-Operation-Id";
const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const TIMEOUT: Duration = Duration::from_secs(30);
/// 応答の本文を読む上限。超えたら読めない応答として扱う。
const MAX_RESPONSE_BYTES: usize = 64 * 1024;

/// 送るメール 1 通。宛先は 1 件だけで、本文はテキストだけ。
#[derive(Clone, PartialEq, Eq)]
pub struct Mail {
    pub from: String,
    pub to: String,
    pub subject: String,
    pub body: String,
}

impl std::fmt::Debug for Mail {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Mail([redacted])")
    }
}

/// クライアントを組み立てられない理由。
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum ConfigError {
    /// アカウント ID は URL の一部になるため、英数字だけを受け取る。
    #[error("account id must be ASCII alphanumeric")]
    InvalidAccountId,
    #[error("API token is empty or cannot be used in a header")]
    InvalidToken,
    #[error("test endpoint must be a loopback address")]
    NotLoopback,
    #[error("HTTP client could not be built")]
    HttpClient,
}

/// Cloudflare Email Service へ送るクライアント。
pub struct MailClient {
    http: reqwest::Client,
    url: String,
    loopback: bool,
}

impl std::fmt::Debug for MailClient {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("MailClient([redacted])")
    }
}

impl MailClient {
    /// 本物の Cloudflare につなぐクライアント。
    ///
    /// # Errors
    /// アカウント ID かトークンが使えない形のとき。
    pub fn new(account_id: &str, token: &str) -> Result<Self, ConfigError> {
        Self::build(API_BASE, account_id, token, CONNECT_TIMEOUT, TIMEOUT, true)
    }

    /// 模擬サーバーにつなぐクライアント。平文の HTTP になるので、ループバックだけに
    /// 限る。接続の期限切れを全体の期限切れと見分けられるよう、接続の期限を先に切らせる。
    ///
    /// # Errors
    /// [`MailClient::new`] と同じ場合と、`addr` がループバックでないとき。
    pub fn for_loopback(
        addr: SocketAddr,
        account_id: &str,
        token: &str,
        timeout: Duration,
    ) -> Result<Self, ConfigError> {
        if !addr.ip().is_loopback() {
            return Err(ConfigError::NotLoopback);
        }
        Self::build(
            &format!("http://{addr}"),
            account_id,
            token,
            timeout / 2,
            timeout,
            false,
        )
    }

    fn build(
        base: &str,
        account_id: &str,
        token: &str,
        connect_timeout: Duration,
        timeout: Duration,
        https_only: bool,
    ) -> Result<Self, ConfigError> {
        if account_id.is_empty() || !account_id.bytes().all(|b| b.is_ascii_alphanumeric()) {
            return Err(ConfigError::InvalidAccountId);
        }
        if token.is_empty() {
            return Err(ConfigError::InvalidToken);
        }
        let mut authorization = HeaderValue::from_str(&format!("Bearer {token}"))
            .map_err(|_| ConfigError::InvalidToken)?;
        authorization.set_sensitive(true);
        #[expect(
            clippy::disallowed_methods,
            reason = "再送・リダイレクト・タイムアウトをここで決めるため"
        )]
        let http = reqwest::Client::builder()
            // reqwest の既定は、安全に見える失敗の再送と、リダイレクトの追跡をする。
            // どちらも同じメールを 2 回出しうるので止める。
            .retry(reqwest::retry::never())
            .redirect(reqwest::redirect::Policy::none())
            // 接続を使い回さない。使い回した接続が切れていると、下の層が要求を自動で
            // 出し直すことがあり、上の再送の停止では止まらないため。0 にすると接続の置き場
            // そのものが作られないので、HTTP/2 の接続も共有されない。
            .pool_max_idle_per_host(0)
            // 環境変数のプロキシを使わない。接続先を固定し、「接続できなかった」の
            // 意味を提供元との接続だけにするため。
            .no_proxy()
            .https_only(https_only)
            .connect_timeout(connect_timeout)
            .timeout(timeout)
            .default_headers(HeaderMap::from_iter([(AUTHORIZATION, authorization)]))
            .build()
            .map_err(|_| ConfigError::HttpClient)?;
        Ok(Self {
            http,
            url: format!("{base}/accounts/{account_id}/email/sending/send"),
            loopback: !https_only,
        })
    }

    /// 模擬サーバーにつなぐクライアントか。
    #[must_use]
    pub fn is_loopback(&self) -> bool {
        self.loopback
    }

    /// メールを 1 回だけ送り、結果を返す。`operation_id` は、結果が分からないときに
    /// 人が提供元の管理画面で照合するため、独自のヘッダーに付ける。
    ///
    /// 呼び出す側は、この関数を呼ぶ前に送信の開始を記録し終えておく。
    pub async fn send(&self, mail: &Mail, operation_id: &str) -> SendOutcome {
        let outcome = self.send_once(mail, operation_id).await;
        // 宛先や本文を含まない、結果の種類だけを残す。
        tracing::info!(outcome = outcome.kind(), "mail send finished");
        outcome
    }

    async fn send_once(&self, mail: &Mail, operation_id: &str) -> SendOutcome {
        if !valid_operation_id(operation_id) {
            return SendOutcome::NotSent(NotSentReason::InvalidOperationId);
        }
        let body = json!({
            "from": mail.from,
            "to": mail.to,
            "subject": mail.subject,
            "text": mail.body,
            "headers": { OPERATION_ID_HEADER: operation_id },
        });
        let mut response = match self.http.post(&self.url).json(&body).send().await {
            Ok(response) => response,
            // 接続を確立する前の失敗だけが「要求が出ていない」と言い切れる。
            Err(e) if e.is_connect() => {
                // エラーの文は接続先などを含みうるので、期限切れかどうかだけを残す。
                tracing::warn!(timed_out = e.is_timeout(), "mail connection failed");
                return SendOutcome::NotSent(NotSentReason::ConnectFailed);
            }
            Err(_) => return SendOutcome::Unknown(UnknownReason::NoResponse),
        };
        let status = response.status().as_u16();
        let mut bytes = Vec::new();
        loop {
            match response.chunk().await {
                Ok(Some(chunk)) if bytes.len() + chunk.len() <= MAX_RESPONSE_BYTES => {
                    bytes.extend_from_slice(&chunk);
                }
                Ok(None) => return outcome::classify(status, &bytes, &mail.to),
                Ok(Some(_)) | Err(_) => {
                    return SendOutcome::Unknown(UnknownReason::UnreadableResponse { status });
                }
            }
        }
    }
}

/// ヘッダーの値と管理画面の検索にそのまま使える形だけを受け取る。
fn valid_operation_id(id: &str) -> bool {
    (1..=128).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}
