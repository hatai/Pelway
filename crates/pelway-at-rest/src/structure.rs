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
const ZIP64_LOCATOR_LEN: usize = 20;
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

/// ZIP の中央ディレクトリの 1 項目が指す中身。
struct ZipEntry {
    offset: u64,
    stored_size: u64,
    encrypted: bool,
}

/// 中央ディレクトリの全項目と、それが指す中身を見る。暗号化した項目が 1 つでもあれば、暗号化とする。
/// 分割された書庫と、項目の大きさや位置を ZIP64 の追加の欄に書く書庫は読まない。
fn zip(file: &mut (impl Read + Seek)) -> io::Result<Option<Encryption>> {
    let (start, tail) = read_tail(
        file,
        (ZIP64_LOCATOR_LEN + ZIP_END_LEN) as u64 + ZIP_COMMENT_MAX,
    )?;
    let end = tail
        .windows(ZIP_END_LEN)
        .rposition(|w| w.starts_with(b"PK\x05\x06"));
    let Some(at) =
        end.filter(|at| at + ZIP_END_LEN + int(&tail[at + 20..at + 22]) as usize == tail.len())
    else {
        return Ok(None);
    };
    let record = &tail[at..];
    let mut end = start + at as u64;
    let (mut count, mut size, mut offset) = (
        int(&record[10..12]),
        int(&record[12..16]),
        int(&record[16..20]),
    );
    let mut split = record[4..8] != [0; 4] || record[8..10] != record[10..12];
    // 件数が多いと、ZIP64 の終端の記録と、その位置を書いた記録が手前に付く。
    if let Some(locator) = at
        .checked_sub(ZIP64_LOCATOR_LEN)
        .map(|from| &tail[from..at])
        && locator.starts_with(b"PK\x06\x07")
    {
        end = file.seek(SeekFrom::Start(int(&locator[8..16])))?;
        let mut zip64 = [0; 56];
        file.read_exact(&mut zip64)?;
        // どちらの記録を使うかは、読む道具で分かれる。従来の記録の欄は、ZIP64 の記録と同じ値か、
        // 「ZIP64 の記録を見よ」の印（全ビット 1）でなければ断る。
        let agrees = [
            (4..6, 16..20),
            (6..8, 20..24),
            (8..10, 24..32),
            (10..12, 32..40),
            (12..16, 40..48),
            (16..20, 48..56),
        ]
        .into_iter()
        .map(|(old, new)| (&record[old], &zip64[new]))
        .all(|(old, new)| old.iter().all(|b| *b == 0xff) || int(old) == int(new));
        let locator_at = start + (at - ZIP64_LOCATOR_LEN) as u64;
        let adjoins = int(&zip64[4..12]).checked_add(end + 12) == Some(locator_at);
        if !(zip64.starts_with(b"PK\x06\x06") && agrees && adjoins) {
            return Ok(None);
        }
        split = zip64[16..24] != [0; 8] || zip64[24..32] != zip64[32..40];
        (count, size, offset) = (
            int(&zip64[32..40]),
            int(&zip64[40..48]),
            int(&zip64[48..56]),
        );
    }
    if split || offset.checked_add(size) != Some(end) {
        return Ok(None);
    }
    file.seek(SeekFrom::Start(offset))?;
    let Some(entries) = zip_directory(&mut file.by_ref().take(size), count)? else {
        return Ok(None);
    };
    for entry in &entries {
        let mut header = [0; 30];
        file.seek(SeekFrom::Start(entry.offset))?;
        file.read_exact(&mut header)?;
        let data = entry.offset + 30 + int(&header[26..28]) + int(&header[28..30]);
        let agrees = header.starts_with(b"PK\x03\x04")
            && (header[6] & 1 == 1) == entry.encrypted
            && data + entry.stored_size <= offset;
        if !agrees {
            return Ok(None);
        }
    }
    Ok(Some(encryption(entries.iter().any(|e| e.encrypted))))
}

fn zip_directory(directory: &mut impl Read, count: u64) -> io::Result<Option<Vec<ZipEntry>>> {
    let mut directory = BufReader::new(directory);
    let mut entries = Vec::new();
    for _ in 0..count {
        let mut entry = [0; 46];
        directory.read_exact(&mut entry)?;
        if !entry.starts_with(b"PK\x01\x02") {
            return Ok(None);
        }
        entries.push(ZipEntry {
            offset: int(&entry[42..46]),
            stored_size: int(&entry[20..24]),
            encrypted: entry[8] & 1 == 1,
        });
        let rest = int(&entry[28..30]) + int(&entry[30..32]) + int(&entry[32..34]);
        if io::copy(&mut directory.by_ref().take(rest), &mut io::sink())? != rest {
            return Ok(None);
        }
    }
    let read_all = directory.fill_buf()?.is_empty();
    Ok(read_all.then_some(entries))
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
    let rest = tail[at + MARK.len()..].trim_ascii_start();
    let digits = rest.iter().take_while(|b| b.is_ascii_digit()).count();
    let (offset, rest) = rest.split_at(digits);
    let Some(offset) = str::from_utf8(offset).ok().and_then(|n| n.parse().ok()) else {
        return Ok(None);
    };
    if !rest.trim_ascii_start().starts_with(b"%%EOF") {
        return Ok(None);
    }
    file.seek(SeekFrom::Start(offset))?;
    let mut words = PdfWords(BufReader::new(file));
    let table = match words.next()? {
        PdfWord::Other(word) if word == b"xref" => {
            // 表の中身は、番号と、使用中か空きかの印だけ。
            loop {
                match words.next()? {
                    PdfWord::Other(word) if word == b"trailer" => break true,
                    PdfWord::Other(word) if word == b"n" || word == b"f" => {}
                    PdfWord::Other(word) if is_number(&word) => {}
                    _ => return Ok(None),
                }
            }
        }
        PdfWord::Other(word) if is_number(&word) => {
            if !words.number()? || words.next()? != keyword(b"obj") {
                return Ok(None);
            }
            false
        }
        _ => return Ok(None),
    };
    let Some(trailer) = words.dictionary()? else {
        return Ok(None);
    };
    let complete = table || trailer.is_xref_stream && words.next()? == keyword(b"stream");
    Ok(complete.then_some(encryption(trailer.has_encrypt)))
}

#[derive(Debug, PartialEq, Eq)]
enum PdfWord {
    Dictionary,
    Array,
    Close,
    Name(Vec<u8>),
    Other(Vec<u8>),
}

fn keyword(word: &[u8]) -> PdfWord {
    PdfWord::Other(word.to_vec())
}

fn is_number(word: &[u8]) -> bool {
    !word.is_empty() && word.iter().all(u8::is_ascii_digit)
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

    fn number(&mut self) -> io::Result<bool> {
        Ok(matches!(self.next()?, PdfWord::Other(word) if is_number(&word)))
    }

    fn next(&mut self) -> io::Result<PdfWord> {
        loop {
            return Ok(match self.byte()? {
                b'\0' | b'\t' | b'\n' | b'\x0c' | b'\r' | b' ' => continue,
                b'%' => {
                    while !matches!(self.byte()?, b'\r' | b'\n') {}
                    continue;
                }
                b'[' | b'{' => PdfWord::Array,
                b']' | b'}' => PdfWord::Close,
                b'<' if self.peek()? == Some(b'<') => {
                    self.byte()?;
                    PdfWord::Dictionary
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
        if self.next()? != PdfWord::Dictionary {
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
                value @ (PdfWord::Dictionary | PdfWord::Array) => {
                    if key.take().is_some_and(|key| key == b"Encrypt") {
                        if value == PdfWord::Array {
                            return Ok(None);
                        }
                        trailer.has_encrypt = true;
                    }
                    depth += 1;
                }
                PdfWord::Name(name) if depth == 1 => match key.take() {
                    Some(key) if key == b"Encrypt" => return Ok(None),
                    Some(key) => trailer.is_xref_stream |= key == b"Type" && name == b"XRef",
                    None => key = Some(name),
                },
                PdfWord::Other(value) if depth == 1 => {
                    // 値が null の項目は、無いのと同じ。それ以外は、暗号化辞書への参照に限る。
                    if key.take().is_some_and(|key| key == b"Encrypt") && value != b"null" {
                        if !is_number(&value) || !self.number()? || self.next()? != keyword(b"R") {
                            return Ok(None);
                        }
                        trailer.has_encrypt = true;
                    }
                }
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
