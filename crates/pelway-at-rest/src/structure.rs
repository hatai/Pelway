//! 書き終えた添付の構造を読み、種類の判定を確かめて暗号化の区分を決める。
//!
//! 構造を読めないものは `None` とし、呼び出し側が断る。平文とも暗号化とも決めない。
//!
//! `text/plain` は「印付け言語・RTF・JSON の形ではない UTF-8」までしか言えない。CSV・Markdown・
//! ソースコードは区別できないので、復号せずに読める文であることの証明には使わない。

use std::io::{self, BufRead, BufReader, Read, Seek, SeekFrom};

use crate::sniff::{PDF, TEXT, ZIP};
use crate::vault::Encryption;

/// ZIP の終端の記録の大きさと、その後に付くコメントの最大の長さ。
const ZIP_END_LEN: usize = 22;
const ZIP_COMMENT_MAX: u64 = 65_535;
/// PDF の末尾で `startxref` を探す範囲。
const PDF_TAIL: u64 = 2_048;
/// PDF の語のうち、見分けるために残す長さ。
const PDF_WORD_MAX: usize = 64;

pub(crate) fn inspect(mime: &str, file: &mut (impl Read + Seek)) -> io::Result<Option<Encryption>> {
    let result = match mime {
        ZIP => zip(file),
        PDF => pdf(file),
        TEXT => plain_text(file),
        _ => Ok(Some(Encryption::Plain)),
    };
    match result {
        // 構造が指す先が無い。
        Err(err) if err.kind() == io::ErrorKind::UnexpectedEof => Ok(None),
        result => result,
    }
}

fn read_tail(file: &mut (impl Read + Seek), max: u64) -> io::Result<(u64, Vec<u8>)> {
    let len = file.seek(SeekFrom::End(0))?;
    let start = file.seek(SeekFrom::Start(len.saturating_sub(max)))?;
    let mut tail = Vec::new();
    file.read_to_end(&mut tail)?;
    Ok((start, tail))
}

fn int(bytes: &[u8]) -> u64 {
    bytes.iter().rev().fold(0, |n, b| n << 8 | u64::from(*b))
}

/// 中央ディレクトリの全項目を見る。暗号化した項目が 1 つでもあれば、暗号化とする。
fn zip(file: &mut (impl Read + Seek)) -> io::Result<Option<Encryption>> {
    let (start, tail) = read_tail(file, ZIP_END_LEN as u64 + ZIP_COMMENT_MAX)?;
    let end = tail
        .windows(ZIP_END_LEN)
        .rposition(|w| w.starts_with(b"PK\x05\x06"));
    let Some(at) =
        end.filter(|at| at + ZIP_END_LEN + int(&tail[at + 20..at + 22]) as usize == tail.len())
    else {
        return Ok(None);
    };
    let record = &tail[at..];
    let (count, size, offset) = (
        int(&record[10..12]),
        int(&record[12..16]),
        int(&record[16..20]),
    );
    // 分割された書庫と、この大きさでは要らない ZIP64 は読まない。
    let split = record[4..8] != [0; 4] || record[8..10] != record[10..12];
    if split || offset + size != start + at as u64 {
        return Ok(None);
    }
    file.seek(SeekFrom::Start(offset))?;
    let mut directory = BufReader::new(file.take(size));
    let mut encrypted = false;
    for _ in 0..count {
        let mut entry = [0; 46];
        directory.read_exact(&mut entry)?;
        if !entry.starts_with(b"PK\x01\x02") {
            return Ok(None);
        }
        encrypted |= entry[8] & 1 == 1;
        let rest = int(&entry[28..30]) + int(&entry[30..32]) + int(&entry[32..34]);
        if io::copy(&mut directory.by_ref().take(rest), &mut io::sink())? != rest {
            return Ok(None);
        }
    }
    let read_all = directory.fill_buf()?.is_empty();
    Ok(read_all.then_some(encryption(encrypted)))
}

fn encryption(encrypted: bool) -> Encryption {
    if encrypted {
        Encryption::Encrypted
    } else {
        Encryption::Plain
    }
}

/// 最後の `startxref` が指す trailer（か相互参照ストリーム）の辞書に、`/Encrypt` があるか。
fn pdf(file: &mut (impl Read + Seek)) -> io::Result<Option<Encryption>> {
    const MARK: &[u8] = b"startxref";
    let (_, tail) = read_tail(file, PDF_TAIL)?;
    let Some(at) = tail.windows(MARK.len()).rposition(|w| w == MARK) else {
        return Ok(None);
    };
    let mut words = PdfWords(BufReader::new(&tail[at + MARK.len()..]));
    let Some(offset) = words.number()? else {
        return Ok(None);
    };
    file.seek(SeekFrom::Start(offset))?;
    let mut words = PdfWords(BufReader::new(file));
    let table = match words.next()? {
        PdfWord::Other(word) if word == b"xref" => {
            // 表の中身は、番号と、使用中か空きかの印だけ。
            loop {
                match words.next()? {
                    PdfWord::Other(word) if word == b"trailer" => break true,
                    PdfWord::Other(word) if word == b"n" || word == b"f" => {}
                    PdfWord::Other(word) if word.iter().all(u8::is_ascii_digit) => {}
                    _ => return Ok(None),
                }
            }
        }
        PdfWord::Other(word) if word.iter().all(u8::is_ascii_digit) => {
            if words.number()?.is_none() || words.next()? != PdfWord::Other(b"obj".to_vec()) {
                return Ok(None);
            }
            false
        }
        _ => return Ok(None),
    };
    let Some(trailer) = words.dictionary()? else {
        return Ok(None);
    };
    Ok((table || trailer.is_xref_stream).then_some(encryption(trailer.has_encrypt)))
}

#[derive(Debug, PartialEq, Eq)]
enum PdfWord {
    Open,
    Close,
    Name(Vec<u8>),
    Other(Vec<u8>),
}

#[derive(Default)]
struct Trailer {
    has_encrypt: bool,
    is_xref_stream: bool,
}

/// PDF を語に分ける。文字列と注釈の中身は、語として返さない。
struct PdfWords<R>(BufReader<R>);

impl<R: Read> PdfWords<R> {
    fn peek(&mut self) -> io::Result<Option<u8>> {
        Ok(self.0.fill_buf()?.first().copied())
    }

    fn byte(&mut self) -> io::Result<u8> {
        let byte = self.peek()?.ok_or(io::ErrorKind::UnexpectedEof)?;
        self.0.consume(1);
        Ok(byte)
    }

    fn number(&mut self) -> io::Result<Option<u64>> {
        let PdfWord::Other(word) = self.next()? else {
            return Ok(None);
        };
        Ok(str::from_utf8(&word)
            .ok()
            .and_then(|word| word.parse().ok()))
    }

    fn next(&mut self) -> io::Result<PdfWord> {
        loop {
            return Ok(match self.byte()? {
                b'\0' | b'\t' | b'\n' | b'\x0c' | b'\r' | b' ' => continue,
                b'%' => {
                    while !matches!(self.byte()?, b'\r' | b'\n') {}
                    continue;
                }
                b'[' | b'{' => PdfWord::Open,
                b']' | b'}' => PdfWord::Close,
                b'<' if self.peek()? == Some(b'<') => {
                    self.byte()?;
                    PdfWord::Open
                }
                b'<' => {
                    while self.byte()? != b'>' {}
                    PdfWord::Other(Vec::new())
                }
                b'>' if self.byte()? == b'>' => PdfWord::Close,
                b'(' => {
                    self.skip_string()?;
                    PdfWord::Other(Vec::new())
                }
                b'/' => PdfWord::Name(self.regular(Vec::new())?),
                first => PdfWord::Other(self.regular(vec![first])?),
            });
        }
    }

    fn skip_string(&mut self) -> io::Result<()> {
        let mut depth = 1;
        while depth > 0 {
            match self.byte()? {
                b'\\' => {
                    self.byte()?;
                }
                b'(' => depth += 1,
                b')' => depth -= 1,
                _ => {}
            }
        }
        Ok(())
    }

    /// 区切りまでを読む。名前の `#xx` は、表す文字に直す。
    fn regular(&mut self, mut word: Vec<u8>) -> io::Result<Vec<u8>> {
        while let Some(byte) = self.peek()? {
            if byte.is_ascii_whitespace() || b"\0()<>[]{}/%".contains(&byte) {
                break;
            }
            self.0.consume(1);
            let byte = if byte == b'#' {
                let digits = [self.byte()?, self.byte()?];
                let code = str::from_utf8(&digits).ok();
                code.and_then(|c| u8::from_str_radix(c, 16).ok())
                    .unwrap_or(b'#')
            } else {
                byte
            };
            if word.len() < PDF_WORD_MAX {
                word.push(byte);
            }
        }
        Ok(word)
    }

    /// 辞書 1 つを読み、いちばん外側のキーだけを見る。
    fn dictionary(&mut self) -> io::Result<Option<Trailer>> {
        if self.next()? != PdfWord::Open {
            return Ok(None);
        }
        let mut trailer = Trailer::default();
        let mut depth = 1;
        // 値を待っているキー。
        let mut key: Option<Vec<u8>> = None;
        loop {
            match self.next()? {
                PdfWord::Close if depth == 1 => return Ok(Some(trailer)),
                PdfWord::Close => depth -= 1,
                PdfWord::Open => {
                    depth += 1;
                    key = None;
                }
                PdfWord::Name(name) if depth == 1 => match key.take() {
                    Some(key) => trailer.is_xref_stream |= key == b"Type" && name == b"XRef",
                    None => {
                        trailer.has_encrypt |= name == b"Encrypt";
                        key = Some(name);
                    }
                },
                PdfWord::Other(_) if depth == 1 => key = None,
                _ => {}
            }
        }
    }
}

/// 形式に沿って読まないと内容が決まらないものを、`text/plain` にしない。
fn plain_text(file: &mut (impl Read + Seek)) -> io::Result<Option<Encryption>> {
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
    Ok((!structured).then_some(Encryption::Plain))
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
