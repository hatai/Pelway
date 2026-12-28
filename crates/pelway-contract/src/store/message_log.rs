//! 保存順の発言と、その索引。
//!
//! 投稿と一覧取得は、サーバー全体で 1 つのロックの中で走る。発言が増えるほどロックが
//! 長くならないように、チャンネルと `client_msg_id` からの検索は全件を読まない。

use std::collections::HashMap;

use super::StoredMessage;
use crate::ids::{ChannelId, ClientMsgId, MemberId, MessageId, WorkspaceId};

/// 発言は足すか、workspace ごと置き換えるかだけにする（索引の位置がずれないように）。
#[derive(Debug, Default)]
pub(super) struct MessageLog {
    messages: Vec<StoredMessage>,
    /// チャンネルの発言の `seq` と `messages` での位置。保存順。
    by_channel: HashMap<ChannelId, Vec<(u64, usize)>>,
    /// `client_msg_id` が付いた発言の、`messages` での位置。保存順。
    by_client_msg_id: HashMap<ClientMsgId, Vec<usize>>,
    /// 発言の `messages` での位置。
    by_id: HashMap<(WorkspaceId, MessageId), usize>,
}

impl MessageLog {
    pub(super) fn iter(&self) -> impl Iterator<Item = &StoredMessage> {
        self.messages.iter()
    }

    pub(super) fn push(&mut self, message: StoredMessage) {
        let position = self.messages.len();
        self.by_channel
            .entry(message.channel_id.clone())
            .or_default()
            .push((message.seq, position));
        if let Some(id) = &message.client_msg_id {
            self.by_client_msg_id
                .entry(id.clone())
                .or_default()
                .push(position);
        }
        let id = (message.workspace_id.clone(), message.message_id.clone());
        self.by_id.insert(id, position);
        self.messages.push(message);
    }

    /// `workspace_id` の発言を `messages` に置き換える。
    pub(super) fn replace_workspace(
        &mut self,
        workspace_id: &WorkspaceId,
        messages: Vec<StoredMessage>,
    ) {
        let kept = std::mem::take(self).messages.into_iter();
        for message in kept
            .filter(|m| &m.workspace_id != workspace_id)
            .chain(messages)
        {
            self.push(message);
        }
    }

    /// チャンネルの発言のうち、`seq` が `wanted` に合うもの（保存順）。
    pub(super) fn in_channel(
        &self,
        channel_id: &ChannelId,
        wanted: impl Fn(u64) -> bool,
    ) -> impl DoubleEndedIterator<Item = &StoredMessage> {
        self.by_channel
            .get(channel_id)
            .into_iter()
            .flatten()
            .filter(move |(seq, _)| wanted(*seq))
            .map(|&(_, position)| &self.messages[position])
    }

    pub(super) fn get(&self, workspace_id: &WorkspaceId, id: &MessageId) -> Option<&StoredMessage> {
        let position = self.by_id.get(&(workspace_id.clone(), id.clone()))?;
        Some(&self.messages[*position])
    }

    /// 同じ投稿者が同じ `client_msg_id` で送った、最初の発言。
    pub(super) fn sent_as(
        &self,
        workspace_id: &WorkspaceId,
        author_id: &MemberId,
        client_msg_id: &ClientMsgId,
    ) -> Option<&StoredMessage> {
        self.by_client_msg_id
            .get(client_msg_id)?
            .iter()
            .map(|&position| &self.messages[position])
            .find(|m| &m.workspace_id == workspace_id && &m.author_id == author_id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::member::MemberKind;
    use crate::store::PurposeId;

    fn message(workspace: &str, channel: &str, seq: u64) -> StoredMessage {
        StoredMessage {
            message_id: MessageId(format!("{channel}-{seq}")),
            workspace_id: workspace.into(),
            channel_id: channel.into(),
            seq,
            author_id: "m-1".into(),
            member_kind: MemberKind::Human,
            purpose_id: PurposeId::P01,
            body: "合成の発言".to_owned(),
            thread_root: None,
            client_msg_id: Some(ClientMsgId::from(format!("cm-{seq}").as_str())),
            attachments: vec![],
            created_at: 1,
        }
    }

    // 片方の workspace を置き換えると、残した発言の位置がずれる。索引が前の位置を指したままだと、
    // ほかの workspace の発言が一覧や再送の応答に出る。
    #[test]
    fn replacing_a_workspace_keeps_every_lookup_on_the_right_message() {
        let mut log = MessageLog::default();
        for seq in 1..=3 {
            log.push(message("ws-a", "ch-a", seq));
            log.push(message("ws-b", "ch-b", seq));
        }
        log.replace_workspace(&"ws-a".into(), vec![message("ws-a", "ch-a", 1)]);

        let seqs = |channel: &str| -> Vec<(String, u64)> {
            log.in_channel(&channel.into(), |seq| seq != 2)
                .map(|m| (m.channel_id.as_str().to_owned(), m.seq))
                .collect()
        };
        assert_eq!(seqs("ch-a"), [("ch-a".to_owned(), 1)]);
        assert_eq!(
            seqs("ch-b"),
            [("ch-b".to_owned(), 1), ("ch-b".to_owned(), 3)]
        );
        let sent = |workspace: &str, id: &str| {
            log.sent_as(&workspace.into(), &"m-1".into(), &id.into())
                .map(|m| m.message_id.as_str().to_owned())
        };
        assert_eq!(sent("ws-b", "cm-3").as_deref(), Some("ch-b-3"));
        assert_eq!(sent("ws-a", "cm-1").as_deref(), Some("ch-a-1"));
        assert_eq!(sent("ws-a", "cm-3"), None);
        let by_id = |workspace: &str, id: &str| {
            log.get(&workspace.into(), &MessageId(id.to_owned()))
                .map(|m| (m.channel_id.as_str().to_owned(), m.seq))
        };
        assert_eq!(by_id("ws-b", "ch-b-3"), Some(("ch-b".to_owned(), 3)));
        assert_eq!(by_id("ws-a", "ch-a-3"), None);
        assert_eq!(by_id("ws-a", "ch-b-3"), None);
    }
}
