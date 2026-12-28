//! 発言を読める人の判定（#460）。規則の正本は `docs/technical.md`「添付の保存（提案）」の
//! 「読める人の規則」。

use super::{DataStore, StoreError, StoredMessage};
use crate::ids::{ChannelId, MemberId};

impl DataStore {
    /// `member_id` が `message` をいま読めるか。チャンネルのメンバーで、許可された履歴の範囲に
    /// あるときだけ読める。
    #[must_use]
    pub fn can_read(&self, member_id: &MemberId, message: &StoredMessage) -> bool {
        let key = (message.channel_id.clone(), member_id.clone());
        let first_seq = self.history_starts.get(&key).copied().unwrap_or_default();
        message.seq >= first_seq
            && self.channel(&message.channel_id).is_some_and(|channel| {
                channel.workspace_id == message.workspace_id
                    && channel.members.iter().any(|m| &m.member_id == member_id)
            })
    }

    /// guest など、途中からの履歴だけを許すメンバーの範囲を決める。`first_seq` より前の発言は
    /// 読めなくなる。
    ///
    /// # Errors
    /// チャンネルのメンバーでないとき [`StoreError::NotFound`]。範囲を書ける保存先がまだ無いので、
    /// 保存先を付けているとき [`StoreError::Unavailable`]（再起動で範囲が消え、全部読めてしまう）。
    pub fn limit_history(
        &mut self,
        channel_id: &ChannelId,
        member_id: &MemberId,
        first_seq: u64,
    ) -> Result<(), StoreError> {
        self.member_position(channel_id, member_id)?;
        let key = (channel_id.clone(), member_id.clone());
        self.history_starts.insert(key, first_seq);
        Ok(())
    }

    /// メンバーをチャンネルから外す。
    ///
    /// # Errors
    /// チャンネルのメンバーでないとき [`StoreError::NotFound`]。メンバーを消せる保存先がまだ無いので、
    /// 保存先を付けているとき [`StoreError::Unavailable`]（再起動でメンバーに戻ってしまう）。
    pub fn remove_member(
        &mut self,
        channel_id: &ChannelId,
        member_id: &MemberId,
    ) -> Result<(), StoreError> {
        let (channel, member) = self.member_position(channel_id, member_id)?;
        self.channels[channel].members.remove(member);
        Ok(())
    }

    /// メモリだけで変えてよいメンバーの、`channels` と `members` での位置。
    fn member_position(
        &self,
        channel_id: &ChannelId,
        member_id: &MemberId,
    ) -> Result<(usize, usize), StoreError> {
        if self.persistence.is_some() {
            return Err(StoreError::Unavailable);
        }
        let mut channels = self.channels.iter();
        let channel = channels.position(|c| &c.channel_id == channel_id);
        let channel = channel.ok_or(StoreError::NotFound)?;
        let mut members = self.channels[channel].members.iter();
        let member = members.position(|m| &m.member_id == member_id);
        Ok((channel, member.ok_or(StoreError::NotFound)?))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::store::{
        ChatPersistence, DEMO_CHANNEL_ID, DEMO_WORKSPACE_ID, PersistError, SavedChat,
    };

    #[derive(Debug)]
    struct Discard;

    impl ChatPersistence for Discard {
        fn load(&self, _: &crate::ids::WorkspaceId) -> Result<Option<SavedChat>, PersistError> {
            Ok(None)
        }
        fn save(&self, _: &SavedChat) -> Result<(), PersistError> {
            Ok(())
        }
    }

    fn readable(store: &DataStore, member: &str) -> Vec<u64> {
        let messages = store.channel_messages(&DEMO_CHANNEL_ID.into());
        let readable = messages
            .iter()
            .filter(|m| store.can_read(&member.into(), m));
        readable.map(|m| m.seq).collect()
    }

    #[test]
    fn reading_follows_current_membership_and_history_range() {
        let mut store = DataStore::new_demo_seeded(1_000);
        let (channel, tanaka) = (ChannelId::from(DEMO_CHANNEL_ID), MemberId::from("m-tanaka"));
        let all: Vec<u64> = (1..=store.channel_messages(&channel).len() as u64).collect();
        assert_eq!(readable(&store, "m-tanaka"), all);
        assert_eq!(readable(&store, "m-unknown"), [0; 0]);
        store.limit_history(&channel, &tanaka, 2).expect("limit");
        assert_eq!(readable(&store, "m-tanaka"), all[1..]);
        assert_eq!(readable(&store, "m-sato"), all, "他の人は変わらない");
        store.remove_member(&channel, &tanaka).expect("remove");
        assert_eq!(readable(&store, "m-tanaka"), [0; 0]);
        assert_eq!(readable(&store, "m-sato"), all);

        let mut foreign = store.channel_messages(&channel)[0].clone();
        foreign.workspace_id = "ws-other".into();
        assert!(!store.can_read(&"m-sato".into(), &foreign));
        let id = &foreign.message_id;
        let found = store.message(&DEMO_WORKSPACE_ID.into(), id);
        assert_eq!(found.map(|m| m.seq), Some(1));
        assert!(store.message(&foreign.workspace_id, id).is_none());
    }

    #[test]
    fn unknown_members_and_unsavable_changes_are_refused() {
        let mut store = DataStore::new_demo_seeded(1_000);
        let (channel, sato) = (ChannelId::from(DEMO_CHANNEL_ID), MemberId::from("m-sato"));
        let before = readable(&store, "m-sato");
        for (channel, member) in [("ch-absent", "m-sato"), (DEMO_CHANNEL_ID, "m-unknown")] {
            let (channel, member) = (channel.into(), member.into());
            let missing = Err(StoreError::NotFound);
            assert_eq!(store.remove_member(&channel, &member), missing);
            assert_eq!(store.limit_history(&channel, &member, 2), missing);
        }
        store.attach_persistence(Box::new(Discard)).expect("attach");
        let refused = Err(StoreError::Unavailable);
        assert_eq!(store.remove_member(&channel, &sato), refused);
        assert_eq!(store.limit_history(&channel, &sato, 2), refused);
        assert_eq!(
            store.channels(&DEMO_WORKSPACE_ID.into())[0].members.len(),
            4
        );
        assert_eq!(readable(&store, "m-sato"), before);
    }
}
