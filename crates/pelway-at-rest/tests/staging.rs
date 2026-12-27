//! 添付の受け取りと検査（#458）。

use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::sync::Arc;

use pelway_at_rest::vault::{
    AttachmentVault, Encryption, MAX_ATTACHMENT_BYTES, StageError, StagedUpload,
};

const WS: &str = "ws-a";
const TEXT: &[u8] = "合成の添付\n".as_bytes();
const ALLOWED: &[&str] = &["text/plain", "application/pdf", "application/zip"];

struct Fixture {
    root: PathBuf,
    vault: Arc<AttachmentVault>,
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

fn fixture(label: &str) -> Fixture {
    let root = std::env::temp_dir().join(format!("pelway-staging-{label}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(root.join("volume")).expect("temp root");
    let vault = Arc::new(AttachmentVault::open(&root.join("volume"), ALLOWED).expect("vault"));
    Fixture { root, vault }
}

impl Fixture {
    fn stage(&self, bytes: &[u8]) -> StagedUpload {
        let len = Some(bytes.len() as u64);
        self.vault.stage(&WS.into(), len, bytes).expect("stage")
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
                    out.push(relative.to_string_lossy().into_owned());
                }
            }
        }
        let mut out = Vec::new();
        walk(&self.root, &self.root, &mut out);
        out
    }
}

#[test]
fn staged_content_is_measured_from_the_received_bytes() {
    let f = fixture("facts");
    // 1 回の書き込みに収まらない大きさにする。
    let large = b"0123456789abcdef".repeat(400_000);
    let big = f.stage(&large);
    assert_eq!(big.content().size, large.len() as u64);
    let on_disk = std::fs::read(f.root.join(&f.files()[0])).expect("read");
    assert_eq!(on_disk, large);

    let (first, twin) = (f.stage(TEXT), f.stage(TEXT));
    assert_eq!(first.content().mime, "text/plain");
    assert_eq!(first.content().size, TEXT.len() as u64);
    assert_eq!(first.content().encryption, Encryption::Plain);
    // `printf '合成の添付\n' | sha256sum` の値。
    let expected = "sha256:52d4563af739129c7366c795f706c70556f3c1856d4c3b7081481d39b14d9645";
    assert_eq!(first.content().content_hash, expected);
    assert_eq!(twin.content().content_hash, expected);
    assert_ne!(big.content().content_hash, expected);
}

#[test]
fn staged_upload_is_removed_when_unused() {
    let f = fixture("staging");
    let staged = f.stage(TEXT);
    let files = f.files();
    assert_eq!(files.len(), 1);
    assert!(files[0].starts_with("volume/staging/ws-a/"), "{files:?}");
    drop(staged);
    assert_eq!(f.files(), [""; 0]);

    // 前のプロセスが残した一時ファイルは、開き直したときに消える。
    std::mem::forget(f.stage(TEXT));
    assert_eq!(f.files().len(), 1);
    AttachmentVault::open(&f.root.join("volume"), ALLOWED).expect("reopen");
    assert_eq!(f.files(), [""; 0]);
}

/// `ok` バイトを返した後に切れる接続。
struct Broken {
    ok: u64,
}

impl Read for Broken {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if self.ok == 0 {
            return Err(io::ErrorKind::ConnectionReset.into());
        }
        let n = io::repeat(b'a').take(self.ok).read(buf)?;
        self.ok -= n as u64;
        Ok(n)
    }
}

#[test]
fn interrupted_or_mislabelled_uploads_leave_nothing() {
    let f = fixture("interrupted");
    let ws = WS.into();
    // 6MiB は、1 回目の書き込みが済んだ後に切れる大きさ。
    for ok in [3, 6 * 1024 * 1024] {
        let err = f.vault.stage(&ws, None, Broken { ok }).unwrap_err();
        assert_eq!(err, StageError::Interrupted);
    }
    for declared in [1, 1_000] {
        let err = f.vault.stage(&ws, Some(declared), TEXT).unwrap_err();
        assert_eq!(err, StageError::LengthMismatch, "{declared}");
    }
    assert_eq!(f.files(), [""; 0]);
}

#[test]
fn oversized_uploads_are_refused() {
    let f = fixture("oversized");
    let ws = WS.into();
    let bytes = |len| io::repeat(b'a').take(len);
    f.vault
        .stage(&ws, None, bytes(MAX_ATTACHMENT_BYTES))
        .expect("上限ちょうどは受け付ける");

    let mut rest = bytes(MAX_ATTACHMENT_BYTES + 1_000);
    let err = f.vault.stage(&ws, None, &mut rest).unwrap_err();
    assert_eq!(err, StageError::TooLarge);
    assert_eq!(rest.limit(), 999, "上限を超えた所で読むのをやめる");

    let mut unread = bytes(MAX_ATTACHMENT_BYTES + 1);
    let declared = Some(MAX_ATTACHMENT_BYTES + 1);
    let err = f.vault.stage(&ws, declared, &mut unread).unwrap_err();
    assert_eq!(err, StageError::TooLarge);
    assert_eq!(unread.limit(), MAX_ATTACHMENT_BYTES + 1, "読む前に断る");
    assert_eq!(f.files(), [""; 0]);
}

#[test]
fn unlisted_types_are_refused() {
    let f = fixture("types");
    let zip = zip(&[0]);
    let refused: [&[u8]; 20] = [
        b"",
        b"\x89PNG\r\n\x1a\nrest",
        b"\x7fELF\x02\x01\x01",
        b"text with nul\0",
        b"\x83\x65\x83\x58\x83\x67",
        // 読み解かないと内容が決まらない、文字の形式。
        b"<!DOCTYPE html><p>x</p>",
        b"\xef\xbb\xbf \n<svg xmlns='http://www.w3.org/2000/svg'/>",
        b"<?xml version='1.0'?><a/>",
        b"{\\rtf1 x}",
        b"{\"a\": \"\\u0042\"}\n",
        b"[1]\n[2]\n",
        b"\"\\u0042\"",
        b"<_a>&#66;</_a>",
        "<名前/>".as_bytes(),
        // 途中で切れたか、構造を読めないもの。
        &zip[..zip.len() - 1],
        &zip[..zip.len() - 30],
        b"PK\x03\x04\x14\0\0\0rest",
        b"%PDF-1.7 trailer << /Size 1 >>",
        b"%PDF-1.7\nstartxref\n9999\n%%EOF",
        b"%PDF-1.7\nxref\n0 1\ntrailer << /Size 1\nstartxref\n9\n%%EOF",
    ];
    for bytes in refused {
        let err = f.vault.stage(&WS.into(), None, bytes).unwrap_err();
        assert_eq!(err, StageError::UnsupportedType, "{bytes:?}");
    }
    assert_eq!(f.files(), [""; 0]);
}

#[test]
fn text_that_only_resembles_markup_is_accepted() {
    let f = fixture("prose");
    for text in [
        "",
        "< 3 件",
        "<3 件",
        "42",
        "\"引用\" で始まる",
        "[2026-12-27] 開始",
        "{名前} さんへ",
        "本文 <b>",
    ] {
        let text = format!("{text}\n");
        assert_eq!(f.stage(text.as_bytes()).content().mime, "text/plain");
    }
}

/// 項目ごとの汎用フラグを指定した ZIP。中身は空。
fn zip(flags: &[u8]) -> Vec<u8> {
    let (mut out, mut directory) = (Vec::new(), Vec::new());
    for flag in flags {
        let offset = u32::try_from(out.len()).expect("offset").to_le_bytes();
        out.extend(b"PK\x03\x04\x14\0");
        out.extend([&[*flag][..], &[0; 19], b"\x01\0\0\0a"].concat());
        directory.extend(b"PK\x01\x02\x14\0\x14\0");
        directory.extend([&[*flag][..], &[0; 19], b"\x01\0", &[0; 12], &offset, b"a"].concat());
    }
    let count = [u8::try_from(flags.len()).expect("count"), 0];
    let sizes = [directory.len(), out.len()].map(|n| u32::try_from(n).expect("size").to_le_bytes());
    out.extend(directory);
    out.extend(b"PK\x05\x06\0\0\0\0");
    out.extend([&count[..], &count, &sizes[0], &sizes[1], b"\x02\0ok"].concat());
    out
}

/// 本文 `body` の後に、相互参照の部分 `xref` を置いた PDF。
fn pdf(body: &str, xref: &str) -> Vec<u8> {
    let head = format!("%PDF-1.7\n{body}\n");
    format!("{head}{xref}\nstartxref\n{}\n%%EOF\n", head.len()).into_bytes()
}

#[test]
fn encryption_is_read_from_the_structure() {
    use Encryption::{Encrypted, Plain};
    let f = fixture("encryption");
    let table = |dict: &str| format!("xref\n0 1\n0000000000 65535 f \ntrailer\n<< {dict} >>");
    let cases = [
        (zip(&[0]), Plain),
        (zip(&[0, 1]), Encrypted),
        (zip(&[1, 0]), Encrypted),
        (pdf("(/Encrypt 5 0 R)", &table("/Size 1")), Plain),
        (
            pdf(
                "",
                &table("/Info << /Encrypt 1 >> /A [/Encrypt] /B /Encrypt /C (\\)/Encrypt 1)"),
            ),
            Plain,
        ),
        (pdf("", &table("/Size 1 /Encrypt 5 0 R")), Encrypted),
        (
            pdf("", &table("/ID [<00><00>] % x\n/Encr#79pt<</V 4>>")),
            Encrypted,
        ),
        (pdf("", "7 0 obj <</Type/XRef/Size 1>> stream"), Plain),
        (
            pdf("", "7 0 obj <</Type/XRef/Encrypt 5 0 R>> stream"),
            Encrypted,
        ),
    ];
    for (bytes, expected) in cases {
        let staged = f.stage(&bytes);
        let shown = String::from_utf8_lossy(&bytes);
        assert_eq!(staged.content().encryption, expected, "{shown}");
    }

    let not_xref = pdf("", "7 0 obj <</Type/Page/Size 1>> endobj");
    // 2 件目の暗号化した項目を、件数に数えない ZIP。末尾の記録は 24 バイト。
    let mut uncounted = zip(&[0, 1]);
    let end = uncounted.len() - 24;
    uncounted[end + 8] = 1;
    uncounted[end + 10] = 1;
    // 中央ディレクトリと末尾の記録の間に、どこからも指されないバイトがある ZIP。
    let mut shifted = zip(&[0]);
    shifted.insert(shifted.len() - 24, 0);
    for bytes in [not_xref, uncounted, shifted] {
        let err = f.vault.stage(&WS.into(), None, &bytes[..]).unwrap_err();
        assert_eq!(err, StageError::UnsupportedType);
    }
}

#[test]
fn unsafe_workspace_ids_are_refused() {
    let f = fixture("traversal");
    for ws in ["../ws-b", "..", ""] {
        let err = f.vault.stage(&ws.into(), None, TEXT).unwrap_err();
        assert!(matches!(err, StageError::Storage(_)), "{ws}: {err:?}");
    }
    assert_eq!(f.files(), [""; 0]);
}
