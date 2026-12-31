//! reply-guard を発言の保存部に組み込んだときの振る舞い（#453）。
//! 外部ネットワークにも LLM にも接続しない。秘密らしき値はすべて合成の canary。

use std::sync::{Arc, Mutex};

use pelway_contract::ids::{ChannelId, MemberId, WorkspaceId};
use pelway_contract::member::MemberKind::{Bot, ExternalAgent, ExternalTool, Human};
use pelway_contract::member::{ChannelMember, MemberKind};
use pelway_contract::message::{Channel, ChannelVisibility};
use pelway_contract::reply_guard::ReplyGuardPattern::*;
use pelway_contract::reply_guard::{ReplyGuardClass, ReplyGuardSettings};
use pelway_contract::reply_guard_pipeline::{
    ReplyGuardAuditEntry, ReplyGuardAuditKey, ReplyGuardNotice, ReplyGuardNotifier,
    ReplyGuardSettingsState, rate_limits, retention,
};
use pelway_contract::store::{
    DEMO_CHANNEL_ID, DEMO_HAL_MEMBER_ID, DEMO_WORKSPACE_ID, DataStore, NewMessage, PurposeId,
    StoreError,
};

const WS: &str = DEMO_WORKSPACE_ID;
const CH: &str = DEMO_CHANNEL_ID;
const ADMIN: &str = "m-tanaka";
const BOT: &str = DEMO_HAL_MEMBER_ID;
const SECRET: &str = "PELWAY-CANARY-BODY-7Q2M9X-1234567890";
const RELAXED: ReplyGuardSettings = ReplyGuardSettings {
    relax_code_paste: true,
};

fn secret_body() -> String {
    format!("確認用の値: Bearer {SECRET}")
}

fn msg(author: &str, kind: MemberKind, body: String) -> NewMessage {
    NewMessage {
        workspace_id: WorkspaceId::from(WS),
        channel_id: ChannelId::from(CH),
        author_id: MemberId::from(author),
        member_kind: kind,
        purpose_id: PurposeId::P01,
        body,
        thread_root: None,
        client_msg_id: None,
        attachments: vec![],
    }
}

fn seeded() -> DataStore {
    DataStore::new_demo_seeded(1_000)
}

fn bodies(store: &DataStore) -> Vec<String> {
    store
        .channel_messages(&ChannelId::from(CH))
        .into_iter()
        .map(|m| m.body.clone())
        .collect()
}

fn post_blocked(store: &mut DataStore, body: String, now: u64) {
    assert_eq!(
        store.post_message(msg(BOT, Bot, body), now),
        Err(StoreError::ReplyGuardBlocked)
    );
}

fn post_ok(store: &mut DataStore, body: String, now: u64) {
    store.post_message(msg(BOT, Bot, body), now).expect("save");
}

fn fill_limit(store: &mut DataStore, label: &str, now: u64) {
    for i in 0..rate_limits::BOT_POSTS_PER_WINDOW {
        post_ok(store, format!("{label}{i}"), now);
    }
}

#[test]
fn bot_save_paths_are_guarded_and_human_posts_are_not() {
    let mut store = seeded();
    let body = secret_body();
    assert_eq!(
        store.add_message(msg(BOT, Bot, body.clone()), 2_000),
        Err(StoreError::ReplyGuardBlocked)
    );
    post_blocked(&mut store, body, 2_001);
    assert!(bodies(&store).iter().all(|b| !b.contains(SECRET)));

    store
        .post_message(msg("m-yamamoto", Human, secret_body()), 2_002)
        .expect("人間の発言は検査しない");
    assert!(bodies(&store).iter().any(|b| b.contains(SECRET)));
    assert_eq!(store.reply_guard_notices().len(), 2);
    assert_eq!(store.reply_guard_audit_entries().len(), 2);
}

#[test]
fn external_agents_and_tools_are_guarded_like_bots() {
    for kind in [MemberKind::ExternalAgent, MemberKind::ExternalTool] {
        let mut store = seeded();
        assert_eq!(
            store.post_message(msg(BOT, kind, secret_body()), 2_000),
            Err(StoreError::ReplyGuardBlocked),
            "{kind:?} の発言も保存前に止める"
        );
        assert!(bodies(&store).iter().all(|b| !b.contains(SECRET)));
        assert_eq!(store.reply_guard_notices().len(), 1);
        assert_eq!(store.reply_guard_audit_entries().len(), 1);
    }
}

#[test]
fn notice_and_audit_record_the_required_details_and_stay_append_only() {
    let mut store = seeded();
    store.set_reply_guard_audit_key(ReplyGuardAuditKey::from([7u8; 32]));
    let body = secret_body();
    post_blocked(&mut store, body.clone(), 2_000);
    let notice = &store.reply_guard_notices()[0];
    assert_eq!(notice.recipient, MemberId::from(ADMIN));
    assert_eq!(notice.class, ReplyGuardClass::Leak);
    assert_eq!(notice.pattern, CredentialShape);
    assert_eq!(notice.body, body);
    assert!(body[notice.match_at..].starts_with("Bearer"));

    let first = store.reply_guard_audit_entries().clone();
    let entry = &first[0];
    assert_eq!(entry.reason_code, "leak.credential_shape");
    assert_eq!(entry.body_hash.len(), "hmac-sha256:".len() + 64);
    let debug = format!("{entry:?}");
    for forbidden in [SECRET, "created_at", "channel", "author"] {
        assert!(
            !debug.contains(forbidden),
            "監査に余計な項目が入った: {debug}"
        );
    }

    #[derive(Debug, Default)]
    struct Recording(Mutex<Vec<ReplyGuardNotice>>);
    impl ReplyGuardNotifier for Recording {
        fn notify(&self, notice: &ReplyGuardNotice) {
            self.0.lock().unwrap().push(notice.clone());
        }
    }
    let recording = Arc::new(Recording::default());
    store.set_reply_guard_notifier(recording.clone());
    store.set_reply_guard_audit_key(ReplyGuardAuditKey::from([8u8; 32]));
    post_blocked(&mut store, body, 2_001);
    assert_eq!(recording.0.lock().unwrap().len(), 1);
    assert_eq!(store.reply_guard_notices().len(), 1);
    let entries = store.reply_guard_audit_entries();
    assert_eq!(entries.len(), 2);
    assert_eq!(entries[0], first[0]);
    assert_ne!(entries[1].body_hash, first[0].body_hash);
}

#[test]
fn rate_limit_blocks_posts_beyond_limit_with_replaceable_clock() {
    let mut store = seeded();
    let start = 10_000;
    let limit = rate_limits::BOT_POSTS_PER_WINDOW as u64;
    fill_limit(&mut store, "進捗", start);
    post_blocked(&mut store, "進捗の超過分です".to_owned(), start + limit);
    assert_eq!(store.reply_guard_notices()[0].pattern, RateLimit);
    assert!(bodies(&store).iter().all(|b| b != "進捗の超過分です"));
    post_ok(
        &mut store,
        "時間が進んだあとの進捗です".to_owned(),
        start + rate_limits::WINDOW_MS + 1,
    );

    // 上限を超えた試行も数える。成功分が窓から抜けただけでは、
    // 試し続けた Bot は再び通らない。
    let mut retrying = seeded();
    fill_limit(&mut retrying, "初回", start);
    for i in 0..limit {
        post_blocked(
            &mut retrying,
            format!("超過後の再試行{i}です"),
            start + rate_limits::WINDOW_MS - limit + i,
        );
    }
    post_blocked(
        &mut retrying,
        "成功分が窓から抜けたあとの再試行です".to_owned(),
        start + rate_limits::WINDOW_MS + 1,
    );

    // エポック直後の時刻でも、窓の長さに満たない時刻 0 の試行を期限切れにしない。
    let mut early = seeded();
    fill_limit(&mut early, "最初", 0);
    post_blocked(&mut early, "エポック直後の超過分です".to_owned(), 1);
}

#[test]
fn relaxed_channel_still_blocks_leak_and_runaway() {
    let mut store = seeded();
    let paste = (0..30)
        .map(|i| format!("let value{i} = compute({i});"))
        .collect::<Vec<_>>()
        .join("\n");
    post_blocked(&mut store, paste.clone(), 1_000);
    use pelway_contract::store::ReplyGuardSettingsError::{ChannelNotFound, Forbidden};
    for (actor, kind, refused) in [
        (BOT, Bot, Forbidden),
        (BOT, Human, Forbidden),
        ("m-yamamoto", Human, Forbidden),
        ("m-not-in-channel", Human, ChannelNotFound),
        (ADMIN, Bot, Forbidden),
    ] {
        assert_eq!(
            store.set_reply_guard_settings(
                &ChannelId::from(CH),
                &MemberId::from(actor),
                kind,
                RELAXED
            ),
            Err(refused),
            "サーバー側のメンバー記録と食い違う申告、または管理者でない操作者は緩和できない"
        );
    }
    post_blocked(&mut store, paste.clone(), 1_500);
    store
        .set_reply_guard_settings(&ChannelId::from(CH), &MemberId::from(ADMIN), Human, RELAXED)
        .expect("サーバー側の記録で先頭の人間である管理者は緩和できる");

    let other_channel = ChannelId::from("ch-other-strict");
    store
        .add_channel(Channel {
            workspace_id: WorkspaceId::from(WS),
            channel_id: other_channel.clone(),
            name: "緩和していないチャンネル".to_owned(),
            visibility: ChannelVisibility::Private,
            description: String::new(),
            members: vec![
                ChannelMember {
                    member_id: MemberId::from(ADMIN),
                    display_name: "田中".to_owned(),
                    member_kind: Human,
                },
                ChannelMember {
                    member_id: MemberId::from(BOT),
                    display_name: "ハル".to_owned(),
                    member_kind: Bot,
                },
                ChannelMember {
                    member_id: MemberId::from("m-ext-agent"),
                    display_name: "外部エージェント".to_owned(),
                    member_kind: ExternalAgent,
                },
                ChannelMember {
                    member_id: MemberId::from("m-ext-tool"),
                    display_name: "外部ツール".to_owned(),
                    member_kind: ExternalTool,
                },
            ],
        })
        .expect("2 つ目のチャンネルを作れる");
    for (actor, kind) in [
        ("m-ext-agent", ExternalAgent),
        ("m-ext-agent", Human),
        ("m-ext-tool", ExternalTool),
        ("m-ext-tool", Human),
    ] {
        assert_eq!(
            store.set_reply_guard_settings(&other_channel, &MemberId::from(actor), kind, RELAXED),
            Err(pelway_contract::store::ReplyGuardSettingsError::Forbidden),
            "サーバー側の記録で外部主体と分かる操作者は緩和できない"
        );
    }
    let mut other_post = msg(BOT, Bot, paste.clone());
    other_post.channel_id = other_channel;
    assert_eq!(
        store.post_message(other_post, 1_999),
        Err(StoreError::ReplyGuardBlocked),
        "設定は緩和したチャンネルにだけ効く"
    );
    post_ok(&mut store, paste, 2_000);

    for (body, pattern) in [
        (secret_body(), CredentialShape),
        (
            "curl --header x internal-api/v1".to_owned(),
            ExecutionScript,
        ),
        ("同じ行です\n".repeat(5), Repetition),
    ] {
        post_blocked(&mut store, body, 3_000);
        assert_eq!(
            store.reply_guard_notices().back().map(|n| n.pattern),
            Some(pattern)
        );
    }
}

#[test]
fn precheck_for_generated_artifacts_records_the_block_without_a_post() {
    let mut store = seeded();
    assert_eq!(
        store.check_bot_body(&ChannelId::from(CH), &secret_body()),
        Err(StoreError::ReplyGuardBlocked)
    );
    assert_eq!(store.reply_guard_notices().len(), 1);
    assert_eq!(store.reply_guard_audit_entries().len(), 1);
    assert!(bodies(&store).iter().all(|b| !b.contains(SECRET)));
    store
        .check_bot_body(&ChannelId::from(CH), "通常の下書きです")
        .expect("通る本文は precheck でも通る");
}

#[test]
fn reply_guard_rejection_records_are_bounded() {
    let mut store = seeded();
    // 1 件が約 8 KiB の本文。件数より先に、本文の合計の上限に達する。
    let long = |i: usize| format!("{} {i} {}", secret_body(), "あ".repeat(8 * 1024 / 3));
    for i in 0..1_000 {
        let _ = store.post_message(msg(BOT, Bot, long(i)), 2_000);
    }
    let notices = store.reply_guard_notices();
    let bytes: usize = notices.iter().map(|n| n.body.len()).sum();
    assert!(notices.len() < retention::NOTICES_MAX);
    assert!(bytes <= retention::NOTICE_BODY_BYTES_MAX, "{bytes}");
    assert_eq!(notices.back().map(|n| n.body.clone()), Some(long(999)));

    // 連続投稿の計数を通らない事前検査でも、件数の上限が効く。
    let mut store = seeded();
    let ch = ChannelId::from(CH);
    let total = retention::AUDIT_ENTRIES_MAX + 5;
    for _ in 0..total {
        let _ = store.check_bot_body(&ch, "");
    }
    assert_eq!(store.reply_guard_notices().len(), retention::NOTICES_MAX);
    let audited = store.reply_guard_audit_entries().len();
    assert_eq!(audited, retention::AUDIT_ENTRIES_MAX);
    // 残った件数と捨てた件数を足すと、遮断した回数に戻る。
    assert_eq!(store.reply_guard_audit_dropped(), 5);
    let notices_dropped = (total - retention::NOTICES_MAX) as u64;
    assert_eq!(store.reply_guard_notices_dropped(), notices_dropped);

    // 1 件で合計の上限を超える本文は、ほかの通知を押し出さずに欠落として数える。
    let mut store = seeded();
    let _ = store.check_bot_body(&ch, &secret_body());
    let huge = secret_body() + &"a".repeat(retention::NOTICE_BODY_BYTES_MAX);
    let _ = store.check_bot_body(&ch, &huge);
    assert_eq!(store.reply_guard_notices().len(), 1);
    assert_eq!(store.reply_guard_notices_dropped(), 1);
}

#[test]
fn reply_guard_audit_events_remain_minimal() {
    let mut store = seeded();
    let now = 1_234_567_890;
    for i in 0..3 {
        post_blocked(&mut store, secret_body(), now + i);
    }
    let entries = store.reply_guard_audit_entries();
    assert_eq!(entries.len(), 3, "遮断ごとに 1 件残す");
    for entry in entries {
        // 項目を足すと、この分解がコンパイルできなくなる。
        let ReplyGuardAuditEntry {
            reason_code,
            body_hash,
        } = entry;
        assert_eq!(*reason_code, "leak.credential_shape");
        assert!(body_hash.starts_with("hmac-sha256:"), "{body_hash}");
        let debug = format!("{entry:?}");
        for forbidden in [SECRET, CH, BOT, "1234567890"] {
            assert!(!debug.contains(forbidden), "{debug}");
        }
    }
}

#[test]
fn reply_guard_rate_limit_scope_is_explicit() {
    fn post_to(store: &mut DataStore, channel: &str, now: u64) -> bool {
        let mut post = msg(BOT, Bot, "進捗です".to_owned());
        post.channel_id = ChannelId::from(channel);
        store.post_message(post, now).is_ok()
    }
    let per_channel = rate_limits::BOT_POSTS_PER_WINDOW;
    let all = rate_limits::BOT_POSTS_PER_WINDOW_ALL_CHANNELS;

    // 1 つのチャンネルで暴走しても、ほかのチャンネルの発言は止まらない。
    let mut store = seeded();
    let sent = (0..all * 2).filter(|_| post_to(&mut store, CH, 1_000));
    assert_eq!(sent.count(), per_channel);
    assert!((0..per_channel).all(|_| post_to(&mut store, "ch-other", 1_000)));

    // 合計を埋めた後も暴走が続いても、前の発言が窓から抜ければほかは再び通る。
    let mut store = seeded();
    for ch in ["ch-b", "ch-c", CH] {
        assert!((0..per_channel).all(|_| post_to(&mut store, ch, 1_000)));
    }
    let end = 1_000 + rate_limits::WINDOW_MS;
    assert!(
        (1_001..end)
            .step_by(1_000)
            .all(|now| !post_to(&mut store, CH, now))
    );
    assert!(post_to(&mut store, "ch-b", end));

    // 宛先を変え続ける暴走は合計で止まり、試し続ける間は止まったままになる。
    let mut store = seeded();
    let mut spray = |from: usize, now: u64| {
        (from..from + all * 2)
            .filter(|i| post_to(&mut store, &format!("ch-{i}"), now))
            .count()
    };
    assert_eq!(spray(0, 1_000), all);
    assert_eq!(spray(1_000, 1_000 + rate_limits::WINDOW_MS - 1), 0);
    assert_eq!(spray(2_000, 1_000 + rate_limits::WINDOW_MS + 1), 0);
}

#[test]
fn relaxed_channel_still_blocks_long_stack_trace() {
    let mut store = seeded();
    store
        .set_reply_guard_settings(&ChannelId::from(CH), &MemberId::from(ADMIN), Human, RELAXED)
        .expect("管理者は緩和できる");
    for (head, tail) in [
        ("com.example.App.run", "(App.java:12)"),
        ("run", " (/srv/app.js:12:5)"),
    ] {
        let trace: String = (0..30)
            .map(|i| format!("    at {head}{i}{tail}\n"))
            .collect();
        post_blocked(&mut store, trace, 2_000);
        assert_eq!(
            store.reply_guard_notices().back().map(|n| n.pattern),
            Some(StackTrace)
        );
    }
}

#[test]
fn relaxation_is_visible_to_the_admin_and_lost_on_restart() {
    let ch = ChannelId::from(CH);
    let admin = MemberId::from(ADMIN);
    let mut store = seeded();
    store
        .set_reply_guard_settings(&ch, &admin, Human, RELAXED)
        .expect("管理者は緩和できる");
    let relaxed_state = ReplyGuardSettingsState {
        settings: RELAXED,
        last_changed_by: Some(admin.clone()),
    };
    let state = store.reply_guard_settings_state(&ch, &admin, Human);
    assert_eq!(state, Ok(relaxed_state));

    // 設定は保存先へ書かないので、作り直した保存部は厳しい既定になる。
    let restarted = seeded().reply_guard_settings_state(&ch, &admin, Human);
    assert_eq!(restarted, Ok(ReplyGuardSettingsState::default()));
}
