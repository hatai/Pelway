//! 承認カードの保存（#1481）。契約層の [`CardPersistence`] を PostgreSQL で満たす。
//!
//! カードは 1 枚を 1 行とし、契約型の JSON のまま持つ。

use pelway_contract::approval::ApprovalCard;
use pelway_contract::ids::WorkspaceId;
use pelway_contract::ledger::CardPersistence;
use pelway_contract::store::PersistError;

use crate::begin_workspace_tx;
use crate::chat::{ChatDb, invalid};

impl CardPersistence for ChatDb {
    fn load(&self, workspace_id: &WorkspaceId) -> Result<Vec<ApprovalCard>, PersistError> {
        self.run(async {
            let mut tx = begin_workspace_tx(&self.pool, workspace_id).await?;
            let rows: Vec<String> = sqlx::query_scalar(
                "SELECT card::text FROM approval_cards WHERE workspace_id = $1 ORDER BY card_id",
            )
            .bind(workspace_id.as_str())
            .fetch_all(&mut *tx)
            .await?;
            tx.commit().await?;
            // serde_json のエラーの文には値が入りうるので、そのまま渡さない。
            rows.iter()
                .map(|row| serde_json::from_str(row).map_err(|_| invalid("card")))
                .collect()
        })
    }

    fn save(&self, card: &ApprovalCard) -> Result<(), PersistError> {
        self.run(async {
            let json = serde_json::to_string(card).map_err(|_| invalid("card"))?;
            let mut tx = begin_workspace_tx(&self.pool, &card.workspace_id).await?;
            sqlx::query(
                "INSERT INTO approval_cards (workspace_id, card_id, card) \
                 VALUES ($1, $2, $3::jsonb) \
                 ON CONFLICT (workspace_id, card_id) DO UPDATE SET card = EXCLUDED.card",
            )
            .bind(card.workspace_id.as_str())
            .bind(card.card_id.as_str())
            .bind(json)
            .execute(&mut *tx)
            .await?;
            tx.commit().await
        })
    }
}
