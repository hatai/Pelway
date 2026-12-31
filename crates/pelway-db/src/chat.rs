//! チャンネルと発言の保存（#549）。契約層の [`ChatPersistence`] を PostgreSQL で満たす。
//!
//! 添付の内部の行は契約型の [`SavedChat`] に載らない。書くときは、発言を確定する前に行を作り
//! 終えている保存層（[`AttachmentVault`]）から取り、読んだときは保存層へ戻す。
//!
//! 読み書きは [`APP_ROLE`](crate::APP_ROLE) のプールと
//! [`begin_workspace_tx`]・[`begin_workspace_snapshot`] だけを通るので、RLS の適用を受ける。

use std::collections::HashMap;
use std::str::FromStr;
use std::sync::Arc;
use std::time::Duration;

use pelway_at_rest::publish::{AttachmentRow, InspectResult, OriginKind};
use pelway_at_rest::vault::{AttachmentVault, Encryption};
use pelway_contract::ids::{
    AttachmentId, ChannelId, ClientMsgId, MemberId, MessageId, WorkspaceId,
};
use pelway_contract::member::{ChannelMember, MemberKind};
use pelway_contract::message::{Channel, ChannelVisibility};
use pelway_contract::server_status::SafeModeReason;
use pelway_contract::store::{
    AttachmentRef, ChatPersistence, PersistError, PurposeId, SavedChat, StoredMessage,
    StoredWorkspace, TsMs,
};
use sqlx::migrate::Migrate;
use sqlx::postgres::PgConnectOptions;
use sqlx::{Connection, PgConnection, PgPool};
use tokio::runtime::{Builder, Runtime};

use crate::{MIGRATOR, app_pool_options, begin_workspace_snapshot, begin_workspace_tx};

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
    attachments: Option<Arc<AttachmentVault>>,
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
            attachments: None,
        })
    }

    /// 添付の保存層を付ける。[`DataStore::attach_attachment_storage`] に渡すものと同じ `vault` を
    /// 渡す。付けるまでは、添付の付いた発言を断る。
    ///
    /// [`DataStore::attach_attachment_storage`]: pelway_contract::store::DataStore::attach_attachment_storage
    #[must_use]
    pub fn with_attachments(mut self, vault: Arc<AttachmentVault>) -> Self {
        self.attachments = Some(vault);
        self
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
        let Some((chat, rows)) = self.run(load(&self.pool, workspace_id))? else {
            return Ok(None);
        };
        if let Some(vault) = &self.attachments {
            vault.restore(rows);
        }
        Ok(Some(chat))
    }

    fn save(&self, chat: &SavedChat) -> Result<(), PersistError> {
        let rows = self.attachment_rows(chat)?;
        self.run(save(&self.pool, chat, &rows))
    }
}

impl ChatDb {
    /// `chat` の添付の行を、発言の中での位置と組にして返す。1 つでも行が無ければ断る。発言だけを
    /// 確定すると、読み直したときに添付が黙って消えるため。
    fn attachment_rows(&self, chat: &SavedChat) -> Result<Vec<(i32, AttachmentRow)>, PersistError> {
        let mut rows = Vec::new();
        for message in &chat.messages {
            for (position, saved) in (0_i32..).zip(&message.attachments) {
                let vault = self.attachments.as_ref();
                let row = vault.and_then(|v| v.row(&message.workspace_id, &saved.attachment_id));
                let row = row.ok_or_else(|| failed("message attachment has no row to save"))?;
                rows.push((position, row));
            }
        }
        Ok(rows)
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

async fn load(
    pool: &PgPool,
    workspace_id: &WorkspaceId,
) -> sqlx::Result<Option<(SavedChat, Vec<AttachmentRow>)>> {
    // 前の書き込みの確定が途中で終わっても、添付の無い発言に見えないよう、同じ時点から読む。
    let mut tx = begin_workspace_snapshot(pool, workspace_id).await?;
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

    let rows: Vec<(String, String, String, String)> = sqlx::query_as(
        "SELECT id, name, visibility, description FROM channels WHERE workspace_id = $1 \
         ORDER BY created_at, id",
    )
    .bind(id)
    .fetch_all(&mut *tx)
    .await?;
    let mut channels: Vec<Channel> = rows
        .into_iter()
        .map(|(channel_id, name, visibility, description)| {
            Ok(Channel {
                workspace_id: workspace_id.clone(),
                channel_id: ChannelId(channel_id),
                name,
                visibility: ChannelVisibility::parse(&visibility)
                    .ok_or_else(|| invalid("visibility"))?,
                description,
                members: Vec::new(),
            })
        })
        .collect::<sqlx::Result<_>>()?;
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

    let attachments: Vec<AttachmentColumns> = sqlx::query_as(concat!(
        "SELECT attachment_id, message_id, name, content_hash, storage_key, mime, size, \
         encryption, origin_kind, origin_ref, inspect_result, ",
        created_ms!(),
        " AS created_ms FROM message_attachments WHERE workspace_id = $1 \
         ORDER BY message_id, position, attachment_id"
    ))
    .bind(id)
    .fetch_all(&mut *tx)
    .await?;
    let attachments = attachments
        .into_iter()
        .map(|row| row.into_row(workspace_id))
        .collect::<sqlx::Result<Vec<_>>>()?;
    let mut refs: HashMap<&str, Vec<AttachmentRef>> = HashMap::new();
    for row in &attachments {
        let message = refs.entry(row.message_id.as_str()).or_default();
        message.push(row.to_ref());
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
        .map(|row| {
            let attachments = refs.remove(row.id.as_str()).unwrap_or_default();
            row.into_message(workspace_id, attachments)
        })
        .collect::<sqlx::Result<_>>()?;
    tx.commit().await?;
    let chat = SavedChat {
        workspace: StoredWorkspace {
            workspace_id: workspace_id.clone(),
            created_at: to_u64("created_at", created)?,
        },
        channels,
        messages,
    };
    Ok(Some((chat, attachments)))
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
    fn into_message(
        self,
        workspace_id: &WorkspaceId,
        attachments: Vec<AttachmentRef>,
    ) -> sqlx::Result<StoredMessage> {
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
            attachments,
            created_at: to_u64("created_at", self.created_ms)?,
        })
    }
}

#[derive(sqlx::FromRow)]
struct AttachmentColumns {
    attachment_id: String,
    message_id: String,
    name: String,
    content_hash: String,
    storage_key: String,
    mime: String,
    size: i64,
    encryption: String,
    origin_kind: String,
    origin_ref: Option<String>,
    inspect_result: String,
    created_ms: i64,
}

impl AttachmentColumns {
    fn into_row(self, workspace_id: &WorkspaceId) -> sqlx::Result<AttachmentRow> {
        Ok(AttachmentRow {
            attachment_id: AttachmentId(self.attachment_id),
            workspace_id: workspace_id.clone(),
            message_id: MessageId(self.message_id),
            name: self.name,
            content_hash: self.content_hash,
            storage_key: self.storage_key,
            mime: self.mime,
            size: to_u64("size", self.size)?,
            encryption: Encryption::parse(&self.encryption).ok_or_else(|| invalid("encryption"))?,
            origin_kind: OriginKind::parse(&self.origin_kind)
                .ok_or_else(|| invalid("origin_kind"))?,
            origin_ref: self.origin_ref.map(AttachmentId),
            inspect_result: InspectResult::parse(self.inspect_result),
            created_at: to_u64("created_at", self.created_ms)?,
        })
    }
}

async fn save(
    pool: &PgPool,
    chat: &SavedChat,
    attachments: &[(i32, AttachmentRow)],
) -> sqlx::Result<()> {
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
            "INSERT INTO channels (workspace_id, id, name, visibility, description, created_at) \
             VALUES ($1, $2, $3, $4, $5, clock_timestamp())",
        )
        .bind(channel.workspace_id.as_str())
        .bind(channel.channel_id.as_str())
        .bind(&channel.name)
        .bind(channel.visibility.as_str())
        .bind(&channel.description)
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
    // 転送した添付は先に保存した添付を指すので、発言の順のまま足す。
    for (position, row) in attachments {
        sqlx::query(
            "INSERT INTO message_attachments \
             (workspace_id, attachment_id, message_id, position, name, content_hash, storage_key, \
              mime, size, encryption, origin_kind, origin_ref, inspect_result, created_at) \
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, \
                     'epoch'::timestamptz + $14 * interval '1 millisecond')",
        )
        .bind(row.workspace_id.as_str())
        .bind(row.attachment_id.as_str())
        .bind(row.message_id.as_str())
        .bind(position)
        .bind(&row.name)
        .bind(&row.content_hash)
        .bind(&row.storage_key)
        .bind(&row.mime)
        .bind(to_i64("size", row.size)?)
        .bind(row.encryption.as_str())
        .bind(row.origin_kind.as_str())
        .bind(row.origin_ref.as_ref().map(AttachmentId::as_str))
        .bind(row.inspect_result.as_str())
        .bind(at(row.created_at)?)
        .execute(&mut *tx)
        .await?;
    }
    tx.commit().await
}
