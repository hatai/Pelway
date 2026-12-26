//! 承認カードを、プロセスの外の保存先へ書き通す口（#1481）。
//!
//! 送信の記録と人の確定はカードの中にあるので、一緒に残る。書き込みは保存先で確定して
//! からメモリへ反映する。1 つの保存先に書くサーバーは 1 プロセスだけとする
//! （デモ用サーバーは `pelway_db::server_lock` で 2 つ目の起動を断る）。
//!
//! カードは毎回まるごと書くので、確定したか分からない書き込みは、同じカードの次の書き込みが
//! 上書きする。ただし、送信の開始が確定していたときは、保存先が次の書き込みを断る
//! （[`CardPersistence::save`]）。そのカードは起動し直すまで変えられず、起動し直すと
//! 結果不明になる。

use super::ApprovalLedger;
use crate::approval::{ApprovalCard, SendResult};
use crate::ids::WorkspaceId;
use crate::store::PersistError;
use crate::task::TaskState;

/// 送信の途中でプロセスが止まったときの、結果不明の理由。
const INTERRUPTED: &str = "interrupted";

/// 承認カードの保存先。
pub trait CardPersistence: std::fmt::Debug + Send {
    /// workspace の全カードを読む。
    ///
    /// # Errors
    /// 保存先から読めないとき。
    fn load(&self, workspace_id: &WorkspaceId) -> Result<Vec<ApprovalCard>, PersistError>;

    /// カードを足すか、同じ ID のカードを置き換える。保存済みのカードに、`card` が知らない
    /// 送信の記録（`operation_id`）があれば、置き換えずに `Err` にする。ほかのサーバーが
    /// 始めた送信を消すと、同じカードを 2 回送れるため。
    /// `Err` は「確定したか分からない」場合も含む。
    ///
    /// # Errors
    /// 保存の確定を確かめられないとき。
    fn save(&self, card: &ApprovalCard) -> Result<(), PersistError>;
}

impl ApprovalLedger {
    /// 保存先を付け、`workspaces` のカードを読み込む。起動時に、カードを作る前に呼ぶ。
    ///
    /// # Errors
    /// 保存先から読めないとき（保存先は付かず、カードも変わらない）。
    pub fn attach_persistence(
        &mut self,
        persistence: Box<dyn CardPersistence>,
        workspaces: &[WorkspaceId],
    ) -> Result<(), PersistError> {
        let mut loaded = Vec::new();
        for workspace_id in workspaces {
            loaded.extend(persistence.load(workspace_id)?);
        }
        for card in loaded.into_iter().map(recover) {
            // 採番は、保存済みの ID のうち最も大きい番号の続きから始める。
            for comment in &card.comments {
                self.next_comment = self
                    .next_comment
                    .max(number(comment.comment_id.as_str(), "cmt-"));
            }
            if let Some(id) = &card.simulated_send_id {
                self.next_send = self.next_send.max(number(id.as_str(), "sim-"));
            }
            self.cards.insert(card.card_id.clone(), card);
        }
        self.persistence = Some(persistence);
        Ok(())
    }

    /// カードを保存先で確定させてから、メモリのカードを置き換える。
    pub(super) fn commit(&mut self, card: ApprovalCard) -> Result<&ApprovalCard, PersistError> {
        if let Some(persistence) = &self.persistence {
            persistence.save(&card).inspect_err(|err| {
                tracing::error!(error = %err, "承認カードの保存先を使えない");
            })?;
        }
        let entry = self.cards.entry(card.card_id.clone());
        Ok(entry.insert_entry(card).into_mut())
    }
}

/// 送信中のまま保存されたカードを、人が続きを決められる状態に直す。
fn recover(mut card: ApprovalCard) -> ApprovalCard {
    if card.state != TaskState::Sending {
        return card;
    }
    match card.send_attempts.last_mut() {
        // 開始の記録があり、結果が無い。提供元へ要求を出したかもしれない。
        Some(attempt) if attempt.result.is_none() => {
            attempt.result = Some(SendResult::Unknown {
                reason: INTERRUPTED.to_owned(),
            });
            card.state = TaskState::OutcomeUnknown;
            card.card_version += 1;
        }
        // 予約だけの間に、引き継ぎで保存された。開始の保存より前なので、要求は出ていない。
        _ => card.state = TaskState::AwaitingSendApproval,
    }
    card
}

fn number(id: &str, prefix: &str) -> u64 {
    id.strip_prefix(prefix)
        .and_then(|n| n.parse().ok())
        .unwrap_or(0)
}
