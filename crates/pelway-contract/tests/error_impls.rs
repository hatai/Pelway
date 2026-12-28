use pelway_contract::approval::{ApproveError, CommentError, CreateCardError, ReviseSnapshotError};
use pelway_contract::assignee::AssigneeError;
use pelway_contract::decision::{CreateDecisionError, DecisionError};
use pelway_contract::handoff::HandoffError;
use pelway_contract::ids::InvalidIdempotencyKey;
use pelway_contract::snapshot::SubjectError;
use pelway_contract::store::StoreError;

fn assert_std_error<T: std::error::Error>() {}

#[test]
fn domain_errors_implement_std_error() {
    assert_std_error::<ApproveError>();
    assert_std_error::<CreateCardError>();
    assert_std_error::<ReviseSnapshotError>();
    assert_std_error::<SubjectError>();
    assert_std_error::<CommentError>();
    assert_std_error::<DecisionError>();
    assert_std_error::<CreateDecisionError>();
    assert_std_error::<HandoffError>();
    assert_std_error::<AssigneeError>();
    assert_std_error::<StoreError>();
    assert_std_error::<InvalidIdempotencyKey>();
}

#[test]
fn existing_display_messages_are_preserved() {
    assert_eq!(StoreError::NotFound.to_string(), "target record not found");
    assert_eq!(
        StoreError::InvalidReference { column: "scope" }.to_string(),
        "column scope is not a synthetic reference form"
    );
    assert_eq!(
        StoreError::Conflict.to_string(),
        "conflicting repost for the same client_msg_id"
    );
    assert_eq!(
        InvalidIdempotencyKey.to_string(),
        "idempotency_key must be 16-128 chars of [A-Za-z0-9_-]"
    );
}

#[test]
fn api_error_display_messages_are_available() {
    assert_eq!(
        ApproveError::VersionConflict { current_version: 3 }.to_string(),
        "approval card version conflict (current version: 3)"
    );
    assert_eq!(
        CreateCardError::DuplicateCardId.to_string(),
        "approval card already exists"
    );
    assert_eq!(
        CommentError::TooLong { max_chars: 4000 }.to_string(),
        "comment body exceeds 4000 characters"
    );
    assert_eq!(
        DecisionError::UnknownOption {
            option_id: "c".into()
        }
        .to_string(),
        "unknown decision option c"
    );
    assert_eq!(
        CreateDecisionError::TooFewOptions { options: 1 }.to_string(),
        "decision needs at least 2 options (got 1)"
    );
    assert_eq!(
        HandoffError::NotCurrentDecider {
            current: "m-1".into()
        }
        .to_string(),
        "handoff requester is not the current decider (current: m-1)"
    );
}
