//! 会話と発言を読める人の判定（#460・#1935）。添付の規則の正本は `docs/technical.md`
//! 「添付の保存（提案）」の「読める人の規則」。

use super::{DataStore, StoreError, StoredMessage};
use crate::ids::{ChannelId, MemberId, WorkspaceId};
use crate::member::MemberKind;
use crate::message::{Channel, ChannelListing, ChannelSummary, ChannelVisibility};

impl DataStore {
    /// `member_id` がこの会話を読み書きできるなら、そのチャンネル。チャンネルを指定する操作は、
    /// すべてここを通す。無いチャンネルと、参加していないチャンネルは区別しない。
    #[must_use]
    pub fn readable_channel(
        &self,
        member_id: &MemberId,
        channel_id: &ChannelId,
    ) -> Option<&Channel> {
        self.channel(channel_id)
            .filter(|channel| is_member(channel, member_id))
    }

    /// `member_id` が `message` をいま読めるか。チャンネルのメンバーで、許可された履歴の範囲に
    /// あるときだけ読める。
    #[must_use]
    pub fn can_read(&self, member_id: &MemberId, message: &StoredMessage) -> bool {
        self.readable_channel(member_id, &message.channel_id)
            .is_some_and(|channel| channel.workspace_id == message.workspace_id)
            && message.seq >= self.first_readable_seq(member_id, &message.channel_id)
    }

    /// チャンネルの発言のうち、`member_id` がいま読めるもの。範囲と順は
    /// [`channel_messages_between`](Self::channel_messages_between) と同じ。会話を読めなければ
    /// `None`。
    pub fn readable_messages(
        &self,
        member_id: &MemberId,
        channel_id: &ChannelId,
        after_seq: Option<u64>,
        before_seq: Option<u64>,
    ) -> Option<impl Iterator<Item = &StoredMessage>> {
        self.readable_channel(member_id, channel_id)?;
        let first_seq = self.first_readable_seq(member_id, channel_id);
        let messages = self.channel_messages_between(channel_id, after_seq, before_seq);
        Some(messages.filter(move |message| message.seq >= first_seq))
    }

    fn first_readable_seq(&self, member_id: &MemberId, channel_id: &ChannelId) -> u64 {
        let key = (channel_id.clone(), member_id.clone());
        self.history_starts.get(&key).copied().unwrap_or_default()
    }

    /// `member_id` に見せる会社のチャンネル。参加しているものは全部、参加していない公開
    /// チャンネルは要約だけ。
    #[must_use]
    pub fn listed_channels(
        &self,
        member_id: &MemberId,
        workspace_id: &WorkspaceId,
    ) -> Vec<ChannelListing> {
        let channels = self.channels(workspace_id).into_iter();
        channels
            .filter_map(|channel| self.listing(member_id, channel))
            .collect()
    }

    /// `member_id` に見せるチャンネル 1 件。見せないときは、無いチャンネルと同じ `None`。
    #[must_use]
    pub fn listed_channel(
        &self,
        member_id: &MemberId,
        channel_id: &ChannelId,
    ) -> Option<ChannelListing> {
        self.listing(member_id, self.channel(channel_id)?)
    }

    fn listing(&self, member_id: &MemberId, channel: &Channel) -> Option<ChannelListing> {
        if is_member(channel, member_id) {
            return Some(ChannelListing::Joined(channel.clone()));
        }
        let visible = channel.visibility == ChannelVisibility::Public
            && self.is_company_member(member_id, &channel.workspace_id);
        visible.then(|| {
            ChannelListing::NotJoined(ChannelSummary {
                workspace_id: channel.workspace_id.clone(),
                channel_id: channel.channel_id.clone(),
                name: channel.name.clone(),
                description: channel.description.clone(),
                member_count: channel.members.len(),
            })
        })
    }

    /// 会社のメンバーの名簿はまだ無いので、その会社のどれかのチャンネルに参加している人と
    /// AI Bot をメンバーとみなす。外部の主体は含めない。
    fn is_company_member(&self, member_id: &MemberId, workspace_id: &WorkspaceId) -> bool {
        self.channels(workspace_id).into_iter().any(|channel| {
            channel.members.iter().any(|member| {
                &member.member_id == member_id
                    && matches!(member.member_kind, MemberKind::Human | MemberKind::Bot)
            })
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

fn is_member(channel: &Channel, member_id: &MemberId) -> bool {
    channel.members.iter().any(|m| &m.member_id == member_id)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::member::ChannelMember;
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
        let seqs: Vec<u64> = readable.map(|m| m.seq).collect();
        let (member, channel) = (member.into(), DEMO_CHANNEL_ID.into());
        let listed = store.readable_messages(&member, &channel, None, None);
        let listed = listed.into_iter().flatten().map(|m| m.seq);
        assert_eq!(listed.collect::<Vec<_>>(), seqs, "一覧も同じ判定");
        seqs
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

    fn add(
        store: &mut DataStore,
        workspace: &str,
        id: &str,
        visibility: ChannelVisibility,
        member: (&str, MemberKind),
    ) {
        let channel = Channel {
            workspace_id: workspace.into(),
            channel_id: id.into(),
            name: id.to_owned(),
            visibility,
            description: format!("{id} の説明"),
            members: vec![ChannelMember {
                member_id: member.0.into(),
                display_name: member.0.to_owned(),
                member_kind: member.1,
            }],
        };
        store.add_channel(channel).expect("add");
    }

    #[test]
    fn listing_shows_joined_channels_and_public_summaries_only_inside_the_company() {
        use ChannelVisibility::{Private, Public};
        let mut store = DataStore::new();
        add(
            &mut store,
            "ws-a",
            "open",
            Public,
            ("m-a", MemberKind::Human),
        );
        add(
            &mut store,
            "ws-a",
            "closed",
            Private,
            ("m-b", MemberKind::Bot),
        );
        let agent = ("m-agent", MemberKind::ExternalAgent);
        add(&mut store, "ws-a", "shared", Private, agent);
        add(
            &mut store,
            "ws-b",
            "foreign",
            Public,
            ("m-c", MemberKind::Human),
        );
        let listed = |member: &str| -> Vec<(String, bool)> {
            let listed = store.listed_channels(&member.into(), &"ws-a".into());
            let entries = listed.into_iter().map(|entry| match entry {
                ChannelListing::Joined(channel) => (channel.channel_id.0, true),
                ChannelListing::NotJoined(summary) => (summary.channel_id.0, false),
            });
            entries.collect()
        };
        assert_eq!(listed("m-a"), [("open".to_owned(), true)]);
        let expected = [("open".to_owned(), false), ("closed".to_owned(), true)];
        assert_eq!(listed("m-b"), expected);
        assert_eq!(
            listed("m-agent"),
            [("shared".to_owned(), true)],
            "外部の主体"
        );
        assert_eq!(listed("m-c"), [], "別の会社の人");
        assert_eq!(listed("m-nobody"), []);

        let one =
            |member: &str, channel: &str| store.listed_channel(&member.into(), &channel.into());
        let summary = ChannelSummary {
            workspace_id: "ws-a".into(),
            channel_id: "open".into(),
            name: "open".to_owned(),
            description: "open の説明".to_owned(),
            member_count: 1,
        };
        assert_eq!(one("m-b", "open"), Some(ChannelListing::NotJoined(summary)));
        for (member, channel) in [("m-a", "closed"), ("m-c", "open"), ("m-a", "absent")] {
            assert_eq!(one(member, channel), None, "{member} {channel}");
        }
        let readable = |member: &str| {
            store
                .readable_channel(&member.into(), &"open".into())
                .is_some()
        };
        assert!(readable("m-a"));
        assert!(!readable("m-b"), "公開でも、参加するまで発言は読めない");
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
