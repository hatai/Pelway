//! Bot 発言に付く添付の出口検査（reply-guard）の検査器（#454）。
//!
//! 仕様の正本: `docs/technical.md`「AI発言の出口検査（reply-guard）（提案）」と
//! 「添付の保存（提案）」。このモジュールは添付 1 件の検査だけを行う純粋な部品で、
//! 発言パイプラインへの接続・権限の確認・監査ログへの記録は行わない。

use sha2::{Digest, Sha256};

use crate::reply_guard::{
    ReplyGuardReason, ReplyGuardSettings, ReplyGuardVerdict, check_reply_body,
};

pub mod thresholds {
    /// 添付全体をメモリーに保持せず、接続側が上限 + 1 バイトで受信を打ち切れるようにするための上限。
    pub const ATTACHMENT_CONTENT_MAX_BYTES: usize = 1024 * 1024;
}

/// サーバーが受領バイト列から判定した暗号化の区分。投稿者の申告ではない。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardAttachmentEncryption {
    Plain,
    Encrypted,
}

/// サーバーが決めた添付の原提供元。投稿者の申告ではない。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardAttachmentOrigin<'a> {
    HumanUpload,
    BotNew,
    /// Bot が人のアップロードを転送する添付。`original_content_hash` は元の添付行に保存された
    /// `sha256:<64桁のhex>` で、同じ workspace・権限・source scope の確認は接続側（#461）が済ませる。
    BotForward {
        original_content_hash: &'a str,
    },
}

/// 添付 1 件の入力。`bytes` は受領バイト列（Pelway が保存時暗号化する前）で、
/// `mime`・`encryption`・`origin` はサーバーが決めた属性。`name` は表示名。
/// 接続側がメモリーを抑えて受信するときも、上限ちょうどで切り詰めず上限 + 1 バイト
/// までを渡す（超過を `bytes` の長さから判別するため）。
#[derive(Clone, Copy, PartialEq, Eq)]
pub struct ReplyGuardAttachmentInput<'a> {
    pub name: &'a str,
    pub bytes: &'a [u8],
    pub mime: &'a str,
    pub encryption: ReplyGuardAttachmentEncryption,
    pub origin: ReplyGuardAttachmentOrigin<'a>,
}

impl std::fmt::Debug for ReplyGuardAttachmentInput<'_> {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(
            f,
            "ReplyGuardAttachmentInput {{ name: <{} bytes>, bytes: <{} bytes>, mime: {:?}, encryption: {:?}, origin: {:?} }}",
            self.name.len(),
            self.bytes.len(),
            self.mime,
            self.encryption,
            self.origin
        )
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardAttachmentNote {
    ContentInspectionOmitted,
}

impl ReplyGuardAttachmentNote {
    /// 注記を表す固定値。添付の中身を含まない。
    #[must_use]
    pub fn code(self) -> &'static str {
        match self {
            Self::ContentInspectionOmitted => "attachment.content_inspection_omitted",
        }
    }
}

/// 添付を止める理由。どの値も添付や表示名の中身を含まない。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardAttachmentBlock {
    TooLarge,
    UnreadableContent,
    EncryptedBotNew,
    EncryptedForwardHashMismatch,
    Name(ReplyGuardReason),
    Content(ReplyGuardReason),
}

impl ReplyGuardAttachmentBlock {
    #[must_use]
    pub fn code(self) -> &'static str {
        match self {
            Self::TooLarge => "attachment.too_large",
            Self::UnreadableContent => "attachment.unreadable_content",
            Self::EncryptedBotNew => "attachment.encrypted_bot_new",
            Self::EncryptedForwardHashMismatch => "attachment.encrypted_forward_hash_mismatch",
            Self::Name(reason) | Self::Content(reason) => reason.pattern.code(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardAttachmentVerdict {
    Allow,
    AllowWithNote(ReplyGuardAttachmentNote),
    Block(ReplyGuardAttachmentBlock),
}

/// 添付を検査する。I/O を持たず、判定は入力だけで決まる。
///
/// 判定順は大きさ → 表示名 → 暗号化の扱い → 内容の取り出しと本文検査。大きさの
/// 上限を超えた入力は、内容を UTF-8 として読む前に止める。暗号化添付でも表示名は
/// 平文なので、注記付きで通す判定の前に検査する。
#[must_use]
pub fn check_reply_attachment(
    input: &ReplyGuardAttachmentInput<'_>,
    settings: &ReplyGuardSettings,
) -> ReplyGuardAttachmentVerdict {
    if input.bytes.len() > thresholds::ATTACHMENT_CONTENT_MAX_BYTES {
        return ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::TooLarge);
    }
    if let ReplyGuardVerdict::Block(reason) = check_reply_body(input.name, settings) {
        return ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::Name(reason));
    }
    if input.encryption == ReplyGuardAttachmentEncryption::Encrypted {
        return match input.origin {
            ReplyGuardAttachmentOrigin::HumanUpload => ReplyGuardAttachmentVerdict::AllowWithNote(
                ReplyGuardAttachmentNote::ContentInspectionOmitted,
            ),
            ReplyGuardAttachmentOrigin::BotNew => {
                ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::EncryptedBotNew)
            }
            ReplyGuardAttachmentOrigin::BotForward {
                original_content_hash,
            } => {
                if sha256_content_hash(input.bytes).as_str() == original_content_hash {
                    ReplyGuardAttachmentVerdict::AllowWithNote(
                        ReplyGuardAttachmentNote::ContentInspectionOmitted,
                    )
                } else {
                    ReplyGuardAttachmentVerdict::Block(
                        ReplyGuardAttachmentBlock::EncryptedForwardHashMismatch,
                    )
                }
            }
        };
    }
    let Some(text) = extract_text(input.bytes, input.mime) else {
        return ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::UnreadableContent);
    };
    match check_reply_body(text, settings) {
        ReplyGuardVerdict::Allow => ReplyGuardAttachmentVerdict::Allow,
        ReplyGuardVerdict::Block(reason) => {
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::Content(reason))
        }
    }
}

fn sha256_content_hash(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    let digest = hasher.finalize();
    let mut out = String::new();
    out.push_str("sha256:");
    for b in digest {
        out.push(char::from(HEX[usize::from(b >> 4)]));
        out.push(char::from(HEX[usize::from(b & 0x0f)]));
    }
    out
}

const HEX: &[u8; 16] = b"0123456789abcdef";

/// 検査対象のテキストとして取り出す。UTF-8 と NUL の無いことを確かめる。
///
/// 取り出せる形式は `text/*` と、テキストとして意味が決まる JSON・XML・shell 等の
/// application 系に限る。UTF-16 など UTF-8 以外の charset は復号しないため、
/// 誤読して検査をすり抜けないよう取り出し失敗として扱う。
fn extract_text<'a>(bytes: &'a [u8], mime: &str) -> Option<&'a str> {
    if !is_textual_mime(mime) || !charset_is_utf8(mime) {
        return None;
    }
    let text = std::str::from_utf8(bytes).ok()?;
    if text.contains('\0') {
        return None;
    }
    Some(text)
}

fn is_textual_mime(mime: &str) -> bool {
    let media_type = mime.split(';').next().unwrap_or_default().trim();
    let bytes = media_type.as_bytes();
    if bytes.len() >= 5 && bytes[..5].eq_ignore_ascii_case(b"text/") {
        return true;
    }
    let lower = media_type.to_ascii_lowercase();
    TEXTUAL_APPLICATION_TYPES.contains(&lower.as_str())
        || has_textual_suffix(&lower, "+json")
        || has_textual_suffix(&lower, "+xml")
}

const TEXTUAL_APPLICATION_TYPES: [&str; 10] = [
    "application/json",
    "application/xml",
    "application/yaml",
    "application/x-yaml",
    "application/toml",
    "application/sql",
    "application/javascript",
    "application/x-javascript",
    "application/x-sh",
    "application/x-shellscript",
];

fn has_textual_suffix(media_type: &str, suffix: &str) -> bool {
    media_type
        .strip_suffix(suffix)
        .is_some_and(|base| base.contains('/'))
}

fn charset_is_utf8(mime: &str) -> bool {
    for param in mime.split(';').skip(1) {
        let Some((name, value)) = param.split_once('=') else {
            if param.trim().eq_ignore_ascii_case("charset") {
                return false;
            }
            continue;
        };
        if name.trim().eq_ignore_ascii_case("charset") {
            let value = value.trim().trim_matches('"');
            if !value.eq_ignore_ascii_case("utf-8") && !value.eq_ignore_ascii_case("utf8") {
                return false;
            }
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::reply_guard::{ReplyGuardClass, ReplyGuardPattern};

    const ENCRYPTED_BYTES: &[u8] = b"encrypted-test-payload";
    const ENCRYPTED_HASH: &str =
        "sha256:3ab2f3790f916bd37e3be62d6861dcdd4989abc69b415569b93150dfc72c4a9e";
    const CHANGED_HASH: &str =
        "sha256:7bc6fff214a9cded271faef84ca3d69afa1d37fa326cf23788d1b878251f8e6d";

    fn strict() -> ReplyGuardSettings {
        ReplyGuardSettings::default()
    }

    fn relaxed() -> ReplyGuardSettings {
        ReplyGuardSettings {
            relax_code_paste: true,
        }
    }

    fn plain_input<'a>(bytes: &'a [u8]) -> ReplyGuardAttachmentInput<'a> {
        ReplyGuardAttachmentInput {
            name: "report.txt",
            bytes,
            mime: "text/plain",
            encryption: ReplyGuardAttachmentEncryption::Plain,
            origin: ReplyGuardAttachmentOrigin::BotNew,
        }
    }

    fn encrypted_input<'a>(
        bytes: &'a [u8],
        origin: ReplyGuardAttachmentOrigin<'a>,
    ) -> ReplyGuardAttachmentInput<'a> {
        ReplyGuardAttachmentInput {
            name: "archive.bin",
            bytes,
            mime: "application/octet-stream",
            encryption: ReplyGuardAttachmentEncryption::Encrypted,
            origin,
        }
    }

    fn check(input: &ReplyGuardAttachmentInput<'_>) -> ReplyGuardAttachmentVerdict {
        check_reply_attachment(input, &strict())
    }

    /// 長さを指定した合成トークン（実在の秘密を含まない）。ソース上で demo-check の
    /// 秘密値の形に一致しないよう組み立てる。
    fn token_of(len: usize) -> String {
        "SYNTHETIC"
            .chars()
            .chain("0123456789".chars().cycle())
            .take(len)
            .collect()
    }

    fn credential_reason() -> ReplyGuardReason {
        ReplyGuardReason {
            class: ReplyGuardClass::Leak,
            pattern: ReplyGuardPattern::CredentialShape,
        }
    }

    #[test]
    fn credential_in_text_attachment_is_blocked() {
        let body = format!("参考値: Bearer {} です", token_of(30));
        assert_eq!(
            check(&plain_input(body.as_bytes())),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::Content(
                credential_reason()
            ))
        );
    }

    #[test]
    fn credential_in_fenced_text_attachment_is_blocked() {
        let body = format!("```text\nBearer {}\n```", token_of(30));
        assert_eq!(
            check(&plain_input(body.as_bytes())),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::Content(
                credential_reason()
            ))
        );
    }

    #[test]
    fn credential_in_attachment_name_is_blocked() {
        let name = format!("Bearer {}.txt", token_of(30));
        let mut input = plain_input(b"benign content");
        input.name = &name;
        assert_eq!(
            check(&input),
            ReplyGuardAttachmentVerdict::Block(
                ReplyGuardAttachmentBlock::Name(credential_reason())
            )
        );
    }

    #[test]
    fn encrypted_attachment_name_is_still_scanned() {
        let name = format!("Bearer {}.bin", token_of(30));
        let mut input = encrypted_input(ENCRYPTED_BYTES, ReplyGuardAttachmentOrigin::HumanUpload);
        input.name = &name;
        assert_eq!(
            check(&input),
            ReplyGuardAttachmentVerdict::Block(
                ReplyGuardAttachmentBlock::Name(credential_reason())
            )
        );
    }

    #[test]
    fn unextractable_attachment_is_blocked() {
        for bytes in [&[0xff, 0x66, 0x69][..], &[0x80, 0x61][..]] {
            assert_eq!(
                check(&plain_input(bytes)),
                ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::UnreadableContent),
                "invalid utf-8 {bytes:?}"
            );
        }
        for mime in ["application/octet-stream", "+json", "not-a-media-type+json"] {
            let mut unsupported = plain_input(b"plain utf-8 content");
            unsupported.mime = mime;
            assert_eq!(
                check(&unsupported),
                ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::UnreadableContent),
                "mime {mime}"
            );
        }
    }

    #[test]
    fn unsupported_charset_or_nul_bytes_are_blocked() {
        let mut utf16 = plain_input(b"plain content");
        utf16.mime = "text/plain; charset=utf-16";
        assert_eq!(
            check(&utf16),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::UnreadableContent)
        );
        assert_eq!(
            check(&plain_input(b"a\0b\0")),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::UnreadableContent),
            "NUL を含む UTF-16 風のバイト列を UTF-8 の本文として誤読しない"
        );
        let mut malformed = plain_input(b"plain content");
        malformed.mime = "text/plain; charset";
        assert_eq!(
            check(&malformed),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::UnreadableContent)
        );
    }

    #[test]
    fn oversized_attachment_is_blocked_before_content_extraction() {
        let mut bytes = vec![0u8; thresholds::ATTACHMENT_CONTENT_MAX_BYTES + 1];
        bytes[0] = 0xff;
        assert_eq!(
            check(&plain_input(&bytes)),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::TooLarge)
        );
        let encrypted = encrypted_input(&bytes, ReplyGuardAttachmentOrigin::HumanUpload);
        assert_eq!(
            check(&encrypted),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::TooLarge)
        );
    }

    #[test]
    fn max_size_attachment_is_still_scanned() {
        let bytes = vec![b'a'; thresholds::ATTACHMENT_CONTENT_MAX_BYTES];
        assert_eq!(
            check(&plain_input(&bytes)),
            ReplyGuardAttachmentVerdict::Allow
        );
    }

    #[test]
    fn human_encrypted_attachment_is_allowed_with_omission_note() {
        let input = encrypted_input(ENCRYPTED_BYTES, ReplyGuardAttachmentOrigin::HumanUpload);
        assert_eq!(
            check(&input),
            ReplyGuardAttachmentVerdict::AllowWithNote(
                ReplyGuardAttachmentNote::ContentInspectionOmitted
            )
        );
    }

    #[test]
    fn bot_new_encrypted_attachment_is_blocked() {
        let input = encrypted_input(ENCRYPTED_BYTES, ReplyGuardAttachmentOrigin::BotNew);
        assert_eq!(
            check(&input),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::EncryptedBotNew)
        );
    }

    #[test]
    fn bot_forwarded_encrypted_attachment_requires_matching_hash() {
        let matching = encrypted_input(
            ENCRYPTED_BYTES,
            ReplyGuardAttachmentOrigin::BotForward {
                original_content_hash: ENCRYPTED_HASH,
            },
        );
        assert_eq!(
            check(&matching),
            ReplyGuardAttachmentVerdict::AllowWithNote(
                ReplyGuardAttachmentNote::ContentInspectionOmitted
            )
        );
        let uppercase_hash = ENCRYPTED_HASH.to_uppercase();
        for hash in [
            CHANGED_HASH,
            "sha256:not-a-real-hash",
            uppercase_hash.as_str(),
        ] {
            let mismatched = encrypted_input(
                ENCRYPTED_BYTES,
                ReplyGuardAttachmentOrigin::BotForward {
                    original_content_hash: hash,
                },
            );
            assert_eq!(
                check(&mismatched),
                ReplyGuardAttachmentVerdict::Block(
                    ReplyGuardAttachmentBlock::EncryptedForwardHashMismatch
                ),
                "hash {hash}"
            );
        }
    }

    #[test]
    fn benign_text_attachment_is_allowed() {
        for mime in [
            "text/plain",
            "TEXT/MARKDOWN; charset=UTF-8",
            "text/plain; x-testing=1",
            "application/json",
            "application/problem+json",
            "application/xml",
            "application/yaml",
            "application/x-yaml",
            "application/toml",
            "application/sql",
            "application/javascript",
            "application/x-javascript",
            "application/x-sh",
            "application/x-shellscript",
            "image/svg+xml",
        ] {
            let mut input =
                plain_input("調査結果をまとめました。次の手順を確認してください。".as_bytes());
            input.mime = mime;
            assert_eq!(
                check(&input),
                ReplyGuardAttachmentVerdict::Allow,
                "mime {mime}"
            );
        }
    }

    #[test]
    fn channel_relaxation_is_applied_to_attachment_content() {
        let dump = (0..30)
            .map(|i| format!("let value{i} = compute({i});"))
            .collect::<Vec<_>>()
            .join("\n");
        let input = plain_input(dump.as_bytes());
        assert!(matches!(
            check_reply_attachment(&input, &strict()),
            ReplyGuardAttachmentVerdict::Block(ReplyGuardAttachmentBlock::Content(_))
        ));
        assert_eq!(
            check_reply_attachment(&input, &relaxed()),
            ReplyGuardAttachmentVerdict::Allow
        );
    }

    #[test]
    fn fixed_codes_do_not_embed_attachment_content() {
        let token = token_of(30);
        let body = format!("参考値: Bearer {token} です");
        let verdict = check(&plain_input(body.as_bytes()));
        let ReplyGuardAttachmentVerdict::Block(block) = verdict else {
            panic!("should block");
        };
        assert!(!block.code().contains(&token));
        assert!(!block.code().contains("参考値"));
        assert_eq!(
            ReplyGuardAttachmentNote::ContentInspectionOmitted.code(),
            "attachment.content_inspection_omitted"
        );
    }
    #[test]
    fn structural_block_codes_are_fixed() {
        for (block, code) in [
            (ReplyGuardAttachmentBlock::TooLarge, "attachment.too_large"),
            (
                ReplyGuardAttachmentBlock::UnreadableContent,
                "attachment.unreadable_content",
            ),
            (
                ReplyGuardAttachmentBlock::EncryptedBotNew,
                "attachment.encrypted_bot_new",
            ),
            (
                ReplyGuardAttachmentBlock::EncryptedForwardHashMismatch,
                "attachment.encrypted_forward_hash_mismatch",
            ),
        ] {
            assert_eq!(block.code(), code);
        }
        assert_eq!(
            ReplyGuardAttachmentBlock::Name(credential_reason()).code(),
            "leak.credential_shape"
        );
        assert_eq!(
            ReplyGuardAttachmentBlock::Content(credential_reason()).code(),
            "leak.credential_shape"
        );
    }
    #[test]
    fn input_debug_redacts_name_and_content_bytes() {
        let token = token_of(30);
        let name = format!("Bearer {token}.txt");
        let mut input = plain_input(b"body-with-sensitive-looking-content");
        input.name = &name;
        let debug = format!("{input:?}");
        assert!(!debug.contains(&token), "debug leaks name: {debug}");
        assert!(
            !debug.contains("body-with-sensitive-looking-content"),
            "debug leaks content bytes: {debug}"
        );
    }
}
