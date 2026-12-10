#![cfg(feature = "serde")]

use pelway_contract::approval::{
    COMMENT_MAX_CHARS, CardComment, CommentBody, CommentBodyError, CommentError, parse_comment_body,
};
use pelway_contract::member::MemberKind;
use serde_json::json;

#[test]
fn comment_body_try_new_enforces_blank_and_length() {
    let valid = CommentBody::try_new("\n了解\n").unwrap();
    let valid_str: &str = valid.as_ref();
    assert_eq!(valid_str, "\n了解\n");

    for blank in ["", " ", "\n", " \n\t ", "\u{3000}"] {
        assert_eq!(
            CommentBody::try_new(blank),
            Err(CommentBodyError::PredicateViolated),
            "{blank:?}"
        );
    }

    let exact = "あ".repeat(COMMENT_MAX_CHARS);
    assert!(CommentBody::try_new(exact).is_ok());
    let over = "あ".repeat(COMMENT_MAX_CHARS + 1);
    assert_eq!(
        CommentBody::try_new(over),
        Err(CommentBodyError::LenCharMaxViolated)
    );
}

#[test]
fn parse_comment_body_maps_errors_to_the_contract_error() {
    assert_eq!(parse_comment_body(" \n "), Err(CommentError::EmptyBody));
    assert_eq!(
        parse_comment_body("あ".repeat(COMMENT_MAX_CHARS + 1)),
        Err(CommentError::TooLong {
            max_chars: COMMENT_MAX_CHARS
        })
    );
    assert_eq!(
        parse_comment_body(" ".repeat(COMMENT_MAX_CHARS + 1)),
        Err(CommentError::EmptyBody)
    );
    assert!(parse_comment_body("了解").is_ok());
}

#[test]
fn card_comment_body_stays_plain_string_on_wire_and_validates_on_read() {
    let comment = CardComment {
        comment_id: "cmt-1".into(),
        author_id: "m-1".into(),
        member_kind: MemberKind::Human,
        body: parse_comment_body("了解").unwrap(),
    };
    let value = serde_json::to_value(&comment).unwrap();
    assert_eq!(value["body"], json!("了解"));
    let round: CardComment = serde_json::from_value(value.clone()).unwrap();
    assert_eq!(round, comment);

    for invalid_body in [json!(" "), json!("あ".repeat(COMMENT_MAX_CHARS + 1))] {
        let mut invalid = value.clone();
        invalid["body"] = invalid_body;
        assert!(serde_json::from_value::<CardComment>(invalid).is_err());
    }
}
