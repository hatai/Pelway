//! `snapshot_hash` の計算。
//!
//! 承認者が承認する対象は、正規化した操作の中身 [`ActionPayload`]（操作の種類・
//! 宛先・件名・本文・添付・使うアカウント・範囲・参照版・integration 版。03 §5 の
//! 固定 payload）。カードのコメントは承認の対象外（#87）: コメントを保存しても
//! `snapshot_hash` は変わらず、保存済みの承認条件が無効にならない。
//!
//! 形式：`"sha256:" + 小文字 16 進 64 桁`。入力は曖昧さが出ないよう、各フィールドを
//! 8 バイトのビッグエンディアン長さ付きで連結する。同じ意味の操作は
//! [`ActionPayload::normalized`] で同じバイト列になり、同じ hash になる。

use sha2::{Digest, Sha256};

use crate::task::ActionKind;

const DOMAIN: &[u8] = b"pelway-contract/snapshot/v2";
const SUBJECT_TAG: &[u8] = b"subject";

fn put(hasher: &mut Sha256, field: &[u8]) {
    hasher.update((field.len() as u64).to_be_bytes());
    hasher.update(field);
}

/// 正規化した操作の中身（03 §5.1 の固定 payload）。承認の対象はこれだけで、
/// カードのコメントは含まない（#87）。
///
/// `snapshot_hash` は [`compute_snapshot_hash`] が [`ActionPayload::normalized`] の
/// 結果から計算する。同じ意味の操作は同じ hash になる:
///
/// - 本文（`body`）: 改行を LF に揃え、末尾の空白を落とす。
/// - 添付（`attachments`）と範囲（`scope`）: 並べ替えて重複を除く（集合として扱う）。
/// - 種類・宛先・アカウントはそのまま。表現が違えば別の操作として別の hash になる。
/// - 参照版・integration 版（#411）: 版 ID はそのまま。空文字列は「指定なし」
///   （`None`）と同じ意味に揃える。
/// - 件名（#1435）: そのまま。空文字列は「指定なし」（`None`）と同じ意味に揃える。
#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(feature = "ts-rs", derive(ts_rs::TS))]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ActionPayload {
    /// 操作の種類（04 §9 の 4 値）。
    pub action_kind: ActionKind,
    /// 宛先。
    pub recipient: String,
    /// 本文。
    pub body: String,
    /// 添付の内容 hash（03 §5.1: 添付名だけでは固定しない）。
    pub attachments: Vec<String>,
    /// 使うアカウント（送信アカウント）。
    pub account: String,
    /// 許可する範囲（scope）。
    pub scope: Vec<String>,
    /// 参照版（03 §5.1: 操作が参照する資料・成果物などの版 ID）。指定なしは
    /// `None`。版が変われば別の操作として別の hash になる（#411）。
    #[cfg_attr(feature = "ts-rs", ts(optional))]
    #[cfg_attr(feature = "serde", serde(skip_serializing_if = "Option::is_none"))]
    pub reference_version: Option<String>,
    /// integration 版（03 §5.1: 操作が使う外部連携の版 ID）。指定なしは
    /// `None`。連携側の設定が変われば別の hash になる（#411）。
    #[cfg_attr(feature = "ts-rs", ts(optional))]
    #[cfg_attr(feature = "serde", serde(skip_serializing_if = "Option::is_none"))]
    pub integration_version: Option<String>,
    /// 件名（メールの操作だけが持つ）。指定なしは `None`。件名が変われば別の操作
    /// として別の hash になる（#1435）。台帳は [`ActionPayload::check_subject`] に
    /// 通らない件名のカードを作らず、改訂も断る。
    #[cfg_attr(feature = "ts-rs", ts(optional))]
    #[cfg_attr(feature = "serde", serde(skip_serializing_if = "Option::is_none"))]
    pub subject: Option<String>,
}

/// 件名の上限（UTF-8 のバイト数）。メールの 1 行の上限 998 オクテットに合わせる。
pub const SUBJECT_MAX_BYTES: usize = 998;

/// 件名が承認の対象として受け取れない理由。値は件名を含まない（ログや応答に
/// 本文を出さないため）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum SubjectError {
    /// CR・LF・NUL を含む。メールのヘッダーに別の行を差し込めるため断る。
    #[error("subject contains CR, LF or NUL")]
    ForbiddenChar,
    /// [`SUBJECT_MAX_BYTES`] を超える。
    #[error("subject exceeds {max_bytes} bytes")]
    TooLong { max_bytes: usize },
}

impl ActionPayload {
    /// hash 計算に使う正規化した複製。
    ///
    /// - 本文: 改行を LF に揃え、末尾の空白（改行を含む）を落とす。
    /// - 添付・scope: 辞書順に並べ替えて重複を除く（集合として扱う）。
    /// - 種類・宛先・アカウント: そのまま。
    /// - 参照版・integration 版: 版 ID はそのまま（識別子。表現が違えば別の
    ///   操作として別の hash）。空文字列は「指定なし」（`None`）に揃える。
    /// - 件名: そのまま。空文字列は「指定なし」（`None`）に揃える。
    #[must_use]
    pub fn normalized(&self) -> Self {
        Self {
            action_kind: self.action_kind,
            recipient: self.recipient.clone(),
            body: normalize_text(&self.body),
            attachments: normalize_set(&self.attachments),
            account: self.account.clone(),
            scope: normalize_set(&self.scope),
            reference_version: empty_to_none(&self.reference_version),
            integration_version: empty_to_none(&self.integration_version),
            subject: empty_to_none(&self.subject),
        }
    }

    /// 件名がメールのヘッダーに入れられる値かを確かめる。件名が無ければ通す。
    ///
    /// # Errors
    /// CR・LF・NUL を含む場合と、[`SUBJECT_MAX_BYTES`] を超える場合。
    pub fn check_subject(&self) -> Result<(), SubjectError> {
        let Some(subject) = self.subject.as_deref() else {
            return Ok(());
        };
        if subject.contains(['\r', '\n', '\0']) {
            return Err(SubjectError::ForbiddenChar);
        }
        if subject.len() > SUBJECT_MAX_BYTES {
            return Err(SubjectError::TooLong {
                max_bytes: SUBJECT_MAX_BYTES,
            });
        }
        Ok(())
    }
}

/// 文章の正規化: CRLF と単独 CR を LF に揃え、末尾の空白を落とす。
fn normalize_text(text: &str) -> String {
    text.replace("\r\n", "\n")
        .replace('\r', "\n")
        .trim_end()
        .to_owned()
}

/// 集合の正規化: 辞書順に並べ替えて重複を除く。
fn normalize_set(items: &[String]) -> Vec<String> {
    let mut sorted = items.to_vec();
    sorted.sort();
    sorted.dedup();
    sorted
}

/// 省略できる欄（版 ID・件名）の正規化: 空文字列は「指定なし」（`None`）に揃える。
/// それ以外はそのまま（表現が違えば別の操作として別の hash）。
fn empty_to_none(v: &Option<String>) -> Option<String> {
    match v.as_deref() {
        Some(s) if !s.is_empty() => Some(s.to_owned()),
        _ => None,
    }
}

/// 正規化した操作の中身（[`ActionPayload`]）から `snapshot_hash` を計算する。
/// コメントは hash の対象外（#87）。
#[must_use]
pub fn compute_snapshot_hash(payload: &ActionPayload) -> String {
    let p = payload.normalized();
    let mut hasher = Sha256::new();
    put(&mut hasher, DOMAIN);
    // 種類のタグは ActionKind::as_str（serde のワイヤ値と同じ 4 値）。
    put(&mut hasher, p.action_kind.as_str().as_bytes());
    put(&mut hasher, p.recipient.as_bytes());
    put(&mut hasher, p.body.as_bytes());
    hasher.update((p.attachments.len() as u64).to_be_bytes());
    for a in &p.attachments {
        put(&mut hasher, a.as_bytes());
    }
    put(&mut hasher, p.account.as_bytes());
    hasher.update((p.scope.len() as u64).to_be_bytes());
    for s in &p.scope {
        put(&mut hasher, s.as_bytes());
    }
    // 参照版・integration 版（03 §5.1 の正規化項目。#411）。両方「指定なし」の
    // ときは何も足さない: 6 項目だけの payload は追加前（#411 の前）と同じ
    // バイト列・同じ hash になる（versionless_payload_keeps_legacy_hash）。
    // どちらかでも指定があれば、まず長さ 0 の区切りを 1 つ入れ（scope の末尾
    // 要素と版の先頭が連結で曖昧にならないように）、その後に参照版・
    // integration 版の順で必ず 2 つを長さ前置で並べる（「指定なし」は空）。
    if p.reference_version.is_some() || p.integration_version.is_some() {
        put(&mut hasher, b"");
        put(
            &mut hasher,
            p.reference_version.as_deref().unwrap_or("").as_bytes(),
        );
        put(
            &mut hasher,
            p.integration_version.as_deref().unwrap_or("").as_bytes(),
        );
    }
    // 件名（#1435）。「指定なし」のときは何も足さず、追加前と同じ hash を保つ。
    // 版のブロックは長さ 0 の区切りで始まる。件名はタグで始めて区別し、値も長さ前置
    // で足すので、件名にどんなバイト列が入っても版のブロックと同じ入力にならない。
    if let Some(subject) = &p.subject {
        put(&mut hasher, SUBJECT_TAG);
        put(&mut hasher, subject.as_bytes());
    }
    finish(hasher)
}

/// hasher を確定させ、`"sha256:" + 小文字 16 進 64 桁` の形式にする。
fn finish(hasher: Sha256) -> String {
    let digest = hasher.finalize();
    let mut out = String::with_capacity(7 + 64);
    out.push_str("sha256:");
    for b in digest {
        out.push(char::from(HEX[usize::from(b >> 4)]));
        out.push(char::from(HEX[usize::from(b & 0x0f)]));
    }
    out
}

const HEX: &[u8; 16] = b"0123456789abcdef";

#[cfg(test)]
mod tests {
    use super::*;

    fn payload() -> ActionPayload {
        ActionPayload {
            action_kind: ActionKind::CustomerSend,
            recipient: "customer@example.invalid".to_owned(),
            body: "1行目\n2行目\n".to_owned(),
            attachments: vec!["sha256:att-1".to_owned(), "sha256:att-2".to_owned()],
            account: "acct-cw-1".to_owned(),
            scope: vec!["tickets:read".to_owned(), "tickets:write".to_owned()],
            reference_version: None,
            integration_version: None,
            subject: None,
        }
    }

    fn with_subject(subject: &str) -> ActionPayload {
        ActionPayload {
            subject: Some(subject.to_owned()),
            ..payload()
        }
    }

    fn owned(parts: &[&str]) -> Vec<String> {
        parts.iter().map(|p| (*p).to_owned()).collect()
    }

    // #411 の受け入れ条件: 版を指定しない payload の hash は、フィールド追加前
    // （6 項目）と同じ値になる（下位互換）。値は追加前の実装で計算した基準値。
    #[test]
    fn versionless_payload_keeps_legacy_hash() {
        let mut empty_sets = payload();
        empty_sets.attachments = vec![];
        empty_sets.scope = vec![];
        let mut empty_body = payload();
        empty_body.body = "\r\n\r\n".to_owned();
        let cases = [
            (
                &payload(),
                "sha256:7828970a6a8c028f3d545e6e5fb663cf637137ed1c64e441a94aea4dd957dcd5",
            ),
            (
                &empty_sets,
                "sha256:e6f763a36b74035fb30219519bf79d5cb7e8d3e38a5de6dd0d5d4fb06d4800ed",
            ),
            (
                &empty_body,
                "sha256:6ae212e89bd9a2e2fb1680ce7ec293a09674b2e38f62b0fac01247c4b1e68ea9",
            ),
        ];
        for (p, expected) in cases {
            assert_eq!(compute_snapshot_hash(p), expected);
        }
    }

    #[test]
    fn hash_format_is_sha256_hex() {
        let h = compute_snapshot_hash(&payload());
        assert!(h.starts_with("sha256:"));
        assert_eq!(h.len(), 7 + 64);
        assert!(h[7..].bytes().all(|b| HEX.contains(&b)));
    }

    // 受け入れ条件: 同じ意味の操作は同じ hash になる（正規化）。
    #[test]
    fn equivalent_payloads_hash_the_same() {
        let base = compute_snapshot_hash(&payload());
        // 本文の改行コード（CRLF）と末尾の空白・改行は同じ意味。
        for body in ["1行目\r\n2行目\r\n", "1行目\n2行目", "1行目\n2行目  \n\n"] {
            let mut p = payload();
            p.body = body.to_owned();
            assert_eq!(compute_snapshot_hash(&p), base, "body={body:?}");
        }
        // 添付・scope の順序と重複は同じ意味（集合として扱う）。
        for (attachments, scope) in [
            (
                vec!["sha256:att-2", "sha256:att-1"],
                vec!["tickets:write", "tickets:read"],
            ),
            (
                vec!["sha256:att-1", "sha256:att-2", "sha256:att-1"],
                vec!["tickets:read", "tickets:read", "tickets:write"],
            ),
        ] {
            let mut p = payload();
            p.attachments = owned(&attachments);
            p.scope = owned(&scope);
            assert_eq!(
                compute_snapshot_hash(&p),
                base,
                "attachments={attachments:?}"
            );
        }
    }

    // 受け入れ条件: 宛先や本文など、操作の中身が変われば hash が変わる。
    #[test]
    fn each_payload_field_changes_the_hash() {
        let base = compute_snapshot_hash(&payload());
        let variants = [
            ActionPayload {
                action_kind: ActionKind::ToolWrite,
                ..payload()
            },
            ActionPayload {
                recipient: "other@example.invalid".to_owned(),
                ..payload()
            },
            ActionPayload {
                body: "別の本文\n".to_owned(),
                ..payload()
            },
            ActionPayload {
                body: "1行目\n2行目 あ".to_owned(),
                ..payload()
            },
            ActionPayload {
                attachments: vec![],
                ..payload()
            },
            ActionPayload {
                attachments: owned(&["sha256:att-1"]),
                ..payload()
            },
            ActionPayload {
                attachments: owned(&["sha256:att-1", "sha256:att-2", "sha256:att-3"]),
                ..payload()
            },
            ActionPayload {
                account: "acct-cw-2".to_owned(),
                ..payload()
            },
            ActionPayload {
                scope: owned(&["tickets:read"]),
                ..payload()
            },
            ActionPayload {
                scope: vec![],
                ..payload()
            },
            // #411: 参照版・integration 版も操作の中身。変われば別の hash。
            ActionPayload {
                reference_version: Some("ref-2026-11-17".to_owned()),
                ..payload()
            },
            ActionPayload {
                reference_version: Some("ref-2026-11-18".to_owned()),
                ..payload()
            },
            ActionPayload {
                integration_version: Some("integration-v3".to_owned()),
                ..payload()
            },
            ActionPayload {
                integration_version: Some("integration-v4".to_owned()),
                ..payload()
            },
        ];
        for (i, p) in variants.into_iter().enumerate() {
            assert_ne!(compute_snapshot_hash(&p), base, "variant #{i}");
        }
    }

    #[test]
    fn payload_field_boundaries_are_unambiguous() {
        // 連結だけだと同じバイト列になる組でも、長さ前置で hash は別。
        let mut a = payload();
        a.recipient = "customer@ab.example".to_owned();
        a.body = "c".to_owned();
        let mut b = payload();
        b.recipient = "customer@a".to_owned();
        b.body = "b.examplec".to_owned();
        assert_ne!(compute_snapshot_hash(&a), compute_snapshot_hash(&b));
    }

    // #411 の受け入れ条件: 版の正規化。空文字列の版 ID は「指定なし」と同じ意味。
    #[test]
    fn empty_version_normalizes_to_none() {
        let mut p = payload();
        p.reference_version = Some(String::new());
        assert_eq!(p.normalized().reference_version, None);
        assert_eq!(
            compute_snapshot_hash(&p),
            compute_snapshot_hash(&payload()),
            "reference_version の空文字列は None と同じ hash"
        );
        let mut q = payload();
        q.integration_version = Some(String::new());
        assert_eq!(q.normalized().integration_version, None);
        assert_eq!(
            compute_snapshot_hash(&q),
            compute_snapshot_hash(&payload()),
            "integration_version の空文字列は None と同じ hash"
        );
    }

    // #411: 版の追加で scope の末尾と版の先頭が曖昧にならないこと。マーカー無しで
    // 版を末尾に足す実装だと、この 2 つ（意味が違う操作）が同じバイト列になる。
    #[test]
    fn version_fields_do_not_collide_with_scope_tail() {
        let mut a = payload();
        a.scope = vec![];
        a.reference_version = Some("tickets:read".to_owned());
        let mut b = payload();
        b.scope = owned(&["tickets:read"]);
        assert_ne!(compute_snapshot_hash(&a), compute_snapshot_hash(&b));
    }

    // #1435 の受け入れ条件: 件名だけが違えば別の hash。空文字列は「指定なし」と同じ。
    #[test]
    fn subject_changes_the_hash_and_empty_means_none() {
        let base = compute_snapshot_hash(&payload());
        let a = compute_snapshot_hash(&with_subject("お見積りの件"));
        let b = compute_snapshot_hash(&with_subject("お見積りの件（再送）"));
        assert_ne!(a, base);
        assert_ne!(b, base);
        assert_ne!(a, b);
        assert_eq!(with_subject("").normalized().subject, None);
        assert_eq!(compute_snapshot_hash(&with_subject("")), base);
    }

    // #1435 の受け入れ条件: 件名と版の値を入れ替えても、同じ hash にならない。
    #[test]
    fn subject_and_versions_are_not_interchangeable() {
        let build = |reference: Option<&str>, integration: Option<&str>, subject: Option<&str>| {
            compute_snapshot_hash(&ActionPayload {
                reference_version: reference.map(str::to_owned),
                integration_version: integration.map(str::to_owned),
                subject: subject.map(str::to_owned),
                ..payload()
            })
        };
        let (x, y, z) = (Some("x"), Some("y"), Some("z"));
        let hashes = [
            build(x, None, None),
            build(None, x, None),
            build(None, None, x),
            build(x, y, z),
            build(z, y, x),
            build(x, z, y),
        ];
        for (i, a) in hashes.iter().enumerate() {
            for (j, b) in hashes.iter().enumerate().skip(i + 1) {
                assert_ne!(a, b, "#{i} と #{j}");
            }
        }
    }

    // #1435 の受け入れ条件: 件名に 0x00 や版の値を並べても、版のブロックと一致しない。
    // 長さ 0 の区切りの後に件名を長さ前置なしで足す実装だと、2 つ目の値が一致する。
    #[test]
    fn subject_bytes_cannot_imitate_the_version_block() {
        let len = |n: usize| String::from_utf8((n as u64).to_be_bytes().to_vec()).expect("ascii");
        let (reference, integration) = ("ref-1", "integration-1");
        let versions = compute_snapshot_hash(&ActionPayload {
            reference_version: Some(reference.to_owned()),
            integration_version: Some(integration.to_owned()),
            ..payload()
        });
        let tail = format!("{reference}{}{integration}", len(integration.len()));
        for subject in [
            tail.clone(),
            format!("{}{tail}", len(reference.len())),
            format!("{}{}{tail}", len(0), len(reference.len())),
            "\0".repeat(8),
        ] {
            assert_ne!(
                compute_snapshot_hash(&with_subject(&subject)),
                versions,
                "subject={subject:?}"
            );
        }
    }

    // #1435 の受け入れ条件: 件名の検査。上限は文字数ではなく UTF-8 のバイト数。
    #[test]
    fn subject_check_rejects_header_breaks_and_overlong_values() {
        assert_eq!(payload().check_subject(), Ok(()));
        for bad in ["a\rb", "a\nb", "a\r\nBcc: x", "a\0b", "\n"] {
            assert_eq!(
                with_subject(bad).check_subject(),
                Err(SubjectError::ForbiddenChar),
                "{bad:?}"
            );
        }
        let too_long = Err(SubjectError::TooLong {
            max_bytes: SUBJECT_MAX_BYTES,
        });
        // 「あ」は 3 バイト。332 文字 + 2 バイトで 998 バイト。
        let at_limit = format!("{}ab", "あ".repeat(332));
        assert_eq!(at_limit.len(), 998);
        assert_eq!(with_subject(&at_limit).check_subject(), Ok(()));
        assert_eq!(
            with_subject(&format!("{at_limit}c")).check_subject(),
            too_long
        );
        assert_eq!(with_subject(&"a".repeat(998)).check_subject(), Ok(()));
        assert_eq!(with_subject(&"a".repeat(999)).check_subject(), too_long);
    }

    // #411: 旧形式（版フィールド無し）の JSON はそのまま読める。
    #[cfg(feature = "serde")]
    #[test]
    fn legacy_json_without_versions_deserializes() {
        let v = serde_json::json!({
            "action_kind": "customer_send",
            "recipient": "customer@example.invalid",
            "body": "本文\n",
            "attachments": [],
            "account": "acct-cw-1",
            "scope": []
        });
        let p: ActionPayload = serde_json::from_value(v).expect("deserialize");
        assert_eq!(p.reference_version, None);
        assert_eq!(p.integration_version, None);
        assert_eq!(p.subject, None);
        // None は JSON に出ない（旧実装と同じ 6 項目の JSON になる）。
        let out = serde_json::to_value(payload()).expect("serialize");
        assert!(out.get("reference_version").is_none());
        assert!(out.get("integration_version").is_none());
        assert!(out.get("subject").is_none());
    }

    // 種類のタグ（as_str）は serde のワイヤ値と同じ 4 値であること。
    #[cfg(feature = "serde")]
    #[test]
    fn action_kind_tag_matches_serde_wire_value() {
        for kind in [
            ActionKind::CustomerSend,
            ActionKind::AgentHandoff,
            ActionKind::ToolRead,
            ActionKind::ToolWrite,
        ] {
            let wire = serde_json::to_string(&kind).expect("serialize");
            assert_eq!(wire, format!("\"{}\"", kind.as_str()));
        }
    }
}
