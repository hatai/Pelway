//! 受領したバイト列からの MIME の判定。投稿者の宣言は見ない。
//!
//! 知らない形式は「判定できない」とし、呼び出し側が断る。ここで見るのは先頭の印と、文字として
//! 読めるかまで。構造は、書き終えてから [`crate::structure`] が確かめる。

pub(crate) const PDF: &str = "application/pdf";
pub(crate) const ZIP: &str = "application/zip";
pub(crate) const TEXT: &str = "text/plain";

/// 分けて届くバイト列を順に見る。
#[derive(Default)]
pub(crate) struct Sniffer {
    kind: Option<&'static str>,
    started: bool,
    /// 前の回の末尾で、文字の途中のもの。
    carry: Vec<u8>,
}

impl Sniffer {
    /// 最初の回には、先頭の 12 バイト以上か、全体を渡す。
    pub(crate) fn update(&mut self, part: &[u8]) {
        if !self.started && !part.is_empty() {
            self.started = true;
            self.kind = Some(magic(part).unwrap_or(TEXT));
        }
        if self.kind == Some(TEXT) {
            self.check_text(part);
        }
    }

    pub(crate) fn finish(self) -> Option<&'static str> {
        self.kind.filter(|_| self.carry.is_empty())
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
}

fn magic(head: &[u8]) -> Option<&'static str> {
    let signatures: [(&[u8], &str); 7] = [
        (b"%PDF-", PDF),
        (b"\x89PNG\r\n\x1a\n", "image/png"),
        (b"\xff\xd8\xff", "image/jpeg"),
        (b"GIF87a", "image/gif"),
        (b"GIF89a", "image/gif"),
        (b"PK\x03\x04", ZIP),
        // 項目が 0 件の ZIP は、終端の記録から始まる。
        (b"PK\x05\x06", ZIP),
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
        let cases: [(&[&[u8]], _); 11] = [
            (&[b"%PDF-1.7 trailer"], Some(PDF)),
            (&[b"\x89PNG\r\n\x1a\n"], Some("image/png")),
            (&[b"\xff\xd8\xff\xe0"], Some("image/jpeg")),
            (&[b"GIF89a"], Some("image/gif")),
            (&[b"RIFF\0\0\0\0WEBPVP8 "], Some("image/webp")),
            (&[b"RIFF\0\0\0\0WAVEfmt "], None),
            (&[b"PK\x03\x04\x14\0\0\0"], Some(ZIP)),
            (&["一行目\r\n\t".as_bytes(), b"\x0c"], Some(TEXT)),
            // 「あ」（E3 81 82）が回の境目で分かれる。
            (&[b"a\xe3", b"\x81", b"\x82"], Some(TEXT)),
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
