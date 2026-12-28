//! ワイヤ形式（JSON）の契約テスト。`serde` 機能が必要。
#![cfg(feature = "serde")]

use pelway_contract::approval::{
    ApprovalCard, ApprovalPolicy, ApproveError, ApproveRequest, ApproverRole, COMMENT_MAX_CHARS,
    CommentError, CommentSaved, Decider, comment_len, validate_comment,
};
use pelway_contract::ids::MemberId;
use pelway_contract::ledger::{ApprovalLedger, NewCard};
use pelway_contract::member::{ChannelMember, MemberKind};
use pelway_contract::server_status::{LlmMode, SafeModeReason, ServerStatus};
use pelway_contract::snapshot::ActionPayload;
use pelway_contract::task::{ActionKind, TaskState};

#[test]
fn member_kind_is_required() {
    let missing = r#"{"member_id":"m1","display_name":"合成ユーザー"}"#;
    assert!(serde_json::from_str::<ChannelMember>(missing).is_err());

    let ok = r#"{"member_id":"m1","display_name":"合成Bot","member_kind":"bot"}"#;
    let member: ChannelMember = serde_json::from_str(ok).unwrap();
    assert_eq!(member.member_kind, MemberKind::Bot);
}

// 仕様 04 §2 の actors.kind は 4 値。すべて受け付け、同じ値に往復する。
// as_str / parse（ヘッダー等の素の文字列との変換）も serde のワイヤ値と同じ対応。
#[test]
fn member_kind_accepts_all_four_spec_kinds_and_round_trips() {
    for (wire, kind) in [
        ("human", MemberKind::Human),
        ("bot", MemberKind::Bot),
        ("external_agent", MemberKind::ExternalAgent),
        ("external_tool", MemberKind::ExternalTool),
    ] {
        let json = format!(r#"{{"member_id":"m1","display_name":"x","member_kind":"{wire}"}}"#);
        let member: ChannelMember =
            serde_json::from_str(&json).unwrap_or_else(|e| panic!("{wire}: {e}"));
        assert_eq!(member.member_kind, kind, "{wire}");
        assert_eq!(
            serde_json::to_string(&member.member_kind).unwrap(),
            format!(r#""{wire}""#),
            "{wire}"
        );
        assert_eq!(kind.as_str(), wire, "{wire}");
        assert_eq!(MemberKind::parse(wire), Some(kind), "{wire}");
    }
    // parse は未知の値（旧・デモの `ai`・空・大文字）を拒否する。
    for bad in ["ai", "", "Human"] {
        assert_eq!(MemberKind::parse(bad), None, "{bad}");
    }
}

#[test]
fn unknown_member_kind_is_rejected() {
    // `ai` は仕様 04 §2 の 4 値に無いため拒否する（旧・デモの 2 値）。
    for bad in ["robot", "ai", "Human", "external"] {
        let json = format!(r#"{{"member_id":"m1","display_name":"x","member_kind":"{bad}"}}"#);
        assert!(
            serde_json::from_str::<ChannelMember>(&json).is_err(),
            "{bad}"
        );
    }
}

#[test]
fn approve_request_requires_every_field() {
    let full = r#"{"card_id":"c1","card_version":1,"snapshot_hash":"sha256:s","send_route":"live","idempotency_key":"3f1c2a9e-7b4d-4e21"}"#;
    assert!(serde_json::from_str::<ApproveRequest>(full).is_ok());
    for missing in [
        r#"{"card_version":1,"snapshot_hash":"sha256:s","send_route":"live","idempotency_key":"3f1c2a9e-7b4d-4e21"}"#,
        r#"{"card_id":"c1","snapshot_hash":"sha256:s","send_route":"live","idempotency_key":"3f1c2a9e-7b4d-4e21"}"#,
        r#"{"card_id":"c1","card_version":1,"send_route":"live","idempotency_key":"3f1c2a9e-7b4d-4e21"}"#,
        r#"{"card_id":"c1","card_version":1,"snapshot_hash":"sha256:s","send_route":"live"}"#,
        r#"{"card_id":"c1","card_version":1,"snapshot_hash":"sha256:s","idempotency_key":"3f1c2a9e-7b4d-4e21"}"#,
    ] {
        assert!(
            serde_json::from_str::<ApproveRequest>(missing).is_err(),
            "{missing}"
        );
    }
}

#[test]
fn approve_request_rejects_unknown_fields() {
    let extra = r#"{"card_id":"c1","card_version":1,"snapshot_hash":"sha256:s","send_route":"live","idempotency_key":"3f1c2a9e-7b4d-4e21","via":"enter"}"#;
    assert!(serde_json::from_str::<ApproveRequest>(extra).is_err());
}

#[test]
fn approve_request_rejects_malformed_idempotency_key() {
    let bad = r#"{"card_id":"c1","card_version":1,"snapshot_hash":"sha256:s","send_route":"live","idempotency_key":"short"}"#;
    assert!(serde_json::from_str::<ApproveRequest>(bad).is_err());
}

#[test]
fn comment_saved_carries_snapshot_hash_and_version() {
    let saved = CommentSaved {
        card_id: "c1".into(),
        comment_id: "cmt-00000001".into(),
        card_version: 1,
        snapshot_hash: "sha256:abc".to_owned(),
        state: TaskState::AwaitingSendApproval,
    };
    let json = serde_json::to_string(&saved).unwrap();
    assert_eq!(
        json,
        r#"{"card_id":"c1","comment_id":"cmt-00000001","card_version":1,"snapshot_hash":"sha256:abc","state":"awaiting_send_approval"}"#
    );
    let missing_hash = r#"{"card_id":"c1","comment_id":"cmt-00000001","card_version":1,"state":"awaiting_send_approval"}"#;
    assert!(serde_json::from_str::<CommentSaved>(missing_hash).is_err());
}

#[test]
fn task_state_wire_names_match_spec() {
    assert_eq!(
        serde_json::to_string(&TaskState::SentAwaitingReply).unwrap(),
        r#""sent_awaiting_reply""#
    );
    assert_eq!(
        serde_json::to_string(&TaskState::AwaitingSendApproval).unwrap(),
        r#""awaiting_send_approval""#
    );
}

#[test]
fn approve_error_is_tagged_by_code() {
    let json =
        serde_json::to_string(&ApproveError::VersionConflict { current_version: 3 }).unwrap();
    assert_eq!(json, r#"{"code":"version_conflict","current_version":3}"#);
    assert_eq!(
        serde_json::to_string(&ApproveError::ApprovalInProgress).unwrap(),
        r#"{"code":"approval_in_progress"}"#
    );
    assert_eq!(
        serde_json::to_string(&ApproveError::IdempotencyKeyReused).unwrap(),
        r#"{"code":"idempotency_key_reused"}"#
    );
}

#[test]
fn comment_error_not_awaiting_approval_is_tagged_with_state() {
    let json = serde_json::to_string(&CommentError::NotAwaitingApproval {
        state: TaskState::Sending,
    })
    .unwrap();
    assert_eq!(
        json,
        r#"{"code":"not_awaiting_approval","state":"sending"}"#
    );
    let round: CommentError = serde_json::from_str(&json).unwrap();
    assert_eq!(
        round,
        CommentError::NotAwaitingApproval {
            state: TaskState::Sending
        }
    );
}

#[test]
fn comment_limit_is_importable_and_counts_code_points() {
    // クライアントが取り込む公開の定数と関数。
    assert_eq!(COMMENT_MAX_CHARS, 4000);
    assert_eq!(comment_len("\u{1F600}あe\u{0301}"), 4);
    assert_eq!(
        validate_comment(&"あ".repeat(COMMENT_MAX_CHARS + 1)),
        Err(CommentError::TooLong { max_chars: 4000 })
    );
    let json = serde_json::to_string(&CommentError::TooLong { max_chars: 4000 }).unwrap();
    assert_eq!(json, r#"{"code":"too_long","max_chars":4000}"#);
}

// #86: 承認者の指定（カード作成時のみ使う Decider。指名した1人・役割）と
// 承認の設定のワイヤ形式。カード自体の decider は作成時に解決した MemberId。
#[test]
fn decider_wire_shape_member_and_role() {
    let member = Decider::Member(MemberId::from("m-1"));
    let json = serde_json::to_string(&member).unwrap();
    assert_eq!(json, r#"{"member":"m-1"}"#);
    assert_eq!(
        serde_json::from_str::<Decider>(&json).unwrap(),
        member,
        "指名した1人は往復する"
    );

    let role = Decider::Role(ApproverRole::Representative);
    let json = serde_json::to_string(&role).unwrap();
    assert_eq!(json, r#"{"role":"representative"}"#);
    assert_eq!(
        serde_json::from_str::<Decider>(&json).unwrap(),
        role,
        "役割（代表）は往復する"
    );

    // 未知の役割・未知の形は拒否（未知タグ・両方指定・空）。
    for bad in [
        r#"{"role":"owner"}"#,
        r#"{"member":"m-1","role":"representative"}"#,
        r#"{}"#,
    ] {
        assert!(
            serde_json::from_str::<Decider>(bad).is_err(),
            "{bad} は拒否する"
        );
    }
}

// #86: not_decider エラーのタグ（403）。
#[test]
fn not_decider_error_is_tagged_by_code() {
    let json = serde_json::to_string(&ApproveError::NotDecider).unwrap();
    assert_eq!(json, r#"{"code":"not_decider"}"#);
    assert_eq!(
        serde_json::from_str::<ApproveError>(&json).unwrap(),
        ApproveError::NotDecider
    );
    assert_eq!(ApproveError::NotDecider.http_status(), 403);
}

// #86: 承認の設定（ワークスペース）。allow_requester_as_decider は必須、
// representative の欠落は `None` と同じ扱い、未知フィールドは拒否。
#[test]
fn approval_policy_wire_shape_and_defaults() {
    let json = serde_json::to_string(&ApprovalPolicy::default()).unwrap();
    assert_eq!(
        json,
        r#"{"allow_requester_as_decider":true,"representative":null}"#
    );
    assert_eq!(
        serde_json::from_str::<ApprovalPolicy>(&json).unwrap(),
        ApprovalPolicy::default()
    );
    let with_rep = serde_json::to_string(&ApprovalPolicy {
        allow_requester_as_decider: false,
        representative: Some(MemberId::from("m-rep")),
    })
    .unwrap();
    assert_eq!(
        with_rep,
        r#"{"allow_requester_as_decider":false,"representative":"m-rep"}"#
    );
    let no_rep: ApprovalPolicy =
        serde_json::from_str(r#"{"allow_requester_as_decider":true}"#).unwrap();
    assert_eq!(no_rep.representative, None);
    for bad in [
        r#"{"representative":null}"#,
        r#"{"allow_requester_as_decider":true,"representative":null,"extra":1}"#,
    ] {
        assert!(
            serde_json::from_str::<ApprovalPolicy>(bad).is_err(),
            "{bad} は拒否する"
        );
    }
}

// #1435: 承認カードの JSON に件名が出て、読み戻しても落ちない。
#[test]
fn approval_card_json_includes_the_subject() {
    let mut ledger = ApprovalLedger::new();
    let card = ledger
        .create_card(NewCard {
            workspace_id: "ws-1".into(),
            channel_id: "ch-1".into(),
            card_id: "card-1".into(),
            payload: ActionPayload {
                action_kind: ActionKind::CustomerSend,
                recipient: "customer@example.invalid".to_owned(),
                body: "合成データの本文".to_owned(),
                attachments: Vec::new(),
                account: "acct-1".to_owned(),
                scope: Vec::new(),
                reference_version: None,
                integration_version: None,
                subject: Some("合成データの件名".to_owned()),
            },
            requester: "m-requester".into(),
            decider: Decider::Member("m-decider".into()),
            deadline: None,
        })
        .unwrap();
    let json = serde_json::to_value(card).unwrap();
    assert_eq!(json["payload"]["subject"], "合成データの件名");
    assert_eq!(serde_json::from_value::<ApprovalCard>(json).unwrap(), *card);
}

// #790: 安全モードの応答は、理由の語のほかに欄を持たない。as_str も同じ語になる。
#[test]
fn server_status_carries_only_the_reason_word() {
    for (reason, word) in [
        (SafeModeReason::DbTooNew, "db_too_new"),
        (SafeModeReason::MigrationFailed, "migration_failed"),
        (SafeModeReason::LoadFailed, "load_failed"),
    ] {
        assert_eq!(reason.as_str(), word);
        assert_eq!(
            serde_json::to_string(&ServerStatus::SafeMode { reason }).unwrap(),
            format!(r#"{{"status":"safe_mode","reason":"{word}"}}"#)
        );
    }
    for (llm, word) in [
        (Some(LlmMode::Script), r#""script""#),
        (Some(LlmMode::Live), r#""live""#),
        (None, "null"),
    ] {
        assert_eq!(
            serde_json::to_string(&ServerStatus::Ready { llm }).unwrap(),
            format!(r#"{{"status":"ready","llm":{word}}}"#)
        );
        if let Some(mode) = llm {
            assert_eq!(format!(r#""{}""#, mode.as_str()), word);
        }
    }
}
