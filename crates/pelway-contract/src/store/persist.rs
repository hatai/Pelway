//! チャンネルと発言を、プロセスの外の保存先へ書き通す口（#549）。
//!
//! 読み取りは [`DataStore`] のメモリから返し、書き込みは保存先で確定してから
//! メモリへ反映する。保存先を付けないときの [`DataStore`] はメモリだけで動く。
//! 1 つの保存先に書くサーバーは 1 プロセスだけとする（別のプロセスが書いた行は、
//! 次に書き込みが失敗して読み直すまで見えない）。

use super::{DataStore, StorageMedium, StoreError, StoredMessage, StoredWorkspace};
use crate::ids::WorkspaceId;
use crate::message::Channel;

/// 1 つの workspace のチャンネルと発言。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SavedChat {
    pub workspace: StoredWorkspace,
    pub channels: Vec<Channel>,
    /// 保存した順。
    pub messages: Vec<StoredMessage>,
}

/// 保存先の失敗。保存する値（本文、宛先、`client_msg_id` など）を入れないこと（ログに出る）。
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("persistence failed: {0}")]
pub struct PersistError(pub String);

/// チャンネルと発言の保存先。
pub trait ChatPersistence: std::fmt::Debug + Send {
    /// workspace の保存内容を読む。workspace がまだ無ければ `None`。
    ///
    /// # Errors
    /// 保存先から読めないとき。
    fn load(&self, workspace_id: &WorkspaceId) -> Result<Option<SavedChat>, PersistError>;

    /// `chat` の行をすべて足すか、1 行も足さない。workspace は既にあってよい。
    /// `Err` は「確定したか分からない」場合も含む。
    ///
    /// # Errors
    /// 保存の確定を確かめられないとき。
    fn save(&self, chat: &SavedChat) -> Result<(), PersistError>;
}

impl DataStore {
    /// 保存先を付ける。保存先に登録済みの workspace は、その内容でこの保存部の
    /// チャンネルと発言を置き換える。まだ無い workspace は、いまの内容を保存する。
    /// 根拠記録などチャンネルと発言以外は、メモリだけのまま変わらない。
    ///
    /// # Errors
    /// 保存先の読み書きに失敗したとき（保存先は付かない）。
    pub fn attach_persistence(
        &mut self,
        persistence: Box<dyn ChatPersistence>,
    ) -> Result<(), PersistError> {
        for workspace in self.workspaces.clone() {
            if let Some(saved) = persistence.load(&workspace.workspace_id)? {
                self.replace_chat(saved);
            } else {
                let id = &workspace.workspace_id;
                persistence.save(&SavedChat {
                    channels: self.channels(id).into_iter().cloned().collect(),
                    messages: self.messages(id).into_iter().cloned().collect(),
                    workspace,
                })?;
            }
        }
        for name in ["workspaces", "channels", "messages"] {
            self.registry.set_medium(name, StorageMedium::Database);
        }
        self.persistence = Some(persistence);
        Ok(())
    }

    /// 行を保存先で確定させる。保存先が無ければ何もしない。失敗したら、確定したか
    /// 分からない行を取りこぼさないよう、次の書き込みの前に読み直す印を付ける。
    pub(super) fn persist(
        &mut self,
        workspace_id: &WorkspaceId,
        channels: Vec<Channel>,
        messages: Vec<StoredMessage>,
    ) -> Result<(), StoreError> {
        let Some(persistence) = &self.persistence else {
            return Ok(());
        };
        // 未登録の workspace の行は、読み直しの対象にならず見えなくなるので保存しない。
        let workspace = self
            .workspaces
            .iter()
            .find(|w| &w.workspace_id == workspace_id)
            .cloned()
            .ok_or(StoreError::NotFound)?;
        let result = persistence.save(&SavedChat {
            workspace,
            channels,
            messages,
        });
        result.map_err(|err| {
            self.reload_before_write = true;
            unavailable(&err)
        })
    }

    /// 前の書き込みが失敗していたら、メモリを保存先の内容にそろえる。
    pub(super) fn reload_after_failure(&mut self) -> Result<(), StoreError> {
        if !self.reload_before_write {
            return Ok(());
        }
        let Some(persistence) = &self.persistence else {
            return Ok(());
        };
        let saved = self
            .workspaces
            .iter()
            .map(|w| persistence.load(&w.workspace_id))
            .collect::<Result<Vec<_>, _>>()
            .map_err(|err| unavailable(&err))?;
        for chat in saved.into_iter().flatten() {
            self.settle_attachments(&chat);
            self.replace_chat(chat);
        }
        self.reload_before_write = false;
        Ok(())
    }

    fn replace_chat(&mut self, chat: SavedChat) {
        let id = chat.workspace.workspace_id.clone();
        self.workspaces.retain(|w| w.workspace_id != id);
        self.channels.retain(|c| c.workspace_id != id);
        // 採番は、読み込んだ ID のうち最も大きい番号の続きから始める。
        self.next_message = chat
            .messages
            .iter()
            .filter_map(|m| m.message_id.as_str().strip_prefix("msg-")?.parse().ok())
            .fold(self.next_message, u64::max);
        self.workspaces.push(chat.workspace);
        self.channels.extend(chat.channels);
        self.messages.replace_workspace(&id, chat.messages);
    }
}

fn unavailable(err: &PersistError) -> StoreError {
    tracing::error!(error = %err, "チャンネルと発言の保存先を使えない");
    StoreError::Unavailable
}

#[cfg(test)]
mod tests {
    use std::sync::{Arc, Mutex};

    use super::*;
    use crate::ids::{ChannelId, ClientMsgId, MemberId};
    use crate::member::MemberKind;
    use crate::message::ChannelVisibility;
    use crate::store::{DEMO_CHANNEL_ID, DEMO_WORKSPACE_ID, NewMessage, PurposeId};

    /// 次の `save` の壊れ方。
    #[derive(Debug, Clone, Copy, PartialEq)]
    enum Fault {
        None,
        /// 行を書かずに失敗する。
        Lost,
        /// 行は確定したが、応答が失われて失敗に見える。
        CommittedButUnknown,
        /// `load` だけが失敗し続ける。
        Unreadable,
    }

    #[derive(Debug, Clone)]
    struct Fake(Arc<Mutex<(Option<SavedChat>, Fault)>>);

    impl Fake {
        fn new() -> Self {
            Self(Arc::new(Mutex::new((None, Fault::None))))
        }
        fn fail_with(&self, fault: Fault) {
            self.0.lock().unwrap().1 = fault;
        }
        fn saved(&self) -> SavedChat {
            self.0.lock().unwrap().0.clone().expect("保存済み")
        }
    }

    impl ChatPersistence for Fake {
        fn load(&self, _: &WorkspaceId) -> Result<Option<SavedChat>, PersistError> {
            let state = self.0.lock().unwrap();
            if state.1 == Fault::Unreadable {
                return Err(PersistError("fault".to_owned()));
            }
            Ok(state.0.clone())
        }
        fn save(&self, chat: &SavedChat) -> Result<(), PersistError> {
            let mut state = self.0.lock().unwrap();
            let fault = std::mem::replace(&mut state.1, Fault::None);
            if fault != Fault::Lost {
                if let Some(saved) = &mut state.0 {
                    saved.channels.extend(chat.channels.clone());
                    saved.messages.extend(chat.messages.clone());
                } else {
                    state.0 = Some(chat.clone());
                }
            }
            match fault {
                Fault::None => Ok(()),
                _ => Err(PersistError("fault".to_owned())),
            }
        }
    }

    fn store_on(fake: &Fake) -> DataStore {
        let mut store = DataStore::new_demo_seeded(1_000);
        store
            .attach_persistence(Box::new(fake.clone()))
            .expect("保存先を付けられる");
        store
    }

    fn post(store: &mut DataStore, key: &str) -> Result<StoredMessage, StoreError> {
        store.post_message(
            NewMessage {
                workspace_id: WorkspaceId::from(DEMO_WORKSPACE_ID),
                channel_id: ChannelId::from(DEMO_CHANNEL_ID),
                author_id: MemberId::from("m-tanaka"),
                member_kind: MemberKind::Human,
                purpose_id: PurposeId::P01,
                body: "合成の投稿".to_owned(),
                thread_root: None,
                client_msg_id: Some(ClientMsgId::from(key)),
                attachments: vec![],
            },
            2_000,
        )
    }

    fn messages(store: &DataStore) -> Vec<StoredMessage> {
        let id = WorkspaceId::from(DEMO_WORKSPACE_ID);
        store.messages(&id).into_iter().cloned().collect()
    }

    #[test]
    fn reopened_store_continues_from_saved_chat() {
        let fake = Fake::new();
        let mut first = store_on(&fake);
        let posted = post(&mut first, "cm-1").expect("保存できる");

        let mut second = store_on(&fake);
        assert_eq!(messages(&second), messages(&first), "seed は二重に入らない");
        assert_eq!(post(&mut second, "cm-1"), Ok(posted.clone()), "再送は冪等");
        let next = post(&mut second, "cm-2").expect("保存できる");
        assert_eq!(next.seq, posted.seq + 1);
        assert_ne!(next.message_id, posted.message_id);
        assert_eq!(fake.saved().messages, messages(&second));
    }

    #[test]
    fn failed_save_is_not_visible_and_next_post_succeeds() {
        let fake = Fake::new();
        let mut store = store_on(&fake);
        let before = messages(&store);
        fake.fail_with(Fault::Lost);
        assert_eq!(post(&mut store, "cm-1"), Err(StoreError::Unavailable));
        assert_eq!(messages(&store), before, "確定していない投稿は見えない");

        post(&mut store, "cm-1").expect("送り直せる");
        assert_eq!(messages(&store).len(), before.len() + 1);
    }

    #[test]
    fn retry_after_unknown_commit_returns_the_saved_message() {
        let fake = Fake::new();
        let mut store = store_on(&fake);
        fake.fail_with(Fault::CommittedButUnknown);
        assert_eq!(post(&mut store, "cm-1"), Err(StoreError::Unavailable));

        let retried = post(&mut store, "cm-1").expect("送り直せる");
        let saved = fake.saved().messages;
        assert_eq!(saved.last(), Some(&retried));
        assert_eq!(saved, messages(&store), "二重に保存されない");
    }

    #[test]
    fn failed_reload_is_retried_before_the_next_write() {
        let fake = Fake::new();
        let mut store = store_on(&fake);
        fake.fail_with(Fault::CommittedButUnknown);
        assert_eq!(post(&mut store, "cm-1"), Err(StoreError::Unavailable));
        fake.fail_with(Fault::Unreadable);
        assert_eq!(post(&mut store, "cm-1"), Err(StoreError::Unavailable));

        fake.fail_with(Fault::None);
        post(&mut store, "cm-1").expect("送り直せる");
        assert_eq!(fake.saved().messages, messages(&store));
    }

    #[test]
    fn failed_attach_leaves_the_store_in_memory() {
        for fault in [Fault::Unreadable, Fault::Lost] {
            let fake = Fake::new();
            fake.fail_with(fault);
            let mut store = DataStore::new_demo_seeded(1_000);
            store
                .attach_persistence(Box::new(fake.clone()))
                .expect_err("保存先を使えない");
            assert!(
                store
                    .registered_locations()
                    .iter()
                    .all(|l| l.medium == StorageMedium::Memory)
            );
            post(&mut store, "cm-1").expect("メモリには投稿できる");
            assert_eq!(fake.0.lock().unwrap().0, None, "{fault:?}");
        }
    }

    #[test]
    fn unregistered_workspace_is_not_saved() {
        let fake = Fake::new();
        let mut store = store_on(&fake);
        let before = fake.saved();
        let added = store.add_channel(Channel {
            workspace_id: WorkspaceId::from("ws-unregistered"),
            channel_id: ChannelId::from("ch-x"),
            name: "x".to_owned(),
            visibility: ChannelVisibility::Private,
            description: String::new(),
            members: vec![],
        });
        assert_eq!(added, Err(StoreError::NotFound));
        assert_eq!(fake.saved(), before);
    }

    #[test]
    fn channel_added_later_is_saved_and_registry_names_the_medium() {
        let fake = Fake::new();
        let mut store = store_on(&fake);
        let channel = Channel {
            workspace_id: WorkspaceId::from(DEMO_WORKSPACE_ID),
            channel_id: ChannelId::from("ch-added"),
            name: "後から足した".to_owned(),
            visibility: ChannelVisibility::Private,
            description: String::new(),
            members: vec![],
        };
        store.add_channel(channel.clone()).expect("保存できる");
        assert_eq!(fake.saved().channels.last(), Some(&channel));

        let in_db: Vec<_> = store
            .registered_locations()
            .iter()
            .filter(|l| l.medium == StorageMedium::Database)
            .map(|l| l.name.as_str())
            .collect();
        assert_eq!(in_db, ["workspaces", "channels", "messages"]);
    }
}
