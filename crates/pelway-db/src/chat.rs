//! チャンネルと発言の保存（#549）。契約層の [`ChatPersistence`] を PostgreSQL で満たす。
//!
//! 読み書きは [`APP_ROLE`](crate::APP_ROLE) のプールと
//! [`begin_workspace_tx`] だけを通るので、RLS の適用を受ける。

use std::str::FromStr;
use std::sync::Arc;
use std::time::Duration;

use pelway_contract::ids::{ChannelId, ClientMsgId, MemberId, MessageId, WorkspaceId};
use pelway_contract::member::{ChannelMember, MemberKind};
use pelway_contract::message::Channel;
use pelway_contract::server_status::SafeModeReason;
use pelway_contract::store::{
    ChatPersistence, PersistError, PurposeId, SavedChat, StoredMessage, StoredWorkspace, TsMs,
};
use sqlx::migrate::Migrate;
use sqlx::postgres::PgConnectOptions;
use sqlx::{Connection, PgConnection, PgPool};
use tokio::runtime::{Builder, Runtime};

use crate::{MIGRATOR, app_pool_options, begin_workspace_tx};

/// 読み書き 1 回の上限。呼び出し側は保存部か台帳のロックを持ったまま待つ。
const OPERATION_TIMEOUT: Duration = Duration::from_secs(5);

/// 時刻の列（TIMESTAMPTZ）を、契約型の UNIX ミリ秒で読む式。
macro_rules! created_ms {
    () => {
        "(extract(epoch FROM created_at) * 1000)::bigint"
    };
}

/// チャンネルと発言の保存先。承認カードの保存先も兼ねる（[`crate::approval`]）。
///
/// 同期の口を満たすため、専用のランタイムの上で待つ。
/// 非同期タスクの中から直接呼ぶと panic する（`spawn_blocking` の中なら呼べる）。
#[derive(Debug, Clone)]
pub struct ChatDb {
    runtime: Arc<Runtime>,
    pub(crate) pool: PgPool,
}

/// データベースを開けなかった理由。
#[derive(Debug)]
pub enum OpenError {
    /// 接続先の形式が不正か、接続できない。起動し直せば直りうる。
    Unavailable(PersistError),
    /// 接続はできたが、このまま使うと壊しうる。呼び出し側は安全モードに入る（ADR 0024）。
    /// 2 つ目は運用者向けの詳しい理由で、応答には出さない。
    Unsafe(SafeModeReason, PersistError),
}

impl ChatDb {
    /// 接続し、未適用のマイグレーションを当てる。接続ユーザーは表の所有者で、
    /// `pelway_app` へ `SET ROLE` できること（開発ではスーパーユーザー）。
    /// データベースの方が新しいときは、何も書かずに断る。
    ///
    /// # Errors
    /// 接続先の形式が不正なとき、接続できないとき、版が新しすぎるとき、マイグレーションに
    /// 失敗したとき。
    pub fn connect(url: &str) -> Result<Self, OpenError> {
        let unavailable = OpenError::Unavailable;
        let migration = |err| OpenError::Unsafe(SafeModeReason::MigrationFailed, err);
        let runtime = Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|err| unavailable(failed(err)))?;
        let options = PgConnectOptions::from_str(url).map_err(|err| unavailable(failed(err)))?;
        let pool = runtime.block_on(async {
            let mut owner = with_timeout(PgConnection::connect_with(&options))
                .await
                .map_err(unavailable)?;
            // 別の移行が走っていれば、終わるのを待ってから版を比べる。`run` も同じ lock を取るが、
            // 同じ接続なので重ねて取れる。接続を閉じると外れる。
            owner.lock().await.map_err(|err| migration(failed(err)))?;
            // sqlx の `run` は、版を比べる前に移行の表を作ろうとする。先に読むだけで確かめる。
            let applied = with_timeout(latest_applied(&mut owner))
                .await
                .map_err(migration)?;
            let known = MIGRATOR.iter().map(|m| m.version).max();
            if applied > known {
                return Err(OpenError::Unsafe(
                    SafeModeReason::DbTooNew,
                    failed(format!(
                        "移行の版 {} は、このサーバーの知る最新の {} より新しい",
                        applied.unwrap_or_default(),
                        known.unwrap_or_default()
                    )),
                ));
            }
            MIGRATOR
                .run(&mut owner)
                .await
                .map_err(|err| migration(failed(err)))?;
            owner
                .close()
                .await
                .map_err(|err| unavailable(failed(err)))?;
            Ok(app_pool_options()
                .max_connections(2)
                .connect_lazy_with(options))
        })?;
        Ok(Self {
            runtime: Arc::new(runtime),
            pool,
        })
    }

    pub(crate) fn run<T>(
        &self,
        operation: impl Future<Output = sqlx::Result<T>>,
    ) -> Result<T, PersistError> {
        self.runtime.block_on(with_timeout(operation))
    }
}

impl ChatPersistence for ChatDb {
    fn load(&self, workspace_id: &WorkspaceId) -> Result<Option<SavedChat>, PersistError> {
        self.run(load(&self.pool, workspace_id))
    }

    fn save(&self, chat: &SavedChat) -> Result<(), PersistError> {
        // 添付の行（`message_attachments`）はまだ書けない（#1696）。発言だけを確定すると、読み直した
        // ときに添付が黙って消えるので断る。
        if chat.messages.iter().any(|m| !m.attachments.is_empty()) {
            return Err(failed("message attachments are not supported yet"));
        }
        self.run(save(&self.pool, chat))
    }
}

/// 適用済みの移行のうち最新の版。一度も移行していなければ `None`。
async fn latest_applied(conn: &mut PgConnection) -> sqlx::Result<Option<i64>> {
    let migrated: bool = sqlx::query_scalar("SELECT to_regclass('_sqlx_migrations') IS NOT NULL")
        .fetch_one(&mut *conn)
        .await?;
    if !migrated {
        return Ok(None);
    }
    sqlx::query_scalar("SELECT max(version) FROM _sqlx_migrations")
        .fetch_one(conn)
        .await
}

/// sqlx のエラーの表示には、値を含む DETAIL は入らない。
pub(crate) fn failed(err: impl std::fmt::Display) -> PersistError {
    PersistError(err.to_string())
}

pub(crate) async fn with_timeout<T>(
    operation: impl Future<Output = sqlx::Result<T>>,
) -> Result<T, PersistError> {
    tokio::time::timeout(OPERATION_TIMEOUT, operation)
        .await
        .map_err(|_| failed("timed out"))?
        .map_err(failed)
}

/// 契約型に写せない値。
pub(crate) fn invalid(column: &'static str) -> sqlx::Error {
    sqlx::Error::Decode(format!("{column} is missing or out of range").into())
}

fn to_u64(column: &'static str, value: i64) -> sqlx::Result<u64> {
    u64::try_from(value).map_err(|_| invalid(column))
}

fn to_i64(column: &'static str, value: u64) -> sqlx::Result<i64> {
    i64::try_from(value).map_err(|_| invalid(column))
}

fn member_kind(value: Option<&str>) -> sqlx::Result<MemberKind> {
    value
        .and_then(MemberKind::parse)
        .ok_or_else(|| invalid("member_kind"))
}

async fn load(pool: &PgPool, workspace_id: &WorkspaceId) -> sqlx::Result<Option<SavedChat>> {
    let mut tx = begin_workspace_tx(pool, workspace_id).await?;
    let id = workspace_id.as_str();
    let created: Option<i64> = sqlx::query_scalar(concat!(
        "SELECT ",
        created_ms!(),
        " FROM workspaces WHERE id = $1"
    ))
    .bind(id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some(created) = created else {
        return Ok(None);
    };

    let rows: Vec<(String, String)> = sqlx::query_as(
        "SELECT id, name FROM channels WHERE workspace_id = $1 ORDER BY created_at, id",
    )
    .bind(id)
    .fetch_all(&mut *tx)
    .await?;
    let mut channels: Vec<Channel> = rows
        .into_iter()
        .map(|(channel_id, name)| Channel {
            workspace_id: workspace_id.clone(),
            channel_id: ChannelId(channel_id),
            name,
            members: Vec::new(),
        })
        .collect();
    let rows: Vec<(String, String, String, String)> = sqlx::query_as(
        "SELECT channel_id, member_id, display_name, member_kind FROM channel_members \
         WHERE workspace_id = $1 ORDER BY channel_id, position",
    )
    .bind(id)
    .fetch_all(&mut *tx)
    .await?;
    for (channel_id, member_id, display_name, kind) in rows {
        let member = ChannelMember {
            member_id: MemberId(member_id),
            display_name,
            member_kind: member_kind(Some(&kind))?,
        };
        if let Some(channel) = channels
            .iter_mut()
            .find(|c| c.channel_id.as_str() == channel_id)
        {
            channel.members.push(member);
        }
    }

    // ID は 0 詰めの連番なので、長さ・文字列の順に並べると保存した順になる。
    let rows: Vec<MessageRow> = sqlx::query_as(concat!(
        "SELECT id, channel_id, seq, author, member_kind, purpose_id, body, thread_root, \
         client_msg_id, ",
        created_ms!(),
        " AS created_ms FROM messages WHERE workspace_id = $1 ORDER BY length(id), id"
    ))
    .bind(id)
    .fetch_all(&mut *tx)
    .await?;
    let messages = rows
        .into_iter()
        .map(|row| row.into_message(workspace_id))
        .collect::<sqlx::Result<_>>()?;
    tx.commit().await?;
    Ok(Some(SavedChat {
        workspace: StoredWorkspace {
            workspace_id: workspace_id.clone(),
            created_at: to_u64("created_at", created)?,
        },
        channels,
        messages,
    }))
}

#[derive(sqlx::FromRow)]
struct MessageRow {
    id: String,
    channel_id: String,
    seq: i64,
    author: String,
    member_kind: Option<String>,
    purpose_id: Option<String>,
    body: String,
    thread_root: Option<String>,
    client_msg_id: Option<String>,
    created_ms: i64,
}

impl MessageRow {
    fn into_message(self, workspace_id: &WorkspaceId) -> sqlx::Result<StoredMessage> {
        let purpose_id = self.purpose_id.as_deref().and_then(PurposeId::parse);
        Ok(StoredMessage {
            message_id: MessageId(self.id),
            workspace_id: workspace_id.clone(),
            channel_id: ChannelId(self.channel_id),
            seq: to_u64("seq", self.seq)?,
            author_id: MemberId(self.author),
            member_kind: member_kind(self.member_kind.as_deref())?,
            purpose_id: purpose_id.ok_or_else(|| invalid("purpose_id"))?,
            body: self.body,
            thread_root: self.thread_root.map(MessageId),
            client_msg_id: self.client_msg_id.map(ClientMsgId),
            attachments: vec![],
            created_at: to_u64("created_at", self.created_ms)?,
        })
    }
}

async fn save(pool: &PgPool, chat: &SavedChat) -> sqlx::Result<()> {
    let id = chat.workspace.workspace_id.as_str();
    let at = |ts: TsMs| to_i64("created_at", ts);
    let mut tx = begin_workspace_tx(pool, &chat.workspace.workspace_id).await?;
    sqlx::query(
        "INSERT INTO workspaces (id, name, created_at) \
         VALUES ($1, $1, 'epoch'::timestamptz + $2 * interval '1 millisecond') \
         ON CONFLICT (id) DO NOTHING",
    )
    .bind(id)
    .bind(at(chat.workspace.created_at)?)
    .execute(&mut *tx)
    .await?;
    for channel in &chat.channels {
        // now() は 1 つのトランザクションの中で同じ値になり、足した順が残らない。
        sqlx::query(
            "INSERT INTO channels (workspace_id, id, name, created_at) \
             VALUES ($1, $2, $3, clock_timestamp())",
        )
        .bind(channel.workspace_id.as_str())
        .bind(channel.channel_id.as_str())
        .bind(&channel.name)
        .execute(&mut *tx)
        .await?;
        for (position, member) in (0_i32..).zip(&channel.members) {
            sqlx::query(
                "INSERT INTO channel_members \
                 (workspace_id, channel_id, member_id, position, display_name, member_kind) \
                 VALUES ($1, $2, $3, $4, $5, $6)",
            )
            .bind(channel.workspace_id.as_str())
            .bind(channel.channel_id.as_str())
            .bind(member.member_id.as_str())
            .bind(position)
            .bind(&member.display_name)
            .bind(member.member_kind.as_str())
            .execute(&mut *tx)
            .await?;
        }
    }
    for message in &chat.messages {
        sqlx::query(
            "INSERT INTO messages \
             (workspace_id, channel_id, id, seq, author, member_kind, purpose_id, body, \
              thread_root, client_msg_id, created_at) \
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, \
                     'epoch'::timestamptz + $11 * interval '1 millisecond')",
        )
        .bind(message.workspace_id.as_str())
        .bind(message.channel_id.as_str())
        .bind(message.message_id.as_str())
        .bind(to_i64("seq", message.seq)?)
        .bind(message.author_id.as_str())
        .bind(message.member_kind.as_str())
        .bind(message.purpose_id.as_str())
        .bind(&message.body)
        .bind(message.thread_root.as_ref().map(MessageId::as_str))
        .bind(message.client_msg_id.as_ref().map(ClientMsgId::as_str))
        .bind(at(message.created_at)?)
        .execute(&mut *tx)
        .await?;
    }
    tx.commit().await
}
