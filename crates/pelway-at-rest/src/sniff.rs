//! 受領したバイト列からの MIME と暗号化の判定。投稿者の宣言は見ない。
//!
//! 読み違えても安全な側に倒す。知らない形式は「判定できない」とし、呼び出し側が断る。
//! 暗号化の判定は目安で、`Plain` は「中身を検査できる」ことの保証ではない
//! （中身を取り出せない添付は、出口検査が別に止める）。

use crate::vault::Encryption;

const PDF: &str = "application/pdf";
const ZIP: &str = "application/zip";
const TEXT: &str = "text/plain";
const PDF_ENCRYPT_KEY: &[u8] = b"/Encrypt";

/// 分けて届くバイト列を順に見る。
#[derive(Default)]
pub(crate) struct Sniffer {
    kind: Option<&'static str>,
    started: bool,
    encrypted: bool,
    /// 前の回の末尾のうち、続きと合わせて見るもの。
    carry: Vec<u8>,
}

impl Sniffer {
    /// 最初の回には、先頭の 12 バイト以上か、全体を渡す。
    pub(crate) fn update(&mut self, part: &[u8]) {
        if !self.started && !part.is_empty() {
            self.started = true;
            self.kind = Some(magic(part).unwrap_or(TEXT));
            // ZIP は、最初の項目の汎用フラグのビット 0 が暗号化を表す。
            self.encrypted = self.kind == Some(ZIP) && part.get(6).is_some_and(|b| b & 1 == 1);
        }
        match self.kind {
            Some(TEXT) => self.check_text(part),
            Some(PDF) if !self.encrypted => self.find_pdf_encryption(part),
            _ => {}
        }
    }

    pub(crate) fn finish(self) -> Option<(&'static str, Encryption)> {
        let kind = self.kind?;
        if kind == TEXT && !self.carry.is_empty() {
            return None;
        }
        let encryption = if self.encrypted {
            Encryption::Encrypted
        } else {
            Encryption::Plain
        };
        Some((kind, encryption))
    }

    fn check_text(&mut self, part: &[u8]) {
        self.carry.extend_from_slice(part);
        let (text, rest) = match str::from_utf8(&self.carry) {
            Ok(text) => (text, self.carry.len()),
            // 文字の途中で切れているだけなら、残りを次の回と合わせる。
            Err(e) if e.error_len().is_none() => {
                let end = e.valid_up_to();
                (str::from_utf8(&self.carry[..end]).unwrap_or("\0"), end)
            }
            Err(_) => ("\0", 0),
        };
        if text
            .chars()
            .any(|c| c.is_control() && !matches!(c, '\t' | '\n' | '\r' | '\x0c'))
        {
            self.kind = None;
        }
        self.carry.drain(..rest);
    }

    fn find_pdf_encryption(&mut self, part: &[u8]) {
        self.carry.extend_from_slice(part);
        self.encrypted = self
            .carry
            .windows(PDF_ENCRYPT_KEY.len())
            .any(|w| w == PDF_ENCRYPT_KEY);
        let keep = self.carry.len().min(PDF_ENCRYPT_KEY.len() - 1);
        self.carry.drain(..self.carry.len() - keep);
    }
}

fn magic(head: &[u8]) -> Option<&'static str> {
    let signatures: [(&[u8], &str); 6] = [
        (b"%PDF-", PDF),
        (b"\x89PNG\r\n\x1a\n", "image/png"),
        (b"\xff\xd8\xff", "image/jpeg"),
        (b"GIF87a", "image/gif"),
        (b"GIF89a", "image/gif"),
        (b"PK\x03\x04", ZIP),
    ];
    if head.starts_with(b"RIFF") && head.get(8..12) == Some(b"WEBP") {
        return Some("image/webp");
    }
    signatures
        .iter()
        .find(|(magic, _)| head.starts_with(magic))
        .map(|(_, mime)| *mime)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recognises_types_across_part_boundaries() {
        use Encryption::{Encrypted, Plain};
        let cases: [(&[&[u8]], _); 14] = [
            (&[b"%PDF-1.7 trailer"], Some((PDF, Plain))),
            (&[b"%PDF-1.7 /Enc", b"rypt 5 0 R"], Some((PDF, Encrypted))),
            (&[b"%PDF-1.7 /Encrypt", b" 5 0 R"], Some((PDF, Encrypted))),
            (&[b"\x89PNG\r\n\x1a\n"], Some(("image/png", Plain))),
            (&[b"\xff\xd8\xff\xe0"], Some(("image/jpeg", Plain))),
            (&[b"GIF89a"], Some(("image/gif", Plain))),
            (&[b"RIFF\0\0\0\0WEBPVP8 "], Some(("image/webp", Plain))),
            (&[b"RIFF\0\0\0\0WAVEfmt "], None),
            (&[b"PK\x03\x04\x14\0\0\0"], Some((ZIP, Plain))),
            (&[b"PK\x03\x04\x14\0\x01\0"], Some((ZIP, Encrypted))),
            (&["一行目\r\n\t".as_bytes(), b"\x0c"], Some((TEXT, Plain))),
            // 「あ」（E3 81 82）が回の境目で分かれる。
            (&[b"a\xe3", b"\x81", b"\x82"], Some((TEXT, Plain))),
            (&[b"a\xe3\x81"], None),
            (&[b"text", b"\x1b[31m", b"text"], None),
        ];
        for (parts, expected) in cases {
            let mut sniffer = Sniffer::default();
            for part in parts {
                sniffer.update(part);
            }
            assert_eq!(sniffer.finish(), expected, "{parts:?}");
        }
        assert_eq!(Sniffer::default().finish(), None);
    }
}
