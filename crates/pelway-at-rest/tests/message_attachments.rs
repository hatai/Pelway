//! 発言の添付の保存（#458）。`DataStore` と `AttachmentVault` をつないで確かめる。

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use pelway_at_rest::attachments::AttachmentStore;
use pelway_at_rest::publish::OriginKind;
use pelway_at_rest::vault::{
    AttachmentVault, Encryption, MAX_ATTACHMENT_BYTES, StageError, StagedUpload,
};
use pelway_contract::ids::{AttachmentId, ClientMsgId, WorkspaceId};
use pelway_contract::member::MemberKind;
use pelway_contract::store::{
    AttachmentRef, ChatPersistence, DataStore, NewAttachment, NewMessage, PersistError, PurposeId,
    SavedChat, StoreError, StoredMessage,
};

const WS: &str = "ws-a";
const TEXT: &[u8] = "合成の添付\n".as_bytes();
const ALLOWED: &[&str] = &["text/plain", "application/pdf", "application/zip"];

struct Fixture {
    root: PathBuf,
    vault: Arc<AttachmentVault>,
    store: DataStore,
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

fn fixture(label: &str) -> Fixture {
    let root = std::env::temp_dir().join(format!("pelway-vault-{label}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(root.join("volume")).expect("temp root");
    let vault = Arc::new(AttachmentVault::open(&root.join("volume"), ALLOWED).expect("vault"));
    let mut store = DataStore::new();
    for ws in [WS, "ws-b"] {
        store.ensure_workspace(&ws.into(), 1);
    }
    store.attach_attachment_storage(vault.clone());
    Fixture { root, vault, store }
}

impl Fixture {
    fn stage(&self, bytes: &[u8]) -> StagedUpload {
        let len = Some(bytes.len() as u64);
        self.vault.stage(&WS.into(), len, bytes).expect("stage")
    }

    fn post(&mut self, message: NewMessage) -> Result<StoredMessage, StoreError> {
        self.store.post_message(message, 1_000)
    }

    fn listed(&self) -> Vec<Vec<AttachmentRef>> {
        let messages = self.store.channel_messages(&"ch-1".into());
        messages.iter().map(|m| m.attachments.clone()).collect()
    }

    /// volume の下と、その外側に実際にあるファイル（`root` からの相対パス）。
    fn files(&self) -> Vec<String> {
        fn walk(dir: &Path, root: &Path, out: &mut Vec<String>) {
            for entry in std::fs::read_dir(dir).expect("read_dir") {
                let path = entry.expect("entry").path();
                if path.is_dir() {
                    walk(&path, root, out);
                } else {
                    let relative = path.strip_prefix(root).expect("root の下");
                    // Windows の区切りを `/` にそろえる。
                    let relative = relative.to_string_lossy();
                    out.push(relative.replace(std::path::MAIN_SEPARATOR, "/"));
                }
            }
        }
        let mut out = Vec::new();
        walk(&self.root, &self.root, &mut out);
        out
    }
}

fn message(key: Option<&str>, attachments: Vec<NewAttachment>) -> NewMessage {
    NewMessage {
        workspace_id: WS.into(),
        channel_id: "ch-1".into(),
        author_id: "m-1".into(),
        member_kind: MemberKind::Human,
        purpose_id: PurposeId::P01,
        body: "添付します".to_owned(),
        thread_root: None,
        client_msg_id: key.map(ClientMsgId::from),
        attachments,
    }
}

fn attachment(name: &str, staged: &StagedUpload) -> NewAttachment {
    NewAttachment {
        name: name.to_owned(),
        staged: staged.id().clone(),
        origin_ref: None,
    }
}

#[test]
fn listed_reference_leads_to_the_same_bytes() {
    let mut f = fixture("roundtrip");
    // 1 回の書き込みに収まらない大きさにする。
    let large = b"0123456789abcdef".repeat(400_000);
    let (small, big, twin) = (f.stage(TEXT), f.stage(&large), f.stage(TEXT));
    let input = vec![
        attachment("メモ.txt", &small),
        attachment("big.txt", &big),
        attachment("同じ中身.txt", &twin),
    ];
    let posted = f.post(message(None, input)).expect("post");

    let listed = f.listed();
    assert_eq!(listed, [posted.attachments]);
    let [small, big, twin] = listed[0].as_slice() else {
        panic!("3 件ではない: {listed:?}");
    };
    assert_eq!(small.name, "メモ.txt");
    assert_eq!(small.mime, "text/plain");
    assert_eq!(small.size, TEXT.len() as u64);
    // `printf '合成の添付\n' | sha256sum` の値。
    assert_eq!(small.content_hash, EXPECTED_HASH);
    assert_eq!(big.size, large.len() as u64);
    assert_eq!(twin.content_hash, small.content_hash);
    assert_ne!(twin.attachment_id, small.attachment_id);
    assert_ne!(big.content_hash, small.content_hash);
    let read = |r: &AttachmentRef| f.vault.read(&WS.into(), &r.attachment_id).expect("read");
    assert_eq!(read(small), TEXT);
    assert_eq!(read(big), large);
    assert_eq!(f.files().len(), 3, "一時領域に残っている: {:?}", f.files());
}

const EXPECTED_HASH: &str =
    "sha256:52d4563af739129c7366c795f706c70556f3c1856d4c3b7081481d39b14d9645";

#[test]
fn serialized_message_has_no_internal_columns() {
    let mut f = fixture("json");
    let staged = f.stage(TEXT);
    let posted = f
        .post(message(None, vec![attachment("a.txt", &staged)]))
        .expect("post");
    let json = serde_json::to_value(&posted).expect("json");
    let mut keys: Vec<_> = json["attachments"][0]
        .as_object()
        .expect("object")
        .keys()
        .collect();
    keys.sort();
    assert_eq!(
        keys,
        ["attachment_id", "content_hash", "mime", "name", "size"]
    );
    assert_eq!(
        serde_json::from_value::<StoredMessage>(json).expect("読み戻せる"),
        posted
    );

    let bare = f.post(message(None, vec![])).expect("post");
    let json = serde_json::to_value(&bare).expect("json");
    assert!(json.get("attachments").is_none(), "{json}");
    assert_eq!(
        serde_json::from_value::<StoredMessage>(json).expect("読み戻せる"),
        bare
    );
}

#[test]
fn display_name_never_becomes_a_path() {
    let mut f = fixture("traversal");
    for name in ["../../escape", "/etc/passwd", "..", "a/b", "nul\0", ""] {
        let staged = f.stage(TEXT);
        let posted = f
            .post(message(None, vec![attachment(name, &staged)]))
            .expect("post");
        assert_eq!(posted.attachments[0].name, name);
    }
    let files = f.files();
    assert_eq!(files.len(), 6);
    for file in files {
        let name = file.strip_prefix("volume/workspaces/ws-a/attachments/");
        assert!(name.is_some_and(|n| n.starts_with("att-")), "{file}");
    }
}

#[test]
fn other_workspace_cannot_read_or_use_an_attachment() {
    let mut f = fixture("tenant");
    let staged = f.stage(TEXT);
    let posted = f
        .post(message(None, vec![attachment("a.txt", &staged)]))
        .expect("post");
    let id = &posted.attachments[0].attachment_id;
    let key = f.vault.row(&WS.into(), id).expect("row").storage_key;
    assert_eq!(key, format!("workspaces/{WS}/attachments/{id}"));

    let other = WorkspaceId::from("ws-b");
    assert!(f.vault.row(&other, id).is_none());
    let files = AttachmentStore::local(&f.root.join("volume")).expect("store");
    for guess in [id.as_str(), &key, &format!("../../{WS}/attachments/{id}")] {
        f.vault.read(&other, &guess.into()).expect_err("読めない");
        files.get("ws-b", guess).expect_err("読めない");
    }

    // 別の workspace で受け取った一時ファイルと、別の workspace の転送元は付けられない。
    let theirs = f.stage(TEXT);
    let mut input = message(None, vec![attachment("a.txt", &theirs)]);
    input.workspace_id = other.clone();
    assert!(matches!(
        f.post(input.clone()),
        Err(StoreError::InvalidReference { .. })
    ));
    let own = f.vault.stage(&other, None, TEXT).expect("stage");
    input.member_kind = MemberKind::Bot;
    input.attachments = vec![attachment("a.txt", &own)];
    input.attachments[0].origin_ref = Some(id.clone());
    assert!(matches!(
        f.post(input),
        Err(StoreError::InvalidReference { .. })
    ));
    assert!(f.store.messages(&other).is_empty());
}

#[test]
fn resend_is_idempotent_and_conflicts_on_different_attachments() {
    let mut f = fixture("resend");
    let (first, second) = (f.stage(TEXT), f.stage(b"second"));
    let input = vec![attachment("a.txt", &first), attachment("b.txt", &second)];
    let posted = f.post(message(Some("cm-1"), input)).expect("post");

    // 送り直しは、同じ中身を受け取り直してから届く。
    let (first, second, other) = (f.stage(TEXT), f.stage(b"second"), f.stage(b"other"));
    let (a, b) = (attachment("a.txt", &first), attachment("b.txt", &second));
    let resend = message(Some("cm-1"), vec![a.clone(), b.clone()]);
    assert_eq!(f.post(resend), Ok(posted));
    let forwarded = NewAttachment {
        origin_ref: Some("att-x".into()),
        ..b.clone()
    };
    let different = [
        vec![],
        vec![a.clone()],
        vec![b.clone(), a.clone()],
        vec![a.clone(), attachment("b.txt", &other)],
        vec![a.clone(), attachment("renamed.txt", &second)],
        vec![a, forwarded],
    ];
    for attachments in different {
        let resend = message(Some("cm-1"), attachments);
        assert_eq!(f.post(resend.clone()), Err(StoreError::Conflict));
    }
    drop((first, second, other));
    assert_eq!(f.listed().len(), 1);
    assert_eq!(f.files().len(), 2, "二重に保存されている: {:?}", f.files());
}

#[test]
fn origin_is_decided_by_the_server() {
    let mut f = fixture("origin");
    let pdf = b"%PDF-1.7\nxref\n0 1\ntrailer<</Encrypt<<>>>>\nstartxref\n9\n%%EOF";
    let staged = f.stage(pdf);
    let human = f
        .post(message(None, vec![attachment("a.pdf", &staged)]))
        .expect("post");
    let id = human.attachments[0].attachment_id.clone();
    let row = f.vault.row(&WS.into(), &id).expect("row");
    assert_eq!(row.origin_kind, OriginKind::HumanUpload);
    assert_eq!(row.encryption, Encryption::Encrypted);
    assert_eq!(row.message_id, human.message_id);

    let mut post_as = |kind, origin: Option<&AttachmentId>| {
        let staged = f.stage(pdf);
        let mut input = message(None, vec![attachment("a.pdf", &staged)]);
        input.member_kind = kind;
        input.attachments[0].origin_ref = origin.cloned();
        let posted = f.post(input)?;
        let id = posted.attachments[0].attachment_id.clone();
        Ok((f.vault.row(&WS.into(), &id).expect("row").origin_kind, id))
    };
    let refused = Err(StoreError::InvalidReference {
        column: "origin_ref",
    });
    assert_eq!(post_as(MemberKind::Human, Some(&id)), refused);
    let (kind, forward) = post_as(MemberKind::Bot, Some(&id)).expect("転送");
    assert_eq!(kind, OriginKind::BotForward);
    let (kind, _) = post_as(MemberKind::ExternalAgent, None).expect("新規");
    assert_eq!(kind, OriginKind::BotNew);
    // 転送元は人のアップロードに限る。
    assert_eq!(post_as(MemberKind::Bot, Some(&forward)), refused);
}

#[test]
fn failed_move_leaves_no_message_and_no_file() {
    let mut f = fixture("move");
    let (first, second, again) = (f.stage(TEXT), f.stage(b"second"), f.stage(TEXT));
    // 2 件目だけ、移す前に一時ファイルを失わせる。
    let lost = f
        .files()
        .into_iter()
        .find(|p| p.contains(second.id().0.as_str()));
    std::fs::remove_file(f.root.join(lost.expect("一時ファイル"))).expect("remove");
    let input = vec![attachment("a.txt", &first), attachment("b.txt", &second)];
    assert_eq!(
        f.post(message(Some("cm-1"), input)),
        Err(StoreError::Unavailable)
    );
    drop((first, second));
    assert!(f.listed().is_empty());
    // 残るのは、まだ使っていない一時ファイルだけ。
    assert_eq!(f.files().len(), 1);
    assert!(f.files()[0].contains(again.id().0.as_str()));

    // 片付けの後の容量は、実際に残っているファイルに合わせる。
    let left = f.root.join("volume/workspaces/ws-a/attachments/left");
    let left = std::fs::File::create(left).expect("create");
    let free = TEXT.len() as u64 + 1;
    left.set_len(10 * 1024 * 1024 * 1024 - free)
        .expect("set_len");
    f.post(message(Some("cm-1"), vec![attachment("a.txt", &again)]))
        .expect("送り直せる");
    drop(again);
    let over = f.vault.stage(&WS.into(), Some(2), &b"xy"[..]);
    assert_eq!(over.err(), Some(StageError::QuotaExceeded));
    f.stage(b"x");
}

#[test]
fn comparison_without_stored_bytes_only_confirms_a_resend() {
    let mut f = fixture("comparison");
    let compare = |f: &Fixture, bytes: &[u8]| {
        let staged = f.vault.stage_for_comparison(&WS.into(), bytes);
        staged.expect("compare")
    };
    let staged = f.stage(TEXT);
    let first = f.post(message(Some("cm-1"), vec![attachment("a.txt", &staged)]));
    drop(staged);
    let (same, other) = (compare(&f, TEXT), compare(&f, b"other"));
    assert_eq!(f.files().len(), 1, "比べるための中身が残っている");
    let mut post = |key, staged| f.post(message(Some(key), vec![attachment("a.txt", staged)]));
    assert!(first.is_ok());
    assert_eq!(post("cm-1", &same), first);
    assert_eq!(post("cm-1", &other), Err(StoreError::Conflict));
    // 中身が無いので、新しい発言にはならない。
    assert_eq!(post("cm-2", &same), Err(StoreError::Unavailable));
    assert_eq!(f.listed().len(), 1);
    drop((same, other));
    assert_eq!(f.files().len(), 1);
    let over = std::io::Read::take(std::io::repeat(b'a'), MAX_ATTACHMENT_BYTES + 1);
    let over = f.vault.stage_for_comparison(&WS.into(), over);
    assert_eq!(over.err(), Some(StageError::TooLarge));
}

/// 保存先の、次の確定の壊れ方。
#[derive(Debug, Clone, Copy, Default, PartialEq)]
enum Fault {
    #[default]
    None,
    /// 確定せずに失敗する。
    Lost,
    /// 確定したが、失敗に見える。
    Unknown,
}

/// 確定を求められた内容と、確定した内容を覚える保存先。
#[derive(Debug, Default)]
struct LogState {
    tried: Vec<SavedChat>,
    saved: Option<SavedChat>,
    fault: Fault,
}

#[derive(Debug, Clone, Default)]
struct Log(Arc<Mutex<LogState>>);

impl ChatPersistence for Log {
    fn load(&self, _: &WorkspaceId) -> Result<Option<SavedChat>, PersistError> {
        Ok(self.0.lock().unwrap().saved.clone())
    }
    fn save(&self, chat: &SavedChat) -> Result<(), PersistError> {
        let mut log = self.0.lock().unwrap();
        log.tried.push(chat.clone());
        if log.fault != Fault::Lost {
            log.saved.get_or_insert(chat.clone()).messages = chat.messages.clone();
        }
        match log.fault {
            Fault::None => Ok(()),
            _ => Err(PersistError("fault".to_owned())),
        }
    }
}

#[test]
fn failed_commit_leaves_no_reference() {
    let mut f = fixture("commit");
    let log = Log::default();
    f.store
        .attach_persistence(Box::new(log.clone()))
        .expect("attach");
    log.0.lock().unwrap().fault = Fault::Lost;
    let staged = f.stage(TEXT);
    let input = message(Some("cm-1"), vec![attachment("a.txt", &staged)]);
    assert_eq!(f.post(input), Err(StoreError::Unavailable));

    // 確定を求めた時点で、ファイルはもう不変 key にある。
    let tried = log.0.lock().unwrap().tried.last().unwrap().messages[0].attachments[0].clone();
    assert!(f.files()[0].ends_with(&format!("attachments/{}", tried.attachment_id)));
    assert!(f.listed().is_empty());
    f.vault
        .read(&WS.into(), &tried.attachment_id)
        .expect_err("確定していない添付は読めない");

    log.0.lock().unwrap().fault = Fault::None;
    let staged = f.stage(TEXT);
    let input = message(Some("cm-1"), vec![attachment("a.txt", &staged)]);
    f.post(input).expect("送り直せる");
    assert_eq!(f.listed().len(), 1);
}

#[test]
fn resend_after_an_unknown_commit_returns_the_saved_attachment() {
    let mut f = fixture("unknown");
    let log = Log::default();
    f.store
        .attach_persistence(Box::new(log.clone()))
        .expect("attach");
    log.0.lock().unwrap().fault = Fault::Unknown;
    let staged = f.stage(TEXT);
    let input = message(Some("cm-1"), vec![attachment("a.txt", &staged)]);
    assert_eq!(f.post(input), Err(StoreError::Unavailable));

    log.0.lock().unwrap().fault = Fault::None;
    let staged = f.stage(TEXT);
    let input = message(Some("cm-1"), vec![attachment("a.txt", &staged)]);
    let saved = f.post(input).expect("確定済みの発言を返す");
    assert_eq!(f.listed(), vec![saved.attachments.clone()]);
    let id = &saved.attachments[0].attachment_id;
    assert_eq!(f.vault.read(&WS.into(), id).expect("read"), TEXT);
}

#[test]
fn files_left_on_the_volume_count_against_the_workspace_quota() {
    let mut f = fixture("quota");
    let volume = f.root.join("volume");
    let files = volume.join("workspaces/ws-a/attachments");
    std::fs::create_dir_all(&files).expect("create_dir_all");
    // 前のプロセスが残した大きなファイル（中身を書かず、大きさだけを持たせる）。
    let old = std::fs::File::create(files.join("old")).expect("create");
    old.set_len(10 * 1024 * 1024 * 1024 - 14).expect("set_len");
    let log = Log::default();
    f.store
        .attach_persistence(Box::new(log.clone()))
        .expect("attach");
    log.0.lock().unwrap().fault = Fault::Lost;
    let staged = f.stage(b"text");
    let input = message(None, vec![attachment("a.txt", &staged)]);
    assert_eq!(f.post(input), Err(StoreError::Unavailable));
    assert!(std::fs::read_dir(volume.join("staging/ws-a")).is_ok_and(|d| d.count() == 0));

    // 発言を確定できなかった添付も、開き直した後も数える。
    let reopened = Arc::new(AttachmentVault::open(&volume, ALLOWED).expect("reopen"));
    for vault in [&f.vault, &reopened] {
        let stage = |bytes: &[u8]| {
            let staged = vault.stage(&WS.into(), Some(bytes.len() as u64), bytes);
            staged.map(drop)
        };
        assert_eq!(stage(b"12345678901"), Err(StageError::QuotaExceeded));
        assert_eq!(stage(b"1234567890"), Ok(()));
    }
}

#[test]
fn store_without_attachment_storage_refuses_attachments() {
    let f = fixture("unattached");
    let staged = f.stage(TEXT);
    let mut store = DataStore::new();
    let input = message(None, vec![attachment("a.txt", &staged)]);
    assert_eq!(store.post_message(input, 1), Err(StoreError::Unavailable));
    assert!(store.messages(&WS.into()).is_empty());
}
