//! 書き終えた添付の構造を読み、種類の判定を確かめる。
//!
//! `text/plain` は「印付け言語・RTF・JSON の形ではない UTF-8」までしか言えない。CSV・Markdown・
//! ソースコードは区別できないので、復号せずに読める文であることの証明には使わない。

use std::io::{self, BufRead, BufReader, Read, Seek, SeekFrom};

use crate::sniff::{PDF, TEXT, ZIP};

/// `mime` として受け付けてよい構造か。
pub(crate) fn is_valid(mime: &str, file: &mut (impl Read + Seek)) -> io::Result<bool> {
    match mime {
        // 中身が暗号化されているかを構造から決められるまで、受け付けない。
        PDF | ZIP => Ok(false),
        TEXT => is_plain_text(file),
        _ => Ok(true),
    }
}

/// 形式に沿って読まないと内容が決まらないものを、`text/plain` にしない。
fn is_plain_text(file: &mut (impl Read + Seek)) -> io::Result<bool> {
    file.seek(SeekFrom::Start(0))?;
    let mut text = BufReader::new(file);
    let mut head = Vec::new();
    text.by_ref().take(3).read_to_end(&mut head)?;
    if head != b"\xef\xbb\xbf" {
        text.seek(SeekFrom::Start(0))?;
    }
    while text
        .fill_buf()?
        .first()
        .is_some_and(u8::is_ascii_whitespace)
    {
        text.consume(1);
    }
    let start = text.stream_position()?;
    head.clear();
    text.by_ref().take(5).read_to_end(&mut head)?;
    text.seek(SeekFrom::Start(start))?;
    let structured = match head[..] {
        // XML の要素名は、`_`・`:` と ASCII 以外の文字でも始まる。
        [b'<', next, ..] => {
            next.is_ascii_alphabetic() || !next.is_ascii() || b"!?/_:".contains(&next)
        }
        // 数や `true` だけの JSON は、そのまま読めるので普通の文とする。
        [b'{' | b'[' | b'"', ..] => head == b"{\\rtf" || is_json(text)?,
        _ => false,
    };
    Ok(!structured)
}

/// 全体が JSON の値（か、値の並び）か。
fn is_json(text: impl Read) -> io::Result<bool> {
    for value in serde_json::Deserializer::from_reader(text).into_iter::<serde::de::IgnoredAny>() {
        match value {
            Ok(_) => {}
            Err(err) if err.is_io() => return Err(err.into()),
            Err(_) => return Ok(false),
        }
    }
    Ok(true)
}
