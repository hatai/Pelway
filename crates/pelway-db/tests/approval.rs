//! #1481: 承認カードの保存と、会社をまたぐ読み書きの拒否。

mod common;

use common::TestDb;
use pelway_contract::approval::{
    ApprovalCard, ApproveRequest, ConfirmOutcomeRequest, ConfirmedResult, Decider,
    SaveCommentRequest, SendResult, SendRouteKind,
};
use pelway_contract::ids::{IdempotencyKey, WorkspaceId};
use pelway_contract::ledger::{ApprovalLedger, BeginApproval, CardPersistence, NewCard};
use pelway_contract::member::MemberKind;
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::store::{ChatPersistence, SavedChat, StoredWorkspace};
use pelway_contract::task::ActionKind;
use pelway_db::begin_workspace_tx;
use pelway_db::chat::ChatDb;
use tokio::runtime::Runtime;

const WS_A: &str = "ws_card_alpha";
const WS_B: &str = "ws_card_beta";

/// コメント・送信の記録・人の確定まで、欄がひととおり埋まったカード。
fn full_card(workspace: &str) -> ApprovalCard {
    let id = "card-1";
    let approver = "m-approver".into();
    let mut ledger = ApprovalLedger::new();
    let card = ledger
        .create_card(NewCard {
            workspace_id: workspace.into(),
            channel_id: "ch-1".into(),
            card_id: id.into(),
            payload: ActionPayload {
                action_kind: ActionKind::CustomerSend,
                recipient: "canary-to@example.invalid".to_owned(),
                body: format!("{workspace} canary-body\n2 行目 'quote' \"二重\" \\ 😀"),
                attachments: vec!["sha256:att-1".to_owned()],
                account: "acct-1".to_owned(),
                scope: vec!["mail:send".to_owned()],
                reference_version: Some("ref-1".to_owned()),
                integration_version: None,
                subject: Some("canary-subject".to_owned()),
            },
            requester: "m-requester".into(),
            decider: Decider::Member("m-approver".into()),
            deadline: Some(1_798_182_133_457),
        })
        .expect("new card");
    let approve = ApproveRequest {
        card_id: id.into(),
        card_version: card.card_version,
        snapshot_hash: card.snapshot_hash.clone(),
        send_route: pelway_contract::approval::SendRouteKind::Simulated,
        idempotency_key: IdempotencyKey::new("db-card-key-000001").expect("key"),
    };
    let comment = SaveCommentRequest {
        card_id: id.into(),
        body: "1 行目\n2 行目".to_owned(),
    };
    ledger
        .save_comment("m-approver".into(), MemberKind::Human, comment)
        .expect("comment");
    let Ok(BeginApproval::Reserved(ticket)) = ledger.begin_approve(&approve, &approver) else {
        panic!("予約できるはず");
    };
    let started = ledger
        .start_send(ticket, "op-1".into(), SendRouteKind::Live, 100)
        .expect("start");
    let result = SendResult::Unknown {
        reason: "no_response".to_owned(),
    };
    let unknown = ledger.finish_send(started, result).expect("finish");
    let confirm = ConfirmOutcomeRequest {
        card_id: id.into(),
        card_version: unknown.card_version,
        result: ConfirmedResult::NotSent,
        basis: "受信者に確かめた".to_owned(),
    };
    ledger
        .confirm_outcome(confirm, &approver, MemberKind::Human, 200)
        .expect("confirm");
    ledger.card(&id.into()).expect("card").clone()
}

/// PostgreSQL があるときだけ、2 つの会社を登録して `test` を動かす。
fn with_db(test: impl FnOnce(&Runtime, &TestDb, ChatDb)) {
    let runtime = Runtime::new().expect("ランタイムを作れる");
    let Some(db) = runtime.block_on(TestDb::new()) else {
        eprintln!("skip: PELWAY_DATABASE_URL が未設定（PostgreSQL が必要）");
        return;
    };
    let chat_db = ChatDb::connect(&db.url()).expect("接続できる");
    for id in [WS_A, WS_B] {
        let workspace = StoredWorkspace {
            workspace_id: id.into(),
            created_at: 1,
        };
        ChatPersistence::save(
            &chat_db,
            &SavedChat {
                workspace,
                channels: vec![],
                messages: vec![],
            },
        )
        .expect("会社を登録できる");
    }
    test(&runtime, &db, chat_db);
    runtime.block_on(db.dispose());
}

fn load(db: &ChatDb, workspace: &str) -> Vec<ApprovalCard> {
    CardPersistence::load(db, &WorkspaceId::from(workspace)).expect("読める")
}

#[test]
fn saved_card_is_loaded_unchanged_and_replaced_by_the_next_save() {
    with_db(|_, db, chat_db| {
        let (mut a, b) = (full_card(WS_A), full_card(WS_B));
        CardPersistence::save(&chat_db, &a).expect("保存できる");
        assert!(load(&chat_db, WS_B).is_empty());
        CardPersistence::save(&chat_db, &b).expect("保存できる");
        a.card_version += 1;
        a.payload.body = "直した本文".to_owned();
        // 未送信に確定した後の、送り直し。
        let mut again = a.send_attempts[0].clone();
        again.operation_id = "op-2".into();
        a.send_attempts.push(again);
        CardPersistence::save(&chat_db, &a).expect("置き換えられる");
        drop(chat_db);

        let reopened = ChatDb::connect(&db.url()).expect("接続し直せる");
        assert_eq!(load(&reopened, WS_A), [a]);
        assert_eq!(load(&reopened, WS_B), [b]);
    });
}

/// 送り先の種類を記録する前に保存されたカードも、分からないものとして読める。
#[test]
fn attempt_saved_without_a_route_is_loaded_as_unknown() {
    let mut card = full_card(WS_A);
    let mut saved = serde_json::to_value(&card).expect("JSON にできる");
    let attempt = saved["send_attempts"][0]
        .as_object_mut()
        .expect("送信の記録");
    assert_eq!(attempt.remove("route"), Some("live".into()));
    card.send_attempts[0].route = None;
    assert_eq!(
        serde_json::from_value::<ApprovalCard>(saved).expect("読める"),
        card
    );
}

/// 絞り込みを書かない SQL でも、別の会社のカードは読めず、書けない。
#[test]
fn rls_blocks_other_workspaces_cards() {
    with_db(|runtime, db, chat_db| {
        CardPersistence::save(&chat_db, &full_card(WS_A)).expect("保存できる");
        runtime.block_on(async {
            let count = || sqlx::query_scalar::<_, i64>("SELECT count(*) FROM approval_cards");
            let mut tx = begin_workspace_tx(&db.app, &WorkspaceId::from(WS_B))
                .await
                .expect("トランザクションを開ける");
            assert_eq!(count().fetch_one(&mut *tx).await.unwrap(), 0);
            let err = sqlx::query("INSERT INTO approval_cards VALUES ($1, 'card-x', '{}')")
                .bind(WS_A)
                .execute(&mut *tx)
                .await
                .expect_err("別の会社へは書けない");
            assert!(err.to_string().contains("row-level security"), "{err}");
            drop(tx);
            let err = count()
                .fetch_one(&db.app)
                .await
                .expect_err("会社を設定しないと読めない");
            assert!(err.to_string().contains("app.workspace_id"), "{err}");
            assert_eq!(count().fetch_one(&db.owner).await.unwrap(), 1);
        });
    });
}

#[test]
fn errors_do_not_show_card_contents() {
    with_db(|runtime, db, chat_db| {
        // NUL は JSONB に入らないので、保存が失敗する。
        let mut card = full_card(WS_A);
        card.payload.body.push('\0');
        let save = CardPersistence::save(&chat_db, &card).expect_err("保存できない");
        // 契約型に写せない行は、読み込みが失敗する。
        runtime.block_on(async {
            sqlx::query("INSERT INTO approval_cards VALUES ($1, 'card-x', $2::jsonb)")
                .bind(WS_A)
                .bind(r#"{"canary-key": "canary-value"}"#)
                .execute(&db.owner)
                .await
                .expect("所有者は書ける");
        });
        let load = CardPersistence::load(&chat_db, &WS_A.into()).expect_err("読めない");
        for err in [save, load] {
            assert!(!err.to_string().contains("canary"), "{err}");
        }
    });
}
