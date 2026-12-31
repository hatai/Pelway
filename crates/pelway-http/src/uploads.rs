//! 添付を付けた発言の受け取り（#460）。規則の正本は `docs/technical.md`「添付の保存（提案）」。
//!
//! 添付は発言と同じ 1 つの要求（`multipart/form-data`）で受け取る。最初の項目 `message` が
//! [`PostMessageRequest`] の JSON、続く項目 `file` が添付 1 件ずつ。中身はメモリに溜めず、届いた
//! 順に保存層の一時領域へ書く。

use std::cell::RefCell;
use std::io::{self, BufRead, Read};
use std::net::TcpStream;
use std::time::Instant;

use pelway_at_rest::vault::{MAX_ATTACHMENT_BYTES, StageError, StagedUpload};
use pelway_contract::ids::{MemberId, WorkspaceId};
use pelway_contract::member::MemberKind;
use pelway_contract::message::{Channel, PostMessageRequest};

use crate::attachments::{Attachments, busy, not_found};
use crate::{
    HttpError, MAX_BODY_BYTES, Request, Response, bad_request, header, internal_error, log,
    read_timeout_for, request_timeout,
};

/// 添付を付けた投稿の、要求本文の上限。1 件の上限の添付に、発言と区切りの分を足した大きさ。
/// 複数付けるときは、合計がここに収まる必要がある。
pub(crate) const MAX_UPLOAD_BYTES: usize = MAX_ATTACHMENT_BYTES as usize + 1024 * 1024;
/// 1 つの発言に付けられる添付の件数の上限（#460 の hatai の決定）。保存部のロックを握る時間が
/// 件数に比例して延び、ほかの要求を待たせるため。
const MAX_ATTACHMENTS_PER_MESSAGE: usize = 10;
/// `multipart/form-data` の項目 1 つの、ヘッダーの上限。
const MAX_PART_HEAD_BYTES: usize = 8 * 1024;

impl Attachments {
    /// 要求の本文から、発言と、一時領域に受け取った添付を取り出す。`is_sent` が真になる発言は
    /// 再送なので、容量が無くても照らせるように、添付を保存せず hash だけを取る。
    pub(crate) fn receive(
        &self,
        workspace_id: &WorkspaceId,
        content_type: &str,
        upload: &RefCell<Upload>,
        is_sent: impl Fn(&PostMessageRequest) -> bool,
    ) -> Result<(PostMessageRequest, Vec<(String, StagedUpload)>), Response> {
        let Some(_slot) = self.uploads.acquire() else {
            return Err(busy());
        };
        let boundary = parameter(content_type, "boundary").ok_or_else(bad_request)?;
        let mut upload = upload.borrow_mut();
        let mut form = Multipart::new(&mut *upload, boundary);
        let result = self.read_form(workspace_id, &mut form, is_sent);
        result.map_err(|err| match err {
            StageError::TooLarge => HttpError::PayloadTooLarge.response(log::Code::PayloadTooLarge),
            StageError::UnsupportedType => {
                HttpError::UnsupportedMediaType.response(log::Code::UnsupportedMediaType)
            }
            StageError::QuotaExceeded => {
                HttpError::QuotaExceeded.response(log::Code::QuotaExceeded)
            }
            StageError::Interrupted | StageError::LengthMismatch if upload.timed_out => {
                request_timeout()
            }
            StageError::Interrupted | StageError::LengthMismatch => bad_request(),
            StageError::Storage(err) => {
                tracing::error!(error = %err, "添付を受け取れない");
                internal_error()
            }
        })
    }

    /// 形式の誤りも、途中で切れたときと同じ [`StageError::Interrupted`] にする。
    fn read_form(
        &self,
        workspace_id: &WorkspaceId,
        form: &mut Multipart<impl Read>,
        is_sent: impl Fn(&PostMessageRequest) -> bool,
    ) -> Result<(PostMessageRequest, Vec<(String, StagedUpload)>), StageError> {
        let malformed = |_| StageError::Interrupted;
        match form.next_part().map_err(malformed)? {
            Some(part) if part.name == "message" => {}
            _ => return Err(StageError::Interrupted),
        }
        let mut json = Vec::new();
        let mut limited = form.by_ref().take(MAX_BODY_BYTES as u64 + 1);
        limited.read_to_end(&mut json).map_err(malformed)?;
        if json.len() > MAX_BODY_BYTES {
            return Err(StageError::TooLarge);
        }
        let message = serde_json::from_slice(&json).map_err(|_| StageError::Interrupted)?;
        let is_sent = is_sent(&message);
        let mut files = Vec::new();
        while let Some(part) = form.next_part().map_err(malformed)? {
            let name = part.filename.filter(|_| part.name == "file");
            let name = name.filter(|name| !name.is_empty() && !name.contains(char::is_control));
            let name = name.ok_or(StageError::Interrupted)?;
            if files.len() == MAX_ATTACHMENTS_PER_MESSAGE {
                return Err(StageError::TooLarge);
            }
            let staged = if is_sent {
                self.vault.stage_for_comparison(workspace_id, form.by_ref())
            } else {
                self.vault.stage(workspace_id, None, form.by_ref())
            };
            files.push((name, staged?));
        }
        // 途中で切れた要求を、終わりの区切りが届いていても保存しない。
        form.finish().map_err(malformed)?;
        Ok((message, files))
    }
}

/// 添付を付けてよい投稿者か。`channel` は、投稿者が読めるチャンネル。種別は要求の申告ではなく、
/// チャンネルのメンバーの記録で決める。人以外の添付は、出口検査（#461）が入るまで受け付けない。
pub(crate) fn check_uploader(
    channel: Option<&Channel>,
    member_id: &MemberId,
    declared: MemberKind,
) -> Result<WorkspaceId, Response> {
    let member = channel.and_then(|channel| {
        let mut members = channel.members.iter();
        let member = members.find(|m| &m.member_id == member_id)?;
        Some((channel, member.member_kind))
    });
    match member {
        None => Err(not_found()),
        Some((channel, MemberKind::Human)) if declared == MemberKind::Human => {
            Ok(channel.workspace_id.clone())
        }
        Some(_) => Err(HttpError::Forbidden.response(log::Code::Forbidden)),
    }
}

/// まだ読んでいない要求の本文。
pub(crate) struct Upload {
    stream: TcpStream,
    /// ヘッダーと一緒に届いた、本文の先頭。
    received: io::Cursor<Vec<u8>>,
    remaining: usize,
    deadline: Instant,
    timed_out: bool,
}

impl Upload {
    pub(crate) fn new(
        stream: TcpStream,
        received: Vec<u8>,
        remaining: usize,
        deadline: Instant,
    ) -> Self {
        Self {
            stream,
            received: io::Cursor::new(received),
            remaining,
            deadline,
            timed_out: false,
        }
    }

    /// 送り手からまだ届いていない本文の大きさ。
    pub(crate) fn unreceived(&self) -> usize {
        let unread = self.received.get_ref().len() - self.received.position() as usize;
        self.remaining.saturating_sub(unread)
    }
}

impl Read for Upload {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        let wanted = out.len().min(self.remaining);
        let out = &mut out[..wanted];
        if out.is_empty() {
            return Ok(0);
        }
        let mut read = self.received.read(out)?;
        if read == 0 {
            let timeout = read_timeout_for(self.deadline);
            self.timed_out = timeout.is_none();
            self.stream
                .set_read_timeout(Some(timeout.ok_or(io::ErrorKind::TimedOut)?))?;
            read = self.stream.read(out).inspect_err(|err| {
                use io::ErrorKind::{TimedOut, WouldBlock};
                self.timed_out = matches!(err.kind(), TimedOut | WouldBlock);
            })?;
        }
        if read == 0 {
            return Err(io::ErrorKind::UnexpectedEof.into());
        }
        self.remaining -= read;
        Ok(read)
    }
}

/// 要求が、添付を付けた投稿の形か。
pub(crate) fn is_form(content_type: Option<&str>) -> bool {
    content_type.is_some_and(|value| {
        let kind = value.split(';').next().unwrap_or_default();
        kind.trim().eq_ignore_ascii_case("multipart/form-data")
    })
}

pub(crate) fn content_type(req: &Request) -> &str {
    header(req, "content-type").unwrap_or_default()
}

struct Part {
    name: String,
    filename: Option<String>,
}

/// `multipart/form-data` を前から順に読む。`Read` は、いまの項目の終わりまでを返す。
struct Multipart<R> {
    source: R,
    buffer: Vec<u8>,
    delimiter: Vec<u8>,
    in_part: bool,
}

impl<R: Read> Multipart<R> {
    fn new(source: R, boundary: &str) -> Self {
        Self {
            source,
            // 区切りは改行から始まる。最初の区切りの前だけは改行が無いので補う。
            buffer: b"\r\n".to_vec(),
            delimiter: format!("\r\n--{boundary}").into_bytes(),
            in_part: true,
        }
    }

    /// いまの項目の残りを読み飛ばし、次の項目へ進む。終わりの区切りなら `None`。
    fn next_part(&mut self) -> io::Result<Option<Part>> {
        io::copy(self, &mut io::sink())?;
        while self.buffer.len() < 2 {
            self.fill()?;
        }
        if self.buffer.starts_with(b"--") {
            return Ok(None);
        }
        let end = loop {
            if let Some(end) = find(&self.buffer, b"\r\n\r\n") {
                break end + 4;
            }
            if self.buffer.len() > MAX_PART_HEAD_BYTES {
                return Err(io::ErrorKind::InvalidData.into());
            }
            self.fill()?;
        };
        let head: Vec<u8> = self.buffer.drain(..end).collect();
        self.in_part = true;
        let part = parse_part_head(&head).ok_or(io::ErrorKind::InvalidData)?;
        Ok(Some(part))
    }

    /// 終わりの区切りの行を確かめ、本文の終わりまで読む。行に続けられるのは空白だけ。
    fn finish(&mut self) -> io::Result<()> {
        let rest = self.buffer.split_off(2);
        let mut rest = io::BufReader::new(rest.chain(&mut self.source));
        let mut line = Vec::new();
        let mut limited = rest.by_ref().take(MAX_PART_HEAD_BYTES as u64);
        limited.read_until(b'\n', &mut line)?;
        let padding = line.strip_suffix(b"\r\n").unwrap_or(&line);
        let is_blank = padding.iter().all(|b| matches!(b, b' ' | b'\t'));
        if !is_blank || line.len() == MAX_PART_HEAD_BYTES {
            return Err(io::ErrorKind::InvalidData.into());
        }
        io::copy(&mut rest, &mut io::sink()).map(drop)
    }

    fn fill(&mut self) -> io::Result<()> {
        let mut chunk = [0; 16 * 1024];
        let read = self.source.read(&mut chunk)?;
        if read == 0 {
            return Err(io::ErrorKind::UnexpectedEof.into());
        }
        self.buffer.extend_from_slice(&chunk[..read]);
        Ok(())
    }
}

impl<R: Read> Read for Multipart<R> {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        while self.in_part && !out.is_empty() {
            let ready = match find(&self.buffer, &self.delimiter) {
                Some(0) => {
                    self.buffer.drain(..self.delimiter.len());
                    self.in_part = false;
                    break;
                }
                Some(at) => at,
                // 末尾は、区切りの途中かもしれない。
                None => (self.buffer.len() + 1).saturating_sub(self.delimiter.len()),
            };
            if ready > 0 {
                let read = ready.min(out.len());
                out[..read].copy_from_slice(&self.buffer[..read]);
                self.buffer.drain(..read);
                return Ok(read);
            }
            self.fill()?;
        }
        Ok(0)
    }
}

fn find(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    let mut from = 0;
    loop {
        let at = from + haystack[from..].iter().position(|b| *b == needle[0])?;
        if haystack[at..].starts_with(needle) {
            return Some(at);
        }
        from = at + 1;
    }
}

fn parse_part_head(head: &[u8]) -> Option<Part> {
    let head = str::from_utf8(head).ok()?.strip_prefix("\r\n")?;
    let mut headers = head.split("\r\n").filter_map(|line| line.split_once(':'));
    let (_, value) = headers.find(|(name, _)| name.eq_ignore_ascii_case("content-disposition"))?;
    Some(Part {
        name: parameter(value, "name")?.to_owned(),
        filename: parameter(value, "filename").map(str::to_owned),
    })
}

/// `form-data; name="a"; filename="b"` の形の値から、引数を取り出す。
fn parameter<'a>(value: &'a str, key: &str) -> Option<&'a str> {
    let mut rest = value.split_once(';')?.1;
    loop {
        let (name, after) = rest.split_once('=')?;
        let (found, next) = match after.strip_prefix('"') {
            Some(quoted) => quoted.split_once('"')?,
            None => after.split_at(after.find(';').unwrap_or(after.len())),
        };
        let next = next.trim_start();
        // 引用符の中の `\"` は扱わない。名前を途中で切らずに断る。
        if !next.is_empty() && !next.starts_with(';') {
            return None;
        }
        if name.trim().eq_ignore_ascii_case(key) {
            return Some(found);
        }
        rest = next.strip_prefix(';')?;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 1 回に決めた数までのバイトを返す送り手。
    struct Trickle<'a>(&'a [u8], usize);

    impl Read for Trickle<'_> {
        fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
            let size = self.1.min(out.len());
            self.0.read(&mut out[..size])
        }
    }

    #[test]
    fn parts_are_split_at_any_read_boundary() {
        let form = b"--b\r\nContent-Disposition: form-data; name=\"message\"\r\n\r\n{}\r\n--b\r\n\
            content-disposition: form-data; filename=\"a;b.txt\"; name=file\r\n\r\n\
            \r\n--\r\n--a\r\r\n\r\n--b\r\nContent-Disposition: form-data; name=\"\"\r\n\r\n\r\n--b--";
        for step in 1..form.len() {
            let mut parts = Multipart::new(Trickle(form, step), "b");
            let mut read = Vec::new();
            while let Some(part) = parts.next_part().expect("part") {
                let mut content = String::new();
                parts.read_to_string(&mut content).expect("content");
                read.push((part.name, part.filename, content));
            }
            let part = |name: &str, filename: Option<&str>, content: &str| {
                let filename = filename.map(str::to_owned);
                (name.to_owned(), filename, content.to_owned())
            };
            let expected = [
                part("message", None, "{}"),
                part("file", Some("a;b.txt"), "\r\n--\r\n--a\r\r\n"),
                part("", None, ""),
            ];
            assert_eq!(read, expected, "{step} バイトずつ");
        }
    }

    #[test]
    fn unreceived_excludes_what_came_with_the_head() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").expect("bind");
        let stream = TcpStream::connect(listener.local_addr().expect("addr")).expect("connect");
        for (declared, unreceived) in [(10, 6), (4, 0), (2, 0)] {
            let stream = stream.try_clone().expect("clone");
            let mut upload = Upload::new(stream, b"head".to_vec(), declared, Instant::now());
            assert_eq!(upload.unreceived(), unreceived, "読む前 {declared}");
            upload.read_exact(&mut [0; 2]).expect("read");
            assert_eq!(upload.unreceived(), unreceived, "途中 {declared}");
        }
    }

    #[test]
    fn broken_part_heads_are_refused() {
        let long = format!("--b\r\nX: {}", "a".repeat(2 * MAX_PART_HEAD_BYTES));
        for form in [
            "--b\r\n\r\ntext\r\n--b--",
            "--bc\r\nContent-Disposition: form-data; name=\"a\"\r\n\r\n\r\n--b--",
            "--b\r\nContent-Disposition: form-data; name=\"a\\\"b\"\r\n\r\n\r\n--b--",
            &long,
        ] {
            let mut parts = Multipart::new(form.as_bytes(), "b");
            let err = parts.next_part().err().map(|err| err.kind());
            assert_eq!(err, Some(io::ErrorKind::InvalidData), "{form:.60}");
        }
    }
}
