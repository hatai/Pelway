//! 1 つのデータベースを使うサーバーを、1 プロセスに限る（#1529）。
//!
//! 台帳は、書くサーバーが 1 プロセスだけという前提で作られている。2 つ動くと、互いの
//! 変更が見えず、本文やコメントを上書きし合う。同じカードの二重送信は、カードの保存でも
//! 断る（`approval.rs`）。
//!
//! PostgreSQL のセッション単位の advisory lock を使う。接続が切れると PostgreSQL が外す
//! ので、強制終了の後に手作業は要らない。pool の接続は返した後の扱いが分からないので、
//! 専用の接続で持つ。

use std::str::FromStr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use pelway_contract::store::PersistError;
use sqlx::postgres::PgConnectOptions;
use sqlx::{Connection, PgConnection};
use tokio::runtime::{Builder, Runtime};

use crate::chat::{failed, with_timeout};

/// lock の番号。マイグレーションと監査（[`crate::admin`]）の番号とは別にする。
const SERVER_LOCK_ID: i64 = 4_210_102;
/// 前のサーバーが終わった直後は、PostgreSQL が切断に気付くまで lock が残る。その間だけ待つ。
const RELEASE_GRACE: Duration = Duration::from_secs(2);
const RETRY_INTERVAL: Duration = Duration::from_millis(50);
/// 接続が生きているかを確かめる間隔。
const CHECK_INTERVAL: Duration = Duration::from_secs(1);

/// サーバーが動いている間持つ lock。捨てると外れる。
#[derive(Debug)]
pub struct ServerLock {
    runtime: Runtime,
    conn: PgConnection,
}

impl ServerLock {
    /// lock を取る。別のサーバーが持っていれば `None`。
    ///
    /// # Errors
    /// 接続先の形式が不正なとき、接続か問い合わせに失敗したとき。
    pub fn acquire(url: &str) -> Result<Option<Self>, PersistError> {
        let runtime = Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(failed)?;
        let options = PgConnectOptions::from_str(url).map_err(failed)?;
        let conn = runtime.block_on(async {
            let mut conn = with_timeout(PgConnection::connect_with(&options)).await?;
            let deadline = tokio::time::Instant::now() + RELEASE_GRACE;
            loop {
                let locked: bool = with_timeout(
                    sqlx::query_scalar("SELECT pg_try_advisory_lock($1)")
                        .bind(SERVER_LOCK_ID)
                        .fetch_one(&mut conn),
                )
                .await?;
                if locked {
                    return Ok(Some(conn));
                }
                if tokio::time::Instant::now() >= deadline {
                    return Ok(None);
                }
                tokio::time::sleep(RETRY_INTERVAL).await;
            }
        })?;
        Ok(conn.map(|conn| Self { runtime, conn }))
    }

    /// 接続が切れるまで待ち、その理由を返す。切れると lock も外れ、別のサーバーが起動
    /// できるので、呼び出し側はすぐに終了する。`release` が立ったら、接続が
    /// 生きていることを確かめ、lock を放して `None` を返す。
    #[must_use]
    pub fn wait_until_lost(mut self, release: &AtomicBool) -> Option<PersistError> {
        self.runtime.block_on(async {
            loop {
                tokio::time::sleep(CHECK_INTERVAL).await;
                if let Err(err) = with_timeout(self.conn.ping()).await {
                    return Some(err);
                }
                if release.load(Ordering::Relaxed) {
                    return None;
                }
            }
        })
    }
}
