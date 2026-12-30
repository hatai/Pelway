//! 監査チェックポイント署名の核（TCB）の性質テスト（Issue #1091）。
//!
//! 例示ではなく性質で守る不変条件:
//!
//! - 署名と検証は任意の鎖で往復する（roundtrip）。
//! - 行の内容・順序・行数への任意の改ざんは、照合か歩査で必ず検出される。
//! - 未知の鍵・別 origin のチェックポイントは必ず拒否される。
//! - 署名した本文のどこか 1 文字でも変われば、検証は必ず失敗する。
//! - 行ハッシュは全フィールドに敏感である（符号化の曖昧さで改ざんを見逃さない）。
//! - 行数の表記は正規形だけを受け付ける（先頭の 0・10進以外は拒否）。
//! - チェックポイント以後の追記は検証を壊さない（担保外であることの境界。ADR 0007）。

use pelway_audit_checkpoint::chain::{self, AuditEvent, StoredRow};
use pelway_audit_checkpoint::checkpoint::{self, VerifyError};
use pelway_audit_checkpoint::note::{self, NoteSigner};
use proptest::prelude::*;

/// origin（鍵名と同じ要件）として valid な文字列: 空でない、空白なし、`+` なし。
fn arb_origin() -> impl Strategy<Value = String> {
    "[a-z0-9./-]{1,16}".prop_filter("origin は空でない", |s| !s.is_empty())
}

/// 監査行の文字列フィールド。空白・制御文字・非 ASCII を含む任意の短い文。
fn arb_text() -> impl Strategy<Value = String> {
    prop::collection::vec(proptest::char::any(), 0..24).prop_map(|cs| cs.into_iter().collect())
}

fn arb_event() -> impl Strategy<Value = AuditEvent> {
    (
        arb_text(),
        any::<u64>(),
        arb_text(),
        arb_text(),
        prop::option::of(arb_text()),
        prop::option::of(any::<u64>()),
        arb_text(),
        arb_text(),
        any::<[u8; 32]>(),
        any::<u64>(),
    )
        .prop_map(
            |(
                workspace_id,
                at_ms,
                actor,
                subject,
                reason,
                ref_id,
                kind,
                result,
                snapshot_hash,
                policy_version,
            )| {
                AuditEvent {
                    workspace_id,
                    at_ms,
                    actor,
                    subject,
                    reason,
                    ref_id,
                    kind,
                    result,
                    snapshot_hash,
                    policy_version,
                }
            },
        )
}

/// 0〜8 行の任意の鎖（内容は任意。行数は検査ごとに十分な深さに収める）。
fn arb_events() -> impl Strategy<Value = Vec<AuditEvent>> {
    prop::collection::vec(arb_event(), 0..=8)
}

fn rows_of(events: &[AuditEvent]) -> Vec<StoredRow> {
    chain::build_chain(events.iter().cloned())
}

/// 任意の鍵素材で署名者を作る。`from_bytes` はどの 32 バイトでも受け付ける。
fn signer(seed: [u8; 32], origin: &str) -> NoteSigner {
    NoteSigner::from_bytes(origin, seed)
}

/// 失敗の再現用の種をワークツリーへファイルとして残さない
/// （panic の最小化入力で十分再現でき、生成物をコミットしない運用にする）。
fn tcb_config() -> ProptestConfig {
    let mut config = ProptestConfig::with_cases(128);
    config.failure_persistence = None;
    config
}

proptest! {
    #![proptest_config(tcb_config())]

    /// 任意の鎖で、署名→検証が往復し、行数と最新ハッシュが正しく読める。
    #[test]
    fn roundtrip_verifies_for_any_chain(events in arb_events(), origin in arb_origin(), seed in any::<[u8; 32]>()) {
        let rows = rows_of(&events);
        let signer = signer(seed, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer).unwrap();
        let cp = checkpoint::verify_checkpoint(&rows, &signed, &[signer.verifying_key()], &origin).unwrap();
        prop_assert_eq!(cp.size, events.len() as u64);
        let expected = rows.last().map_or(chain::GENESIS, |r| r.hash);
        prop_assert_eq!(cp.hash, expected);
        prop_assert_eq!(cp.origin, origin);
    }

    /// チェックポイント対象の範囲で内容を 1 か所書き換えた鎖は、鎖を正直に再計算しても
    /// （全書き換え型）必ず照合で検出され、書き換えっぱなし（歩査破壊型）でも必ず検出される。
    #[test]
    fn any_content_tampering_is_detected(
        events in prop::collection::vec(arb_event(), 1..=8),
        origin in arb_origin(),
        seed in any::<[u8; 32]>(),
        row in 0usize..8,
        field in 0u8..6,
        extra in any::<u64>(),
    ) {
        let rows = rows_of(&events);
        let signer = signer(seed, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer).unwrap();
        let vkey = signer.verifying_key();
        let i = row % events.len();
        let mut tampered = events.clone();
        // どのフィールドでも、変わることが確実な改ざんを施す。
        let ev = &mut tampered[i];
        match field {
            0 => ev.actor.push('\u{1}'),
            1 => ev.subject.push('\u{2}'),
            2 => ev.kind.push('\u{3}'),
            3 => ev.result.push('\u{4}'),
            4 => ev.at_ms = ev.at_ms.wrapping_add(extra | 1),
            _ => ev.snapshot_hash[0] ^= 0xff,
        }
        // 全書き換え型: 改ざん後の内容で鎖を組み直す（内部で一貫）。照合で検出。
        let rewritten = rows_of(&tampered);
        chain::walk(&rewritten).unwrap();
        let err = checkpoint::verify_checkpoint(&rewritten, &signed, std::slice::from_ref(&vkey), &origin).unwrap_err();
        prop_assert!(matches!(err, VerifyError::HashMismatch { .. }), "全書き換え型: {err:?}");
        // 歩査破壊型: 保存済み hash を付け替えず内容だけ変える。歩査で検出。
        let mut broken = rows.clone();
        broken[i].event = tampered[i].clone();
        let err = checkpoint::verify_checkpoint(&broken, &signed, &[vkey], &origin).unwrap_err();
        prop_assert!(matches!(err, VerifyError::Chain(_)), "歩査破壊型: {err:?}");
    }

    /// 行の並べ替え・中間行の削除は必ず検出される。
    #[test]
    fn reorder_or_removal_is_detected(
        events in prop::collection::vec(arb_event(), 2..=8),
        origin in arb_origin(),
        seed in any::<[u8; 32]>(),
        row in 0usize..8,
    ) {
        let rows = rows_of(&events);
        let signer = signer(seed, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer).unwrap();
        let vkey = signer.verifying_key();
        let i = row % (events.len() - 1);
        // 隣と入れ替える（同じ行が続くときは入れ替えにならないので除く）。
        if rows[i].event != rows[i + 1].event {
            let mut swapped = rows.clone();
            swapped.swap(i, i + 1);
            prop_assert!(checkpoint::verify_checkpoint(&swapped, &signed, std::slice::from_ref(&vkey), &origin).is_err());
        }
        // 行を 1 行抜いた鎖は必ず断られる（末尾以外なら歩査で鎖の切れ目として、末尾なら切り詰めとして）。
        let mut removed = rows.clone();
        removed.remove(i);
        prop_assert!(checkpoint::verify_checkpoint(&removed, &signed, &[vkey], &origin).is_err());
    }

    /// 行数をチェックポイント時点より減らせば必ず検出される。
    #[test]
    fn any_truncation_is_detected(
        events in prop::collection::vec(arb_event(), 1..=8),
        origin in arb_origin(),
        seed in any::<[u8; 32]>(),
        keep in 0usize..8,
    ) {
        let rows = rows_of(&events);
        let signer = signer(seed, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer).unwrap();
        let keep = keep % events.len();
        let err = checkpoint::verify_checkpoint(&rows[..keep], &signed, &[signer.verifying_key()], &origin).unwrap_err();
        prop_assert_eq!(
            err,
            VerifyError::Truncated { have: keep, checkpoint_size: events.len() as u64 }
        );
    }

    /// 未知の鍵では必ず拒否され、別 origin 向けのチェックポイントも必ず拒否される。
    #[test]
    fn unknown_key_and_foreign_origin_are_rejected(
        events in arb_events(),
        origin in arb_origin(),
        other_origin in arb_origin(),
        seed_a in any::<[u8; 32]>(),
        seed_b in any::<[u8; 32]>(),
    ) {
        prop_assume!(seed_a != seed_b);
        prop_assume!(origin != other_origin);
        let rows = rows_of(&events);
        let signer_a = signer(seed_a, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer_a).unwrap();
        // 同じ鍵名でも鍵が違えば (鍵名, 鍵ID) が一致せず拒否。
        let stranger = signer(seed_b, &origin).verifying_key();
        let err = checkpoint::verify_checkpoint(&rows, &signed, &[stranger], &origin).unwrap_err();
        prop_assert_eq!(err, VerifyError::Note(note::NoteError::NoKnownKey));
        // 正しい鍵でも期待する origin が違えば拒否。
        let err = checkpoint::verify_checkpoint(&rows, &signed, &[signer_a.verifying_key()], &other_origin).unwrap_err();
        prop_assert_eq!(err, VerifyError::OriginMismatch);
    }

    /// 署名した本文（3 行）のどこか 1 文字を変えれば、署名の検証は必ず失敗する。
    /// チェックポイントの照合以前に、note の段階で拒否される。
    #[test]
    fn any_single_char_mutation_of_signed_text_is_rejected(
        events in arb_events(),
        origin in arb_origin(),
        seed in any::<[u8; 32]>(),
        pos in any::<usize>(),
        replacement in prop::char::range('\u{21}', '\u{7e}'),
    ) {
        let rows = rows_of(&events);
        let signer = signer(seed, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer).unwrap();
        // 本文は区切りの空行まで。署名行に触れない範囲で 1 文字を置き換える。
        let sep = signed.find("\n\n").unwrap();
        let text: Vec<char> = signed[..sep].chars().collect();
        prop_assume!(!text.is_empty());
        let i = pos % text.len();
        prop_assume!(text[i] != replacement);
        let mutated: String = text.iter().enumerate().map(|(j, c)| if j == i { replacement } else { *c }).collect();
        let mutated_note = format!("{mutated}{}", &signed[sep..]);
        prop_assume!(mutated_note != signed);
        let err = checkpoint::verify_checkpoint(&rows, &mutated_note, &[signer.verifying_key()], &origin).unwrap_err();
        prop_assert!(matches!(err, VerifyError::Note(_)), "1 文字の改ざん: {err:?}");
    }

    /// 行ハッシュは全フィールドに敏感である: どのフィールドを変えてもハッシュが変わる
    /// （長さ前置きの符号化に曖昧さがなく、フィールドの移し替えで衝突しない）。
    #[test]
    fn row_hash_is_sensitive_to_every_field(
        event in arb_event(),
        prev in any::<[u8; 32]>(),
        field in 0u8..10,
        extra in any::<u64>(),
    ) {
        let base = chain::row_hash(&event, &prev);
        let mut other = event.clone();
        match field {
            0 => other.workspace_id.push('\u{5}'),
            1 => other.at_ms = other.at_ms.wrapping_add(extra | 1),
            2 => other.actor.push('\u{6}'),
            3 => other.subject.push('\u{7}'),
            4 => other.reason = Some(other.reason.unwrap_or_default() + "\u{8}"),
            5 => other.ref_id = Some(other.ref_id.unwrap_or(0).wrapping_add(extra | 1)),
            6 => other.kind.push('\u{9}'),
            7 => other.result.push('\u{a}'),
            8 => other.snapshot_hash[31] ^= 0x01,
            _ => other.policy_version = other.policy_version.wrapping_add(extra | 1),
        }
        prop_assume!(other != event);
        prop_assert_ne!(chain::row_hash(&other, &prev), base, "field {} の変化でハッシュが変わらない", field);
        // prev_hash 自身への敏感さ（行の差し替え・移植の検出の根拠）。
        let mut moved = prev;
        moved[0] ^= 0x01;
        prop_assert_ne!(chain::row_hash(&event, &moved), base);
    }

    /// 行数の表記は正規形（先頭の 0 なしの 10 進）だけを受け付ける。
    #[test]
    fn size_line_accepts_only_canonical_decimal(size in any::<u64>(), zeros in 1usize..4, hash in any::<[u8; 32]>()) {
        use base64::Engine;
        let hash64 = base64::engine::general_purpose::STANDARD.encode(hash);
        // 正規形は往復する。
        let canonical = format!("pelway.example/w/ws-1\n{size}\n{hash64}\n");
        let cp = checkpoint::parse_note_text(&canonical).unwrap();
        prop_assert_eq!(cp.size, size);
        // 先頭に 0 を足した形は必ず拒否される（"0" 自身を除くサイズでも 0 詰めは拒否）。
        let padded = format!("pelway.example/w/ws-1\n{}{size}\n{hash64}\n", "0".repeat(zeros));
        prop_assert!(checkpoint::parse_note_text(&padded).is_err(), "先頭の 0: {padded:?}");
        // 符号付きも拒否される。`u64::from_str` は先頭の `+` を受け付けるので、
        // ASCII 数字の検査がなければ通ってしまう。
        let signed_form = format!("pelway.example/w/ws-1\n+{size}\n{hash64}\n");
        prop_assert!(checkpoint::parse_note_text(&signed_form).is_err(), "先頭の +: {signed_form:?}");
    }

    /// チェックポイント以後の正直な追記は検証を壊さない（担保外の境界。定期発行が前提）。
    #[test]
    fn honest_growth_after_checkpoint_still_verifies(
        base in prop::collection::vec(arb_event(), 0..=6),
        extra in prop::collection::vec(arb_event(), 1..=3),
        origin in arb_origin(),
        seed in any::<[u8; 32]>(),
    ) {
        let rows = rows_of(&base);
        let signer = signer(seed, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer).unwrap();
        let mut grown = base.clone();
        grown.extend(extra);
        let cp = checkpoint::verify_checkpoint(&rows_of(&grown), &signed, &[signer.verifying_key()], &origin).unwrap();
        prop_assert_eq!(cp.size, base.len() as u64);
    }

    /// 追記があるときも、署名済みの範囲を変えて一貫に組み直した鎖は HashMismatch で断られる。
    /// 歩査が通る入力なので、検出は署名済みの範囲のハッシュ照合にだけ依存する。
    /// 追記がある場合に限って照合が抜ける回帰をここで拾う。
    #[test]
    fn consistent_rewriting_of_signed_range_is_detected_even_with_appends(
        base in prop::collection::vec(arb_event(), 1..=6),
        extra in prop::collection::vec(arb_event(), 1..=3),
        origin in arb_origin(),
        seed in any::<[u8; 32]>(),
        row in 0usize..6,
    ) {
        let rows = rows_of(&base);
        let signer = signer(seed, &origin);
        let signed = checkpoint::sign_checkpoint(&rows, &origin, &signer).unwrap();
        // 署名済みの範囲の 1 行を変えて、鎖全体を一貫に組み直す（歩査は通る）。
        let mut rewritten = base.clone();
        let i = row % base.len();
        rewritten[i].at_ms = rewritten[i].at_ms.wrapping_add(1);
        rewritten.extend(extra);
        let err = checkpoint::verify_checkpoint(&rows_of(&rewritten), &signed, &[signer.verifying_key()], &origin).unwrap_err();
        prop_assert!(
            matches!(err, VerifyError::HashMismatch { .. }),
            "追記があっても署名済み範囲の書き換えは HashMismatch: {err:?}"
        );
    }
}
