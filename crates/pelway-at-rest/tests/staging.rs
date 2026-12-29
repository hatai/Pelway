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
    let [size, start, zip64_at] = [directory.len(), out.len(), out.len() + directory.len()]
        .map(|n| u32::try_from(n).expect("size").to_le_bytes());
    out.extend(directory);
    let count = u16::try_from(flags.len()).unwrap_or(u16::MAX).to_le_bytes();
    if flags.len() > usize::from(u16::MAX) {
        let count = (flags.len() as u64).to_le_bytes();
        out.extend(b"PK\x06\x06\x2c\0\0\0\0\0\0\0\x2d\0\x2d\0\0\0\0\0\0\0\0\0");
        out.extend([&count[..], &count, &size, &[0; 4], &start, &[0; 4]].concat());
        out.extend([b"PK\x06\x07\0\0\0\0", &zip64_at[..], &[0; 4], b"\x01\0\0\0"].concat());
    }
    out.extend(b"PK\x05\x06\0\0\0\0");
    out.extend([&count[..], &count, &size, &start, b"\x02\0ok"].concat());
    out
}

/// `a`（平文）と `b`（ZipCrypto。合成の合言葉）を持つ、実際に展開できる ZIP。
const MIXED_ZIP: &[u8] =
    b"PK\x03\x04\x14\0\0\0\0\0\0\0!\0\xcfb \x19\x05\0\0\0\x05\0\0\0\x01\0\0\0aplainPK\x03\x04\
    \x14\0\x01\0\0\0\0\0!\0\xbd\xe9]\x88\x12\0\0\0\x06\0\0\0\x01\0\0\0b\x89_\xb8E\x1c0\xa5u\
    \xea\x95E\xc0\x5c\x87\xad\xa6<rPK\x01\x02\x14\0\x14\0\0\0\0\0\0\0!\0\xcfb \x19\x05\0\0\0\
    \x05\0\0\0\x01\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0aPK\x01\x02\x14\0\x14\0\x01\0\0\0\0\0!\0\
    \xbd\xe9]\x88\x12\0\0\0\x06\0\0\0\x01\0\0\0\0\0\0\0\0\0\0\0\0\0$\0\0\0bPK\x05\x06\0\0\0\
    \0\x02\0\x02\0^\0\0\0U\0\0\0\0\0";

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
    let xref_stream = |dict: &str| {
        let body = "stream\n\0\0\0\0\nendstream\nendobj";
        format!("7 0 obj <</Type/XRef/Size 1/W[1 2 1]/Length 4{dict}>> {body}")
    };
    // 件数が 65,535 を超え、ZIP64 の記録が付く ZIP。最後の 1 件だけ暗号化している。
    let many = zip(&[vec![0; 65_535], vec![1]].concat());
    // 1 件目の大きさを、ローカルヘッダーではなく中身の後ろに書くと示す ZIP。
    let mut streamed = MIXED_ZIP.to_vec();
    streamed[6] = 8;
    streamed[18..26].fill(0);
    // 同じく、ZIP64 の追加の欄に書くと示す ZIP。
    let mut extended = MIXED_ZIP.to_vec();
    extended[18..26].fill(0xff);
    // 中央ディレクトリの大きさと位置も、ZIP64 の記録にだけ書いた ZIP。
    let mut deferred = many.clone();
    let old_end = many.len() - 24;
    deferred[old_end + 12..old_end + 20].fill(0xff);
    // 改訂が 2 つある PDF。
    let revised = |old: &str, new: &str| {
        let old = String::from_utf8(pdf("", &table(old))).expect("ascii");
        pdf(&old, &table(new))
    };
    let cases = [
        (deferred, Encrypted),
        (revised("/Size 1 /Encrypt 5 0 R", "/Size 1"), Plain),
        (revised("/Size 1", "/Size 1 /Encrypt 5 0 R"), Encrypted),
        (zip(&[]), Plain),
        (zip(&[0]), Plain),
        (zip(&[0, 1]), Encrypted),
        (zip(&[1, 0]), Encrypted),
        (MIXED_ZIP.to_vec(), Encrypted),
        (streamed, Encrypted),
        (extended, Encrypted),
        (many.clone(), Encrypted),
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
        (pdf("", &table("/Encrypt null /Size 1")), Plain),
        (pdf("", &xref_stream("")), Plain),
        (pdf("", &xref_stream("/Encrypt 5 0 R")), Encrypted),
    ];
    for (bytes, expected) in cases {
        let staged = f.stage(&bytes);
        let shown = String::from_utf8_lossy(&bytes);
        assert_eq!(staged.content().encryption, expected, "{shown}");
    }

    let changed = |at: usize, value: u8| {
        let mut bytes = MIXED_ZIP.to_vec();
        assert_ne!(bytes[at], value);
        bytes[at] = value;
        bytes
    };
    let end = MIXED_ZIP.len() - 22;
    // 中央ディレクトリと末尾の記録の間に、どこからも指されないバイトがある ZIP。
    let mut shifted = MIXED_ZIP.to_vec();
    shifted.insert(end, 0);
    let mut uncounted = changed(end + 8, 1);
    uncounted[end + 10] = 1;
    // 2 件目の中身の大きさが、中央ディレクトリまではみ出す ZIP。
    let mut overlong = changed(end - 47 + 20, 0xff);
    overlong[36 + 18] = 0xff;
    let mut unfinished = pdf("", &table("/Size 1"));
    unfinished.truncate(unfinished.len() - "%%EOF\n".len());
    let mut unended = pdf("", &table("/Size 1"));
    unended.extend_from_slice(b"x");
    let eof = unended.len() - 2;
    unended.remove(eof);
    // ZIP64 の終端の記録と食い違う、従来の終端の記録。どちらを使うかは、読む道具で分かれる。
    // 手前の 5 つは、ZIP64 の記録の印と分割の番号、その位置を書いた記録の分割の番号と総数。
    let fields = [0, 16, 20, 56 + 4, 56 + 16, 80, 82, 84, 86, 88, 92];
    let disagreeing = fields.map(|field| {
        let mut bytes = many.clone();
        bytes[old_end - 76 + field] ^= 1;
        bytes
    });
    // どちらの記録も 2 つ目の分割を示す ZIP。
    let mut split = many.clone();
    split[old_end - 76 + 16] = 1;
    split[old_end + 4] = 1;
    // ZIP64 の終端の記録と、その位置を書いた記録の間に、どこからも指されないバイトがある ZIP。
    let mut detached = many;
    detached.insert(old_end - 20, 0);
    let refused = [
        shifted,
        detached,
        split,
        // 2 件目の、暗号化した項目を件数に数えない。
        uncounted,
        // 分割された書庫。
        changed(end + 4, 1),
        // ローカルヘッダーの、2 件目の印と、1 件目の暗号化のフラグ。
        changed(36 + 3, 0),
        changed(6, 1),
        // ローカルヘッダーの、1 件目の圧縮の方式・圧縮後と圧縮前の大きさ・名前。
        changed(8, 8),
        changed(18, 4),
        changed(22, 4),
        changed(30, b'b'),
        overlong,
        unfinished,
        unended,
        pdf("", &table("/Size 1 /Encrypt")),
        // 開きと閉じが対応しない辞書。
        pdf("", &table("/Size 1 ] /Encrypt 5 0 R")),
        pdf("", &table("/A [ >> /Encrypt 5 0 R")),
        pdf("", &table("/Size 1 >(/Encrypt 5 0 R)")),
        pdf("", &table("/Encrypt [5 0 R]")),
        pdf("", &table("/Encrypt /Standard")),
        pdf("", &table("/Encrypt (5) 0 R")),
        pdf("", &table("/Encrypt 5 0 /Size")),
        pdf("", "7 0 obj <</Type/Page/Size 1>> stream"),
        pdf("", "7 0 obj <</Type/XRef/Size 1>> endobj"),
        pdf("", &xref_stream("").replace("/Length 4", "")),
        pdf("", &xref_stream("").replace("/Length 4", "/Length 9")),
        pdf("", &xref_stream("").replace("endobj", "")),
    ];
    for bytes in refused.into_iter().chain(disagreeing) {
        let result = f.vault.stage(&WS.into(), None, &bytes[..]);
        let end = String::from_utf8_lossy(&bytes[bytes.len().saturating_sub(200)..]);
        assert_eq!(result.err(), Some(StageError::UnsupportedType), "{end}");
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

#[test]
fn files_on_the_volume_count_against_the_workspace_quota() {
    let f = fixture("quota");
    let files = f.root.join("volume/workspaces/ws-a/attachments");
    std::fs::create_dir_all(&files).expect("create_dir_all");
    // 前のプロセスが残した大きなファイル（中身を書かず、大きさだけを持たせる）。
    let old = std::fs::File::create(files.join("old")).expect("create");
    old.set_len(10 * 1024 * 1024 * 1024 - 10).expect("set_len");
    let stage = |ws: &str, bytes: &[u8]| {
        let staged = f.vault.stage(&ws.into(), Some(bytes.len() as u64), bytes);
        staged.map(drop)
    };
    assert_eq!(stage(WS, b"12345678901"), Err(StageError::QuotaExceeded));
    assert_eq!(stage(WS, b"1234567890"), Ok(()));
    assert_eq!(stage("ws-b", b"12345678901"), Ok(()));
}
