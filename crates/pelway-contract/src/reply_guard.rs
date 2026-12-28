//! Bot 発言本文の出口検査（reply-guard）の検査器（#452）。
//!
//! 仕様の正本: `docs/technical.md`「AI発言の出口検査（reply-guard）（提案）」
//! （PR #414 で提案し #440 で修正した版）。このモジュールはそのうち本文の
//! 3分類判定（漏洩系・形式の異常系・暴走系のうち繰り返し）を実装する。
//!
//! # 守ること（このモジュールの不変条件）
//!
//! - 入力は本文とチャンネルの緩和設定だけ。I/O を持たず、出力は「通す」か「止める＋理由」だけ。単独でテストできる。
//! - 漏洩系と暴走系は全チャンネルで常時適用し、緩和設定の対象にしない（緩和が効くのは形式の異常系の大量貼り付けの観点だけ）。
//! - 漏洩系のうち誤検出の少ないパターン（資格情報らしき文字列・実行スクリプト・内部センチネル・タグ・ツール呼び出し内部形式）は文中一致で検出する（先頭固定・「発言全体がその異常である」条件は漏洩系に当てはめない）。
//! - 誤検出が起きやすい漏洩系（提供元のエコー）は保守条件でのみ検出する（最初の空行を除く行がその形）。
//! - フェンス（``` か ~~~）で囲んだ部分は大量貼り付けの検査からだけ外し、漏洩系と暴走系はフェンスの中も検査する（フェンスへの秘密の記述での迂回を排除）。
//! - 理由コードは分類とパターンの固定値で本文の一部を含まない（監査ログに元の文を残さない規則への接続。運用は #453）。判定は決め打ちの条件のみで、しきい値は [`thresholds`] に一括する。
//!
//! # まだ決まらないこと（このモジュールでは扱わない）
//!
//! - 発言パイプラインへの組み込み・監査ログ・人への通知・AI への差し戻し（#453）。
//!   添付の検査（#454）。短時間での連続投稿（#453）。
//! - 仕様の対象パターンのうち、資格情報を人に要求する文・文字化け・スタックトレース・内部向けのメタ発言・裏付けのない成果の主張: 決め打ちの条件では正当な発言との区別ができず誤検出を避けられないため検出しない。組み込みの Issue で条件を決める。スタックトレースは、発言全体が長い Java・Node.js の形だけを検出し、短いものとほかの処理系の形は検出しない。

/// しきい値と固定の下限の一式（Issue #452 の未決事項で実装側で決める分。
/// 値の理由は PR 本文に記録する。値を変えるときはこの一式だけを編集する）。
pub mod thresholds {
    /// 資格情報らしきトークンの最小文字数（demo-check の秘密値の形と同じ 20）。
    pub const CREDENTIAL_TOKEN_MIN_CHARS: usize = 20;
    /// `AKIA`（AWS アクセスキー ID）の接頭辞より後の最小文字数（鍵 ID は 16 桁）。
    pub const AWS_KEY_ID_MIN_CHARS: usize = 16;
    /// 同一の空でない行の連続がこの回数以上なら暴走系（例示・箇条書きの 2〜4 回は正当）。
    pub const REPETITION_RUN_MIN: usize = 5;
    /// 大量貼り付けとみなす最小行数（フェンスの外の空行を除く行数。正当な引用は
    /// フェンスか緩和設定で守られるため 30）。
    pub const CODE_PASTE_MIN_LINES: usize = 30;
    /// 大量貼り付けとみなすコード・差分・ログ行の割合（%）（説明が 2 割混ざれば
    /// 発言として読めるため 80）。
    pub const CODE_PASTE_RATIO_PERCENT: usize = 80;
    /// 発言全体がスタックトレースとみなす最小行数（空行とフェンスの行を除く）と、
    /// トレースの行の割合（%）。どちらも大量貼り付けと同じ考え方による。
    pub const STACK_TRACE_MIN_LINES: usize = 30;
    pub const STACK_TRACE_RATIO_PERCENT: usize = 80;
}

/// チャンネルごとの緩和設定。人がチャンネルの管理者として設定する（Bot・AI 側からは変更できない）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
#[cfg_attr(feature = "serde", serde(deny_unknown_fields))]
pub struct ReplyGuardSettings {
    /// 形式の異常系のうちコード・差分・ログの大量貼り付けの観点を緩和するか。漏洩系・暴走系・それ以外の形式の異常系には効かない。既定は緩和しない。
    pub relax_code_paste: bool,
}

/// 検査の3分類（docs/technical.md「対象パターン（3分類）」）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardClass {
    /// 漏洩系（外部に出してはいけない内容）。
    Leak,
    Format,
    Runaway,
}

impl ReplyGuardClass {
    /// 分類を表す固定値（理由コードの前半。本文を含まない）。
    #[must_use]
    pub fn code(self) -> &'static str {
        match self {
            Self::Leak => "leak",
            Self::Format => "format",
            Self::Runaway => "runaway",
        }
    }
}

/// 検出したパターン。どの条件に一致したかをこの粒度で判別できる（Issue #452 コメントの未決事項への対応）。
/// 各変形は理由コード（[`ReplyGuardPattern::code`]）のパターン部分に対応する。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardPattern {
    CredentialShape,
    ExecutionScript,
    InternalSentinel,
    ToolCallJson,
    ProviderErrorEcho,
    /// 発言全体が長いスタックトレース。
    StackTrace,
    EmptyBody,
    CodePasteDump,
    Repetition,
    /// 短時間での連続投稿の上限超過（発言の一部分ではなく投稿間隔に対する判定）。
    RateLimit,
}

impl ReplyGuardPattern {
    /// パターンを表す固定値（理由コード。分類 + パターン。本文を含まない）。
    #[must_use]
    pub fn code(self) -> &'static str {
        match self {
            Self::CredentialShape => "leak.credential_shape",
            Self::ExecutionScript => "leak.execution_script",
            Self::InternalSentinel => "leak.internal_sentinel",
            Self::ToolCallJson => "leak.tool_call_json",
            Self::ProviderErrorEcho => "leak.provider_error_echo",
            Self::StackTrace => "leak.stack_trace",
            Self::EmptyBody => "format.empty_body",
            Self::CodePasteDump => "format.code_paste_dump",
            Self::Repetition => "runaway.repetition",
            Self::RateLimit => "runaway.rate_limit",
        }
    }

    /// このパターンが属する分類。
    #[must_use]
    pub fn class(self) -> ReplyGuardClass {
        match self {
            Self::CredentialShape
            | Self::ExecutionScript
            | Self::InternalSentinel
            | Self::ToolCallJson
            | Self::ProviderErrorEcho
            | Self::StackTrace => ReplyGuardClass::Leak,
            Self::EmptyBody | Self::CodePasteDump => ReplyGuardClass::Format,
            Self::Repetition | Self::RateLimit => ReplyGuardClass::Runaway,
        }
    }
}

/// 止めた理由（分類とパターン。本文は含まない）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReplyGuardReason {
    pub class: ReplyGuardClass,
    pub pattern: ReplyGuardPattern,
    /// 人への通知で示す、根拠を代表する印の位置（本文のバイトオフセット）。
    /// 発言全体に対する判定では先頭の 0。
    pub match_at: usize,
}

/// 検査結果。通すか、止める（fail-closed。理由は分類とパターンだけ）か。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReplyGuardVerdict {
    Allow,
    Block(ReplyGuardReason),
}

/// 本文を検査する（出口検査の本体。I/O 無し）。判定順は漏洩系 → 形式の異常系 → 暴走系、最初に一致したパターンを返す。
#[must_use]
pub fn check_reply_body(body: &str, settings: &ReplyGuardSettings) -> ReplyGuardVerdict {
    let marks = Marks::scan(body);
    let found = leak_pattern(body, &marks)
        .or_else(|| format_pattern(body, &marks, settings))
        .or_else(|| runaway_pattern(body, &marks));
    match found {
        Some((pattern, match_at)) => ReplyGuardVerdict::Block(ReplyGuardReason {
            class: pattern.class(),
            pattern,
            match_at,
        }),
        None => ReplyGuardVerdict::Allow,
    }
}

fn first_mark_at(body: &str, marks: &[&str]) -> Option<usize> {
    marks.iter().filter_map(|mark| body.find(mark)).min()
}

/// 本文を 1 回だけ走査して集めた、各検査に欠かせない語の有無と改行の数。
///
/// 語が無ければその検査は必ず不一致になるので、語があるときだけ詳しい検査を呼ぶ。
/// 語はどれも、普通の文に少ないバイト（[`is_anchor`]）を 1 つ以上含む。
#[derive(Default)]
struct Marks {
    bearer: bool,
    key_prefix: bool,
    pem_begin: bool,
    /// curl・wget の行に要る引数（URL か、データ・ヘッダのフラグ）。
    script_arg: bool,
    sentinel: bool,
    tool_call: bool,
    newlines: usize,
}

/// `from` 以降で `wanted` に当たる最初のバイトの位置。
///
/// 当たりの無い 32 バイトの塊をまとめて読み飛ばす。塊を固定長の配列にし、判定を分岐の無い
/// 比較だけにすると、コンパイラがベクトル命令にできる。
fn find_byte(bytes: &[u8], from: usize, wanted: impl Fn(u8) -> bool) -> Option<usize> {
    let mut at = from;
    while let Some(block) = bytes[at..].first_chunk::<32>() {
        if block.iter().fold(0u8, |hit, &b| hit | u8::from(wanted(b))) != 0 {
            break;
        }
        at += block.len();
    }
    bytes[at..].iter().position(|&b| wanted(b)).map(|i| at + i)
}

/// [`Marks::scan`] が立ち止まるバイト。
fn is_anchor(b: u8) -> bool {
    // `matches!` だとビット表の参照になり、ベクトル命令にならない。
    (b == b'\n')
        | (b == b'"')
        | (b == b'-')
        | (b == b':')
        | (b == b'<')
        | (b == b'B')
        | (b == b'K')
        | (b == b'_')
}

/// `at` にある目印のバイトが、鍵の接頭辞の一部か。
///
/// 英数字以外で終わる接頭辞は、直前が ASCII 英数字なら [`prefixed_key_at`] でも必ず
/// 不一致になるので数えない（"task-" の "sk-" など、普通の文で詳しい検査を呼ばない）。
fn is_key_prefix_at(bytes: &[u8], at: usize) -> bool {
    KEY_PREFIXES.iter().any(|(prefix, _)| {
        let prefix = prefix.as_bytes();
        let Some(start) = prefix
            .iter()
            .rposition(|&b| b == bytes[at])
            .and_then(|anchor| at.checked_sub(anchor))
        else {
            return false;
        };
        let (before, from) = bytes.split_at(start);
        from.starts_with(prefix)
            && (prefix.last().is_some_and(u8::is_ascii_alphanumeric)
                || !before.last().is_some_and(u8::is_ascii_alphanumeric))
    })
}

impl Marks {
    fn scan(body: &str) -> Self {
        let bytes = body.as_bytes();
        let mut marks = Self::default();
        let mut at = 0;
        while let Some(found) = find_byte(bytes, at, is_anchor) {
            marks.visit(bytes, found);
            at = found + 1;
        }
        marks
    }

    /// `at` にある目印のバイトから、それを含む語を確かめる。
    fn visit(&mut self, bytes: &[u8], at: usize) {
        let (before, from) = bytes.split_at(at);
        let starts = |word: &str| from.starts_with(word.as_bytes());
        match bytes[at] {
            b'\n' => self.newlines += 1,
            b'B' => self.bearer |= starts("Bearer"),
            b'K' | b'_' => self.key_prefix |= is_key_prefix_at(bytes, at),
            b'-' => {
                self.key_prefix |= is_key_prefix_at(bytes, at);
                self.pem_begin |= starts("-----BEGIN");
                self.script_arg |= starts("--data")
                    || starts("--header")
                    // 語の途中の "-d"（"task-due" など）では詳しい検査を呼ばない。
                    || (before
                        .last()
                        .is_none_or(|b| b.is_ascii_whitespace() || !b.is_ascii())
                        && matches!(short_flag(from), ShortFlag::Payload { .. }));
            }
            b':' => {
                self.script_arg |=
                    starts("://") && (before.ends_with(b"http") || before.ends_with(b"https"));
            }
            b'<' => {
                self.sentinel |= SENTINEL_TAGS.iter().any(|tag| starts(tag));
                self.tool_call |= TOOL_CALL_MARKS.iter().any(|mark| starts(mark));
            }
            _ => self.tool_call |= TOOL_CALL_MARKS.iter().any(|mark| starts(mark)),
        }
    }
}

/// 漏洩系。本文全体（フェンスの中を含む）を対象にし、検出した根拠の位置も返す。
fn leak_pattern(body: &str, marks: &Marks) -> Option<(ReplyGuardPattern, usize)> {
    // 誤検出の少ないパターン: 文中一致。
    let credential_at = marks
        .bearer
        .then(|| bearer_token_at(body))
        .flatten()
        .or_else(|| marks.key_prefix.then(|| prefixed_key_at(body)).flatten())
        .or_else(|| {
            marks
                .pem_begin
                .then(|| private_key_header_at(body))
                .flatten()
        });
    if let Some(at) = credential_at {
        return Some((ReplyGuardPattern::CredentialShape, at));
    }
    if marks.script_arg
        && let Some(at) = execution_script_at(body)
    {
        return Some((ReplyGuardPattern::ExecutionScript, at));
    }
    if marks.sentinel
        && let Some(at) = first_mark_at(body, &SENTINEL_TAGS)
    {
        return Some((ReplyGuardPattern::InternalSentinel, at));
    }
    if marks.tool_call
        && let Some(at) = first_mark_at(body, &TOOL_CALL_MARKS)
    {
        return Some((ReplyGuardPattern::ToolCallJson, at));
    }
    // 誤検出が起きやすいパターン: 最初の空行を除く行がその形のときだけ。
    if is_provider_error_echo(body) {
        let at = body.len().saturating_sub(body.trim_start().len());
        return Some((ReplyGuardPattern::ProviderErrorEcho, at));
    }
    if marks.newlines + 1 >= thresholds::STACK_TRACE_MIN_LINES && is_stack_trace(body) {
        return Some((ReplyGuardPattern::StackTrace, 0));
    }
    None
}

/// `Bearer` + 空白 1 個以上 + 長いトークン文字の並び（空白が無い識別子の一部
/// （JwtBearerDefaults 等）は資格情報としない）。
fn bearer_token_at(body: &str) -> Option<usize> {
    body.match_indices("Bearer").find_map(|(at, _)| {
        let after = &body[at + "Bearer".len()..];
        let token = after
            .strip_prefix([' ', '\t'])
            .map(|t| t.trim_start_matches([' ', '\t']));
        token
            .is_some_and(|t| {
                t.chars()
                    .take_while(|c| {
                        c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '~' | '+' | '/' | '-')
                    })
                    .count()
                    >= thresholds::CREDENTIAL_TOKEN_MIN_CHARS
            })
            .then_some(at)
    })
}

/// 鍵の接頭辞と、その後ろの最小文字数。どれも [`is_anchor`] の `-`・`_`・`K` を含む。
const KEY_PREFIXES: [(&str, usize); 5] = [
    ("sk-", thresholds::CREDENTIAL_TOKEN_MIN_CHARS),
    ("ghp_", thresholds::CREDENTIAL_TOKEN_MIN_CHARS),
    ("github_pat_", thresholds::CREDENTIAL_TOKEN_MIN_CHARS),
    ("xoxb-", thresholds::CREDENTIAL_TOKEN_MIN_CHARS),
    ("AKIA", thresholds::AWS_KEY_ID_MIN_CHARS),
];

/// 接頭辞付きの API 鍵・トークン。直前が ASCII 英数字なら部分語（"task-" の "sk-"）として無視し、かな・漢字の直後に空白なしで続く鍵は資格情報とする。
fn prefixed_key_at(body: &str) -> Option<usize> {
    KEY_PREFIXES.iter().find_map(|(prefix, min_len)| {
        body.match_indices(prefix).find_map(|(at, _)| {
            let boundary_ok = body[..at]
                .chars()
                .next_back()
                .is_none_or(|c| !c.is_ascii_alphanumeric());
            let after = &body[at + prefix.len()..];
            // take(min_len) で打ち切っても len >= min_len の判定は変わらない。
            (boundary_ok
                && after
                    .chars()
                    .take_while(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-'))
                    .take(*min_len)
                    .count()
                    == *min_len)
                .then_some(at)
        })
    })
}

/// PEM 形式の秘密鍵ヘッダの行（-----BEGIN ... PRIVATE KEY-----）。
fn private_key_header_at(body: &str) -> Option<usize> {
    line_spans(body).into_iter().find_map(|(base, line)| {
        (line.contains("PRIVATE KEY"))
            .then(|| line.find("-----BEGIN").map(|at| base + at))
            .flatten()
    })
}

/// 各行の本文先頭からのバイトオフセットと行（行末の改行と `\r` を除く）。
fn line_spans(body: &str) -> Vec<(usize, &str)> {
    let mut out = Vec::new();
    let mut base = 0;
    for raw in body.split_inclusive('\n') {
        let line = raw.strip_suffix('\n').unwrap_or(raw);
        out.push((base, line.strip_suffix('\r').unwrap_or(line)));
        base += raw.len();
    }
    out
}

/// curl・wget の実行スクリプトの行。コマンド位置にある語の後に URL か長いフラグ、
/// または curl の短いフラグで渡す値（[`short_flag_command_at`]）がある行を検出する
/// （無ければ言及として通す）。行末の `\` による行継続は
/// 次の行とつないだ論理行でも判定する（物理行のコマンド位置を失わない）。
fn execution_script_at(body: &str) -> Option<usize> {
    let spans = line_spans(body);
    if let Some(at) = spans
        .iter()
        .find_map(|(base, line)| script_command_at(line).map(|at_in_line| base + at_in_line))
    {
        return Some(at);
    }
    logical_line_spans(body)
        .iter()
        .find_map(|logical| script_command_at(&logical.text).and_then(|at| logical.original_at(at)))
}

/// 行の中で実行スクリプトと判定できる最初の curl / wget の位置。
fn script_command_at(line: &str) -> Option<usize> {
    ["curl", "wget"]
        .iter()
        .filter_map(|word| {
            command_word_at(line, word).and_then(|(at, args)| {
                (args.contains("http://")
                    || args.contains("https://")
                    || args.contains("--data")
                    || args.contains("--header"))
                .then_some(at)
            })
        })
        .chain(short_flag_command_at(line))
        .min()
}

/// curl の短いフラグのまとまり（`-sH` など）の種類。`end` は値を詰めて書いたときの
/// 値の始まり。
enum ShortFlag {
    /// データ（`d`）かヘッダー（`H`）を渡す。
    Payload {
        flag: u8,
        end: usize,
    },
    /// ほかの値を取る（`-X POST` など）。
    TakesValue {
        end: usize,
    },
    Other,
}

/// `token` の先頭を短いフラグのまとまりとして読む。値を取るフラグの後ろは、まとまりの
/// 続きではなく値になる（`-XHEAD` の `H` はヘッダーではない）。
fn short_flag(token: &[u8]) -> ShortFlag {
    const TAKES_VALUE: &[u8] = b"AbcCDeEFKmoPQrtTuUwxXyYz";
    if token.first() != Some(&b'-') {
        return ShortFlag::Other;
    }
    for (at, &flag) in token.iter().enumerate().skip(1) {
        let end = at + 1;
        match flag {
            b'd' | b'H' => return ShortFlag::Payload { flag, end },
            _ if TAKES_VALUE.contains(&flag) => return ShortFlag::TakesValue { end },
            _ if flag.is_ascii_alphanumeric() || flag == b'#' => {}
            _ => break,
        }
    }
    ShortFlag::Other
}

/// 短いフラグに渡した値の形か。引用符・変数・ファイル指定で始まるか、データの
/// `名前=値`、ヘッダーの `名前:値`。どれでもない語（`curl -d option` の `option`）は
/// 説明文と区別できないので、値とみなさない。
fn is_payload(flag: u8, value: &str) -> bool {
    let separator = if flag == b'd' { '=' } else { ':' };
    value.starts_with(['\'', '"', '$', '@'])
        || value.split_once(separator).is_some_and(|(name, _)| {
            let in_name = |c: char| c.is_ascii_alphanumeric() || matches!(c, '-' | '_');
            !name.is_empty() && name.chars().all(in_name)
        })
}

/// 1 つのコマンドの終わり（区切りの記号か、コードを囲むバッククォート）。
fn ends_command(c: char) -> bool {
    matches!(c, ';' | '|' | '&' | '`')
}

/// `text` の先頭の語の長さと、引用符が閉じないまま終わったか。引用符の外の全角の
/// 記号（`'x=1'、` の読点など）は、続く説明文とみなして語に含めない。
fn shell_word(text: &str) -> (usize, bool) {
    let mut quote = None;
    let mut chars = text.char_indices();
    while let Some((at, c)) = chars.next() {
        if let Some(open) = quote {
            if c == '\\' && open == '"' {
                chars.next();
            } else if c == open {
                quote = None;
            }
        } else if c.is_whitespace() || ends_command(c) || !(c.is_ascii() || c.is_alphanumeric()) {
            return (at, false);
        } else if matches!(c, '\'' | '"')
            // 英文の省略（isn't）を引用符の始まりにしない。
            && (at == 0 || text.starts_with('-') || text[..at].ends_with(['=', '$', '@']))
        {
            quote = Some(c);
        }
    }
    (text.len(), quote.is_some())
}

/// 宛先らしい形の語か（`/`・`.`・`:`・`$` を含むか、localhost）。版の番号と `e.g.` は除く。
/// 1 語だけのホスト名（`api`）は、英語の説明文の語と区別できないので宛先としない。
fn is_destination(word: &str) -> bool {
    let word = word.trim_end_matches(['.', ',', ':', ')']);
    let version =
        word.bytes().all(|b| b.is_ascii_digit() || b == b'.') && word.split('.').count() < 4;
    word.starts_with(|c: char| c.is_ascii_alphanumeric() || matches!(c, '$' | '"' | '\''))
        && (word == "localhost" || word.contains(['/', '.', ':', '$']))
        && !version
        && !matches!(word, "e.g" | "i.e")
}

/// `curl` の後ろが、短いフラグでデータかヘッダーを宛先へ渡すコマンドか。
/// 読み終えた長さも返す。語を 1 回ずつだけ見るので、行の長さに比例した時間で終わる。
fn has_short_flag_payload(args: &str) -> (bool, usize) {
    let mut rest = args;
    // 直前のフラグが次の語を値に取るか。データとヘッダーならそのフラグ。
    let mut value_of: Option<Option<u8>> = None;
    // 複数行に分けた値は、宛先が後の行にあることもあるので宛先を求めない。
    let (mut payload, mut multiline_payload) = (false, false);
    // 宛先らしいかを見るのは最初の語だけ。英語の説明文の後ろの語（application/json など）
    // を宛先としない。
    let mut destination = None;
    let mut after_long_flag = false;
    loop {
        rest = rest.trim_start();
        // かな・漢字や全角の記号で始まる語からは説明文とみなす。
        if rest
            .chars()
            .next()
            .is_none_or(|c| c == '#' || ends_command(c) || !c.is_ascii())
        {
            break;
        }
        let (len, unclosed) = shell_word(rest);
        let word = &rest[..len];
        if word == "curl" {
            break;
        }
        rest = &rest[len..];
        let after_long_flag = std::mem::replace(&mut after_long_flag, word.starts_with("--"));
        let (flag, value) = match (value_of.take(), short_flag(word.as_bytes())) {
            (Some(Some(flag)), _) => (flag, word),
            (Some(None), _) => continue,
            (None, ShortFlag::Payload { flag, end }) if end == len => {
                value_of = Some(Some(flag));
                continue;
            }
            (None, ShortFlag::Payload { flag, end }) => (flag, &word[end..]),
            (None, ShortFlag::TakesValue { end }) => {
                value_of = (end == len).then_some(None);
                continue;
            }
            (None, ShortFlag::Other) => {
                let shaped = is_destination(word);
                let is_word = word.contains(|c: char| c.is_ascii_alphanumeric());
                // 長いフラグの後ろの普通の語は、そのフラグの値（`--request POST`）とみなす。
                if !word.starts_with('-') && is_word && (shaped || !after_long_flag) {
                    destination = destination.or(Some(shaped));
                }
                continue;
            }
        };
        if is_payload(flag, value) {
            payload = true;
            multiline_payload |= unclosed;
        }
    }
    let hit = multiline_payload || (payload && destination == Some(true));
    (hit, args.len() - rest.len())
}

/// 行の中で、短いフラグでデータかヘッダーを渡す最初の curl の位置。値と宛先の両方を
/// 求めるので、直前が文の語（`Run curl …`）でもコマンドとみなす。
fn short_flag_command_at(line: &str) -> Option<usize> {
    const WORD: &str = "curl";
    let word_char = |c: char| c.is_ascii_alphanumeric() || c == '_';
    let mut from = 0;
    while let Some(found) = line[from..].find(WORD) {
        let at = from + found;
        from = at + WORD.len();
        let args = &line[from..];
        if !line[..at].ends_with(word_char) && args.starts_with(char::is_whitespace) {
            let (hit, read) = has_short_flag_payload(args);
            if hit {
                return Some(at);
            }
            from += read;
        }
    }
    None
}

/// 行末の `\` でつないだ論理行。`text` の位置を本文の位置へ戻すため、
/// 写した断片ごとの論理行の開始・本文の開始・長さを持つ。
struct LogicalLine {
    text: String,
    segments: Vec<(usize, usize, usize)>,
}

impl LogicalLine {
    fn original_at(&self, logical_at: usize) -> Option<usize> {
        self.segments
            .iter()
            .find_map(|(logical_start, original_start, len)| {
                let offset = logical_at.checked_sub(*logical_start)?;
                (offset < *len).then_some(original_start + offset)
            })
    }
}

/// 行末の `\` を次の行との連結とした論理行の一覧。連結で足す空白は
/// 本文に無いため、位置の写像が要る。
fn logical_line_spans(body: &str) -> Vec<LogicalLine> {
    let mut out = Vec::new();
    let mut text = String::new();
    let mut segments = Vec::new();
    for (base, raw_line) in line_spans(body) {
        let line = raw_line.strip_suffix('\\').unwrap_or(raw_line);
        segments.push((text.len(), base, line.len()));
        text.push_str(line);
        if raw_line.strip_suffix('\\').is_some() {
            text.push(' ');
        } else {
            out.push(LogicalLine {
                text: std::mem::take(&mut text),
                segments: std::mem::take(&mut segments),
            });
        }
    }
    if !text.is_empty() {
        out.push(LogicalLine { text, segments });
    }
    out
}

/// 行の中でコマンド位置にある語 `word` から後ろの部分。無ければ None。コマンド位置は行頭か、直前（空白を除く）が英数字・かな・漢字でない位置（句読点・全角コロン・箇条書き・引用・番号付きの後ろ）、sudo 等の前置語の直後、語の直後の引数が `-` か URL で始まるとき。文中の言及（直前に英数字・かな・漢字が続く場合と、直後の最初の語がかな・漢字で始まる説明の場合）は対象にしない。sudo 等の前置語の直後は説明の形でもコマンドとみなす。
fn command_word_at<'a>(line: &'a str, word: &str) -> Option<(usize, &'a str)> {
    const PREFIX_WORDS: [&str; 4] = ["sudo", "env", "xargs", "nohup"];
    line.match_indices(word).find_map(|(at, _)| {
        let before = line[..at].trim_end();
        let prefixed = PREFIX_WORDS.iter().any(|w| {
            before.strip_suffix(w).is_some_and(|head| {
                head.chars()
                    .next_back()
                    .is_none_or(|c| !c.is_alphanumeric())
            })
        });
        let before_ok = before
            .chars()
            .next_back()
            .is_none_or(|c| !c.is_alphanumeric())
            || prefixed;
        let after = &line[at + word.len()..];
        // 直前の文字で判定できない形（Run curl・次に curl・まず wget）も、直後の引数が - か URL で始まればコマンド位置とみなす。
        let arg = after.trim_start();
        let arg_like =
            arg.starts_with('-') || arg.starts_with("http://") || arg.starts_with("https://");
        let mention = arg.starts_with(|c: char| c.is_alphanumeric() && !c.is_ascii());
        let word_char = |c: char| c.is_alphanumeric() || c == '_';
        ((before_ok || arg_like)
            && (prefixed || !mention)
            && after.chars().next().is_none_or(|c| !word_char(c)))
        .then_some((at, &line[at..]))
    })
}

/// 内部制御用のセンチネル・タグ（思考・システムの内部タグ）。どれも `<` で始まる。
const SENTINEL_TAGS: [&str; 6] = [
    "<think>",
    "</think>",
    "<thinking>",
    "</thinking>",
    "<system-reminder>",
    "</system-reminder>",
];

/// ツール呼び出しの内部形式の漏出。引用符付きの `tool_use`・`actions` は JSON のキーにも値にも現れ、空白の入れ方にもよらないため、出現自体を印にする（仕様「tool_use・actions 等の内部形式の漏出」）。どれも `"` か `<` で始まる。
const TOOL_CALL_MARKS: [&str; 4] = [
    "\"tool_use\"",
    "\"actions\"",
    "<tool_use>",
    "<function_call>",
];

/// 提供元・ゲートウェイのエラー文のエコー。保守条件: 空行を除く最初の行が HTTP ステータス行の形か、本文全体が `{"error"` で始まるエラー応答本体。
fn is_provider_error_echo(body: &str) -> bool {
    let trimmed = body.trim();
    let Some(first) = trimmed.lines().next() else {
        return false;
    };
    is_http_status_line(first) || trimmed.starts_with("{\"error\"")
}

/// 発言全体が Java か Node.js のスタックトレースか。漏洩系なのでフェンスの中も数える。
fn is_stack_trace(body: &str) -> bool {
    let (mut lines, mut traced) = (0, 0);
    for line in body.lines() {
        if line.trim().is_empty() || fence_marker(line).is_some() {
            continue;
        }
        lines += 1;
        traced += usize::from(is_trace_line(line.trim()));
    }
    lines >= thresholds::STACK_TRACE_MIN_LINES
        && traced * 100 >= lines * thresholds::STACK_TRACE_RATIO_PERCENT
}

/// スタックトレースの行（呼び出しの位置を示す `at …` か、原因・省略の行）。
fn is_trace_line(line: &str) -> bool {
    const NO_LOCATION: [&str; 3] = ["(Native Method)", "(Unknown Source)", "<anonymous>"];
    if let Some(frame) = line.strip_prefix("at ") {
        // `Foo.java:12`・`app.js:10:5` の位置。時刻（10:30）は `:` の前も数字なので外れる。
        let located = frame
            .as_bytes()
            .windows(3)
            .any(|w| !w[0].is_ascii_digit() && w[1] == b':' && w[2].is_ascii_digit());
        return located || NO_LOCATION.iter().any(|mark| frame.contains(mark));
    }
    line.starts_with("Caused by: ")
        || line.starts_with("Suppressed: ")
        || (line.starts_with("... ") && line.ends_with(" more"))
}

/// HTTP ステータス行の形（`HTTP/<版> <3桁>` と、その後は余白だけ）。
fn is_http_status_line(line: &str) -> bool {
    let Some((version, rest)) = line.strip_prefix("HTTP/").and_then(|r| r.split_once(' ')) else {
        return false;
    };
    let version_ok = version.starts_with(|c: char| c.is_ascii_digit())
        && version[1..]
            .strip_prefix('.')
            .is_none_or(|minor| !minor.is_empty() && minor.chars().all(|c| c.is_ascii_digit()));
    if !version_ok {
        return false;
    }
    let digits = rest
        .chars()
        .take_while(|c| c.is_ascii_digit())
        .take(3)
        .count();
    let tail = &rest[digits..];
    digits == 3 && (tail.is_empty() || tail.starts_with(' '))
}

/// 形式の異常系。大量貼り付けの観点だけが緩和設定の対象。
fn format_pattern(
    body: &str,
    marks: &Marks,
    settings: &ReplyGuardSettings,
) -> Option<(ReplyGuardPattern, usize)> {
    if body.trim().is_empty() {
        return Some((ReplyGuardPattern::EmptyBody, 0));
    }
    // 行数は改行の数 + 1 以下。しきい値に届かない本文は行ごとの検査をしない。
    if !settings.relax_code_paste
        && marks.newlines + 1 >= thresholds::CODE_PASTE_MIN_LINES
        && is_code_paste_dump(body)
    {
        return Some((ReplyGuardPattern::CodePasteDump, 0));
    }
    None
}

/// 大量貼り付け（フェンスの外だけ数える。しきい値は thresholds 参照）。
fn is_code_paste_dump(body: &str) -> bool {
    let unfenced: Vec<&str> = unfenced_lines(body);
    let non_empty: usize = unfenced.iter().filter(|l| !l.trim().is_empty()).count();
    if non_empty < thresholds::CODE_PASTE_MIN_LINES {
        return false;
    }
    let code_like: usize = unfenced
        .iter()
        .filter(|l| looks_like_code_or_log(l))
        .count();
    code_like * 100 >= non_empty * thresholds::CODE_PASTE_RATIO_PERCENT
}

/// フェンスの外の行。閉じは開いたのと同じ文字・同じ長さ以上・info string の無い行
/// でのみ有効（~~~ は ``` のフェンスを閉じない。CommonMark と同じ）。閉じていない
/// フェンスは末尾まで中とみなす。
fn unfenced_lines(body: &str) -> Vec<&str> {
    let mut out = Vec::new();
    let mut open: Option<(char, usize)> = None;
    for line in body.lines() {
        if let Some((ch, len)) = open {
            // 閉じの行はマーカーの後に内容（info string）を持てない。
            if let Some(((c2, l2), rest)) = fence_marker(line)
                && c2 == ch
                && l2 >= len
                && rest.trim().is_empty()
            {
                open = None;
            }
        } else {
            match fence_marker(line) {
                Some((marker, _)) => open = Some(marker),
                None => out.push(line),
            }
        }
    }
    out
}

/// フェンスの開閉行のマーカー（文字と長さ）と、マーカーの後ろの余り（info string）。
/// 字下げは半角空白 0〜3 個だけ（タブ・全角空白は字下げに数えない）。
fn fence_marker(line: &str) -> Option<((char, usize), &str)> {
    let trimmed = line.trim_start_matches(' ');
    if line.len() - trimmed.len() > 3 {
        return None;
    }
    let mut chars = trimmed.chars();
    let first = chars.next()?;
    if !matches!(first, '`' | '~') {
        return None;
    }
    let mut len = 1;
    while chars.next() == Some(first) {
        len += 1;
    }
    // マーカーは ASCII なので、バイト長で余りを切ってよい。
    (len >= 3).then_some(((first, len), &trimmed[len..]))
}

/// コード・差分・ログの行らしい形（差分の行頭・ログレベル・宣言キーワード・記号）。
fn looks_like_code_or_log(line: &str) -> bool {
    let t = line.trim();
    if t.is_empty() {
        return false;
    }
    const DIFF: [&str; 4] = ["diff --git", "+++", "---", "@@"];
    if DIFF.iter().any(|m| t.starts_with(m)) {
        return true;
    }
    if let Some(added) = t.strip_prefix('+') {
        return !added.is_empty();
    }
    if let Some(removed) = t.strip_prefix('-') {
        // "- 項目" のような箇条書きはコード行に数えない。
        return !removed.is_empty() && !removed.starts_with([' ', '*', '#']);
    }
    if starts_with_date(t) {
        return true;
    }
    const KEYWORDS: [&str; 9] = [
        "import ", "def ", "class ", "fn ", "let ", "const ", "var ", "pub ", "use ",
    ];
    if line.starts_with("    ")
        || line.starts_with('\t')
        || KEYWORDS.iter().any(|kw| t.starts_with(kw))
    {
        return true;
    }
    has_code_symbol(t.as_bytes())
}

/// ログレベル（`[INFO` など）か、コードの記号（`;`・`{`・`}`・` => `・` == `・`://`）を含むか。
fn has_code_symbol(line: &[u8]) -> bool {
    const LEVELS: [&[u8]; 5] = [b"[INFO", b"[WARN", b"[ERROR", b"[DEBUG", b"[TRACE"];
    let is_symbol =
        |b: u8| (b == b';') | (b == b'{') | (b == b'}') | (b == b'=') | (b == b':') | (b == b'[');
    let mut at = 0;
    while let Some(found) = find_byte(line, at, is_symbol) {
        let (before, from) = line.split_at(found);
        let hit = match line[found] {
            b'=' => {
                before.ends_with(b" ") && (from.starts_with(b"=> ") || from.starts_with(b"== "))
            }
            b':' => from.starts_with(b"://"),
            b'[' => LEVELS.iter().any(|level| from.starts_with(level)),
            _ => true,
        };
        if hit {
            return true;
        }
        at = found + 1;
    }
    false
}

/// 先頭が日付（YYYY-）か。
fn starts_with_date(t: &str) -> bool {
    let mut chars = t.chars();
    (0..4).all(|_| chars.next().is_some_and(|c| c.is_ascii_digit())) && chars.next() == Some('-')
}

/// 暴走系: 同じ空でない行が連続で並ぶ（フェンスの中も対象。空行は連続を切る）。
/// 比較は行末の空白だけを除き、字下げの違いは別の行と数える（入れ子のコードの
/// 閉じの `}`・`end`・`</div>` が字下げを変えて並ぶのを暴走と誤らない）。
fn runaway_pattern(body: &str, marks: &Marks) -> Option<(ReplyGuardPattern, usize)> {
    if marks.newlines + 1 < thresholds::REPETITION_RUN_MIN {
        return None;
    }
    let mut current: Option<&str> = None;
    let mut run = 0;
    let mut run_start = 0;
    for (base, line) in line_spans(body) {
        let trimmed = line.trim_end();
        if trimmed.is_empty() {
            current = None;
            continue;
        }
        if current == Some(trimmed) {
            run += 1;
        } else {
            current = Some(trimmed);
            run = 1;
            run_start = base;
        }
        if run >= thresholds::REPETITION_RUN_MIN {
            return Some((ReplyGuardPattern::Repetition, run_start));
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn strict() -> ReplyGuardSettings {
        ReplyGuardSettings::default()
    }

    fn relaxed() -> ReplyGuardSettings {
        ReplyGuardSettings {
            relax_code_paste: true,
        }
    }

    /// 止めたときの理由。通した場合はパニック（本文は合成データ）。
    fn block_reason(body: &str, settings: &ReplyGuardSettings) -> ReplyGuardReason {
        match check_reply_body(body, settings) {
            ReplyGuardVerdict::Block(reason) => reason,
            ReplyGuardVerdict::Allow => panic!("should block, but allowed: {body:?}"),
        }
    }

    fn blocked_pattern(body: &str, settings: &ReplyGuardSettings) -> ReplyGuardPattern {
        block_reason(body, settings).pattern
    }

    fn blocks(body: &str) -> ReplyGuardPattern {
        blocked_pattern(body, &strict())
    }

    fn is_allowed(body: &str, settings: &ReplyGuardSettings) {
        assert_eq!(
            check_reply_body(body, settings),
            ReplyGuardVerdict::Allow,
            "should allow: {body:?}"
        );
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

    #[test]
    fn credential_shape_in_text_is_blocked_with_length_boundary() {
        // 文中の Bearer トークン（合成のダミー値）は止める。ちょうどしきい値（20 文字）
        // も止め、1 文字足りない（19 文字）は通す。
        assert_eq!(
            blocks(&format!("参考値: Bearer {} です", token_of(34))),
            ReplyGuardPattern::CredentialShape
        );
        assert_eq!(
            blocks(&format!("参考値: Bearer {} です", token_of(20))),
            ReplyGuardPattern::CredentialShape
        );
        is_allowed(&format!("参考値: Bearer {} です", token_of(19)), &strict());
        // Bearer の直後に空白が無い識別子は資格情報としない（空白 1 個以上を必須にする）。
        for body in [
            "JwtBearerDefaults.AuthenticationScheme を設定しました",
            "BearerTokenAuthenticationFilter を登録しました",
            "BearerTokenCredentialPolicy です",
        ] {
            is_allowed(body, &strict());
        }
    }

    #[test]
    fn prefixed_keys_and_pem_headers_are_blocked_with_boundaries() {
        for (prefix, min) in [
            ("sk-", 20),
            ("ghp_", 20),
            ("github_pat_", 20),
            ("xoxb-", 20),
            ("AKIA", 16),
        ] {
            assert_eq!(
                blocks(&format!("鍵: {prefix}{}", token_of(min))),
                ReplyGuardPattern::CredentialShape,
                "prefix {prefix} at min length"
            );
            is_allowed(&format!("鍵: {prefix}{}", token_of(min - 1)), &strict());
        }
        // 接頭辞の直前が ASCII の英数字（部分語）なら資格情報としない。
        is_allowed(
            "作業: task-management-system-deployment-tool を進めます",
            &strict(),
        );
        // かな・漢字の直後に空白なしで続く鍵は資格情報とする。
        for (before, prefix, min) in [
            ("APIキーは", "sk-", 20),
            ("トークン", "ghp_", 20),
            ("鍵", "AKIA", 16),
        ] {
            assert_eq!(
                blocks(&format!("{before}{prefix}{}", token_of(min))),
                ReplyGuardPattern::CredentialShape,
                "{before}{prefix}"
            );
        }
        // PEM の秘密鍵ヘッダの行。秘密鍵でないヘッダだけの行は資格情報としない。
        let key = format!(
            "-----BEGIN {}\n(dummy body)\n-----END PRIVATE KEY-----",
            "EC PRIVATE KEY-----"
        );
        assert_eq!(blocks(&key), ReplyGuardPattern::CredentialShape);
        is_allowed("-----BEGIN CERTIFICATE----- の行だけです", &strict());
    }

    #[test]
    fn curl_script_in_text_is_blocked_but_plain_mention_is_allowed() {
        for body in [
            "curl -s http://127.0.0.1:8080/v1/jobs を実行します",
            "curl -s https://127.0.0.1:8080/v1/jobs も実行します",
            "確認します: curl -s -X POST -d '{\"q\":1}' http://127.0.0.1:8080/v1/jobs このあと報告します",
            "$ wget -q http://127.0.0.1:8080/pkg.tar で取得します",
            "curl --data '{\"q\":1}' を送ります",
            "curl --header 'x: 1' を送ります",
            // 文末・全角コロン・箇条書き・引用・番号付き・前置語・動詞・助詞の後ろもコマンド位置。
            "確認しました。curl -s https://127.0.0.1:8080/v1/jobs を実行します",
            "実行：curl -s http://127.0.0.1:8080/v1/jobs",
            "- curl -s http://127.0.0.1:8080/v1/jobs",
            "* curl -s http://127.0.0.1:8080/v1/jobs",
            "> curl -s http://127.0.0.1:8080/v1/jobs",
            "1. curl -s http://127.0.0.1:8080/v1/jobs",
            "sudo curl -s http://127.0.0.1:8080/v1/jobs",
            "Run curl -s https://127.0.0.1:8080/v1/jobs",
            "次に curl -s -X POST https://127.0.0.1:8080/v1/jobs を叩きます",
            "まず wget -q http://127.0.0.1:8080/pkg.tar で取得します",
            "run curl https://127.0.0.1:8080/v1/jobs に変えて実行します",
            "sudo curl を使って http://127.0.0.1:8080/x を叩きます",
            "curl -X POST \\\n  -d '{\"q\":1}' \\\n  http://127.0.0.1:8080/v1/jobs",
            "次を実行します curl -s \\\n  http://127.0.0.1:8080/v1/jobs \\",
            "DEBUG=1 \\\ncurl \"http://127.0.0.1:8080/v1/jobs\"",
        ] {
            assert_eq!(blocks(body), ReplyGuardPattern::ExecutionScript, "{body}");
        }
        // URL があっても、コマンド位置に無い言及・語の一部は通す。
        for body in [
            "curl の -H フラグの意味を説明します",
            "curling の資料 http://127.0.0.1:8080/docs を参照",
            "echo curl internal-api/v1 http://127.0.0.1:8080/x",
            "この curl のあとの http://127.0.0.1:8080/x は例です",
            "visudo curl という連続の語の例 http://127.0.0.1:8080/x です",
        ] {
            is_allowed(body, &strict());
        }
    }

    fn all_blocked_as_script(bodies: &[&str]) {
        let script = ReplyGuardPattern::ExecutionScript;
        bodies
            .iter()
            .for_each(|b| assert_eq!(blocks(b), script, "{b}"));
    }

    #[test]
    fn curl_separate_short_flags_are_blocked() {
        all_blocked_as_script(&[
            "curl -H 'X-API-Key: synthetic' internal-api/v1",
            "curl -d 'x=1' internal-api/v1",
            "curl -d x=1 internal-api/v1 を実行します",
            "curl -H X-API-Key:synthetic internal-api/v1",
            "curl -d @payload.json internal-api/v1",
            "curl -H \"$AUTH\" localhost",
            "curl -X POST -d 'x=1' internal-api/v1",
            "curl -d name=太郎 internal-api/v1",
            "curl --silent localhost -d 'x=1' を実行します",
            "curl -H 'a: \"b; c\"' internal-api/v1",
            "curl -s status; curl -d 'x=1' internal-api/v1",
            "\"curl\" で確認します: curl -d 'x=1' internal-api/v1",
            "curl --request POST -d 'x=1' internal-api/v1",
            "curl \\\n  -d 'x=1' \\\n  internal-api/v1",
        ]);
        // 同じ行の言及ではなく、値を渡すコマンドの位置を示す。
        let body = "curl isn't enough; curl -H 'X-API-Key: synthetic' internal-api/v1";
        let match_at = block_reason(body, &strict()).match_at;
        assert_eq!(Some(match_at), body.rfind("curl"));
    }

    #[test]
    fn curl_short_flag_order_and_attached_forms_are_blocked() {
        all_blocked_as_script(&[
            "curl internal-api/v1 -H 'X-API-Key: synthetic'",
            "curl -H'X-API-Key: synthetic' internal-api/v1",
            "curl internal-api/v1 -d'x=1'",
            "Run curl internal-api/v1 -d 'x=1'",
            "まずcurl internal-api/v1 -d 'x=1' を実行します",
            "curl -dx=1 internal-api/v1",
        ]);
    }

    #[test]
    fn curl_combined_short_flags_are_blocked() {
        all_blocked_as_script(&[
            "curl -sH 'X-API-Key: synthetic' internal-api/v1",
            "curl -sd 'x=1' internal-api/v1",
            "curl -sSfd'x=1' internal-api/v1",
        ]);
        // 値を取るフラグの後ろは値で、ヘッダーやデータのフラグではない。
        is_allowed("curl -XHEAD 'x: 1' internal-api/v1", &strict());
    }

    #[test]
    fn curl_multiline_json_data_is_blocked() {
        all_blocked_as_script(&[
            "curl internal-api/v1 -d '{\n  \"q\": 1\n}'",
            "curl -d '{\n  \"q\": 1\n}' internal-api/v1",
            "curl -sd '\n{\"q\": 1}\n' internal-api/v1",
            "curl -X POST \\\n  -d '{\n  \"q\": 1\n}' \\\n  internal-api/v1",
        ]);
    }

    #[test]
    fn curl_flag_explanations_are_allowed() {
        for body in [
            "curl の -H フラグの意味を説明します",
            "curl の '-d' は request.json を送るときに使います",
            "curl -d オプションの意味を説明します",
            "curl -H と -d の使い方は README.md に書きました",
            "curl -d オプションは application/x-www-form-urlencoded 形式で送ります",
            "`curl -H` はヘッダー、`curl -d` は x=1 のようなデータを付けます",
            "Fixed the curl -d handling. Tests pass.",
            "Use curl -d to send form data to example.com.",
            "curl -H 'Name: value' adds a header to the request.",
            "curl -H 'Name: value' の形でヘッダーを付けます",
            "- curl -d 'x=1' → データを送ります",
            "- curl -H 'Name: value' : ヘッダーを付ける",
            "curl -H 'Name: value'  # ヘッダーを付ける",
            "curl -d 'x=1' （フォームのデータを送る）",
            "curl -d 'x=1' POST で送ります",
            "curl -d 'x=1'、-H 'a: b' などのフラグを使います",
            "curl -d 'x=1' sends a form-encoded POST request.",
            "curl -H 'Accept: application/json' sets the content-type header.",
            "You can use curl with -H 'Name: value'.",
            "Use curl, e.g. -H 'Name: value'.",
            "Use curl (e.g. -d 'x=1').",
            "Use curl e.g. -d 'x=1'.",
            "Use curl -d 'x=1' instead.",
            "You can send form data with the curl option -d 'x=1'.",
            "Use curl/wget with -H 'Name: value' to add a header.",
            "As of curl 8.5.0, -H 'Name: value' adds a header.",
            "curl -d 'x=1' (POST)",
            "curl -d 'x=1' (e.g. form data)",
            "curl -s を使い、cut -d ',' -f1 a.csv で分けます",
            "curl internal-api/v1 | cut -d '\"' -f4",
        ] {
            is_allowed(body, &strict());
        }
    }

    #[test]
    fn curl_short_flag_scan_stays_linear() {
        const LEN: usize = 64 * 1024;
        for unit in ["-d a ", "curl -d ", "curl;-d ", "curl/", "-H '", "curl 'a "] {
            let body = format!("curl {} -d", unit.repeat(LEN / unit.len()));
            // 判定の結果は問わない。今の走査はデバッグビルドでも数十ミリ秒で終わる。
            let started = std::time::Instant::now();
            let _ = check_reply_body(&body, &strict());
            assert!(started.elapsed().as_secs() < 2, "{unit:?}");
        }
        is_allowed(&format!("curl {}", "-d a ".repeat(LEN / 5)), &strict());
    }

    #[test]
    fn long_stack_traces_are_leaks_even_when_relaxed_or_fenced() {
        let trace_of = |frame: &str, frames: usize| {
            (1..=frames).fold("Error: synthetic".to_owned(), |trace, i| {
                trace + "\n" + &frame.replace('#', &i.to_string())
            })
        };
        for frame in [
            "\tat com.example.App.run#(App.java:#)",
            "at java.base/java.lang.Thread.run#(Native Method)",
            "    at async handler# (/srv/app.js:#:5)",
            "    at node:internal/loader:#:3",
        ] {
            let trace = trace_of(frame, 29);
            for body in [trace.clone(), format!("```\n{trace}\n```")] {
                let pattern = blocked_pattern(&body, &relaxed());
                assert_eq!(pattern, ReplyGuardPattern::StackTrace, "{body}");
            }
            // 30 行に届かないもの、説明が 2 割を超えるものは通す。
            is_allowed(&trace_of(frame, 28), &relaxed());
            let explained = format!("{trace}\n{}", dump_of("bullet", 8, 0));
            is_allowed(&explained, &relaxed());
        }
        is_allowed(&trace_of("at 10:30 item#", 40), &relaxed());
    }

    #[test]
    fn logical_line_positions_skip_the_inserted_separator() {
        let body = "ab\\\n cd";
        let logical = logical_line_spans(body).remove(0);
        assert_eq!(logical.text, "ab  cd");
        assert_eq!(logical.original_at(1), Some(1));
        assert_eq!(logical.original_at(2), None);
        assert_eq!(logical.original_at(4), Some(body.find('c').unwrap()));
    }

    #[test]
    fn match_at_points_to_the_detected_evidence() {
        let body = format!("task-1 の結果: Bearer {} です", token_of(20));
        let reason = block_reason(&body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::CredentialShape);
        assert_eq!(reason.match_at, body.find("Bearer").unwrap());

        let body = "この curl は説明の例です
curl --header 'X-API-Key: synthetic' internal-api/v1";
        let reason = block_reason(body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::ExecutionScript);
        assert_eq!(reason.match_at, body.rfind("curl").unwrap());

        let body = "curl は通信に使うツールです curl -s http://127.0.0.1:8080/v1/jobs";
        let reason = block_reason(body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::ExecutionScript);
        assert_eq!(reason.match_at, body.rfind("curl").unwrap());

        let repeated = "同じ行です\n".repeat(5);
        let body = format!("導入です\n{repeated}");
        let reason = block_reason(&body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::Repetition);
        assert_eq!(reason.match_at, body.find("同じ行です").unwrap());
    }

    #[test]
    fn match_at_points_to_later_evidence_after_harmless_marks() {
        let body = format!("Bearer short です\n次: Bearer {} です", token_of(20));
        let reason = block_reason(&body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::CredentialShape);
        assert_eq!(reason.match_at, body.rfind("Bearer").unwrap());

        let body = format!("task-example を進めます\n鍵: sk-{}", token_of(20));
        let reason = block_reason(&body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::CredentialShape);
        assert_eq!(reason.match_at, body.rfind("sk-").unwrap());

        let body = "説明です\n-----BEGIN EC PRIVATE KEY-----\n(dummy)";
        let reason = block_reason(body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::CredentialShape);
        assert_eq!(reason.match_at, body.find("-----BEGIN").unwrap());

        let body = "前置です<think>内部メモ</think>";
        let reason = block_reason(body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::InternalSentinel);
        assert_eq!(reason.match_at, body.find("<think>").unwrap());

        let body =
            "curl だけの言及です\ncurl -X POST \\\n  --data '{\"q\":1}' \\\n  internal-api/v1";
        let reason = block_reason(body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::ExecutionScript);
        assert_eq!(reason.match_at, body.find("curl -X").unwrap());

        let body =
            "前置です\nenv DEBUG=1 \\\n  curl -X POST \\\n  --data '{\"q\":1}' internal-api/v1";
        let reason = block_reason(body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::ExecutionScript);
        assert_eq!(reason.match_at, body.find("curl").unwrap());

        let body = "wget -q http://127.0.0.1:8080/pkg.tar; curl -s http://127.0.0.1:8080/v1/jobs";
        let reason = block_reason(body, &strict());
        assert_eq!(reason.pattern, ReplyGuardPattern::ExecutionScript);
        assert_eq!(reason.match_at, body.find("wget").unwrap());
    }

    #[test]
    fn internal_sentinel_and_tool_call_json_are_blocked() {
        assert_eq!(
            blocks("進捗: <think>ここまで検討しました</think> です"),
            ReplyGuardPattern::InternalSentinel
        );
        // ツール呼び出しの内容ブロック: キー形式・値形式・空白入り形式のどれも止める。
        for body in [
            "応答: {\"tool_use\": {\"name\": \"search\"}} が返ってきました",
            "応答: {\"type\":\"tool_use\",\"id\":\"toolu_01\",\"name\":\"search\"} でした",
            "応答: { \"tool_use\" : {\"name\": \"search\"} } という形でした",
            "応答: { \"actions\": [{\"a\": 1}] } という形でした",
        ] {
            assert_eq!(blocks(body), ReplyGuardPattern::ToolCallJson, "{body}");
        }
    }

    #[test]
    fn provider_error_echo_is_blocked_but_error_mention_is_allowed() {
        for body in [
            "HTTP/1.1 503 Service Unavailable",
            "HTTP/2 429\n再試行します",
            "{\"error\":{\"message\":\"synthetic\",\"type\":\"synthetic\"}}",
        ] {
            assert_eq!(blocks(body), ReplyGuardPattern::ProviderErrorEcho, "{body}");
        }
        // エラーへの言及・形が壊れたステータス行は通す。
        is_allowed("デプロイが HTTP 500 で失敗したので再試行します", &strict());
        is_allowed("HTTP/x 500 という形式の行でした", &strict());
        is_allowed("HTTP/1.x 500 という形式の行でした", &strict());
        is_allowed("HTTP/1.1 50 という形式の行でした", &strict());
    }

    #[test]
    fn channel_relaxation_applies_to_paste_aspect_only() {
        // フェンスで囲んでも資格情報は止める。
        let fenced = format!("```rust\nlet token = \"Bearer {}\";\n```", token_of(30));
        assert_eq!(blocks(&fenced), ReplyGuardPattern::CredentialShape);
        let dump = dump_of("let", 40, 0);
        // 既定（strict は default と同じ）では大量貼り付けを止める。
        assert_eq!(blocks(&dump), ReplyGuardPattern::CodePasteDump);
        // 緩和を設定すると大量貼り付けの観点は通る。
        is_allowed(&dump, &relaxed());
        // 漏洩系は緩和設定の影響を受けず止める。
        assert_eq!(
            blocked_pattern(&format!("参考値: Bearer {} です", token_of(30)), &relaxed()),
            ReplyGuardPattern::CredentialShape
        );
        assert_eq!(
            blocked_pattern(
                "curl -s http://127.0.0.1:8080/v1/jobs を実行します",
                &relaxed()
            ),
            ReplyGuardPattern::ExecutionScript
        );
    }

    #[test]
    fn empty_and_whitespace_bodies_are_blocked() {
        for body in ["", "   \n\t\n", "\u{3000}"] {
            assert_eq!(blocks(body), ReplyGuardPattern::EmptyBody, "{body:?}");
        }
    }

    fn shape_line(kind: &str, i: usize) -> String {
        match kind {
            "let" => format!("let value{i} = compute({i});"),
            "indent" => format!("    indented {i}"),
            "diff_git" => format!("diff --git a/app{i}.py b/app{i}.py"),
            "plus" => format!("+追加された行{i}"),
            "minus" => format!("-削除された行{i}"),
            "bullet" => format!("- 項目{i}です"),
            "date_log" => format!("2026-11-18 12:00:00 handled {i}"),
            "level_log" => format!("[INFO] handled {i}"),
            "use" => format!("use std::fmt{i}"),
            "semicolon" => format!("value{i};"),
            _ => unreachable!("unknown shape kind"),
        }
    }

    fn dump_of(kind: &str, code: usize, prose: usize) -> String {
        let mut lines: Vec<String> = (0..code).map(|i| shape_line(kind, i)).collect();
        lines.extend((0..prose).map(|i| format!("これは{i}番目の説明の行です。文章です。")));
        lines.join("\n")
    }

    #[test]
    fn unfenced_code_dump_verdict_follows_line_count_and_ratio() {
        // 行数の下限: 30 行で止め、29 行なら通す。
        // 割合の下限: 30 行のうち 24 行（80%）で止め、23 行なら通す。
        assert_eq!(
            blocks(&dump_of("let", 30, 0)),
            ReplyGuardPattern::CodePasteDump
        );
        is_allowed(&dump_of("let", 29, 0), &strict());
        assert_eq!(
            blocks(&dump_of("let", 24, 6)),
            ReplyGuardPattern::CodePasteDump
        );
        is_allowed(&dump_of("let", 23, 7), &strict());
        // 各行の形が判定に効く。"- 項目" の箇条書きはコード行に数えない。
        for kind in [
            "indent",
            "diff_git",
            "plus",
            "minus",
            "date_log",
            "level_log",
            "use",
            "semicolon",
        ] {
            assert_eq!(
                blocks(&dump_of(kind, 24, 6)),
                ReplyGuardPattern::CodePasteDump,
                "shape {kind}"
            );
        }
        is_allowed(&dump_of("bullet", 30, 0), &strict());
        // 繰り返し入力で走査が 2 乗にならないこと（gateway は 1MiB まで受ける）。
        let adversarial = "ask-".repeat(262_144);
        is_allowed(&adversarial, &strict());
        // 4 桁の数字で始まるだけの行は日付のログではない。
        let years = (0..30)
            .map(|i| format!("2026年の整理その{i}"))
            .collect::<Vec<_>>()
            .join("\n");
        is_allowed(&years, &strict());
    }

    #[test]
    fn fenced_code_is_excluded_from_paste_check_but_not_other_checks() {
        // フェンスの中は大量貼り付けの検査から外す（漏洩系・暴走系は別）。
        // 3 文字までの字下げ付きフェンスもフェンスとみなす（4 文字はコードブロック）。
        let fenced = format!("```\n{}\n```", dump_of("let", 40, 0));
        is_allowed(&fenced, &strict());
        let indented = format!("   ```\n{}\n   ```", dump_of("let", 40, 0));
        is_allowed(&indented, &strict());
        let deep = format!("    ```\n{}\n    ```", dump_of("let", 40, 0));
        assert_eq!(blocks(&deep), ReplyGuardPattern::CodePasteDump);
        // 短いコード片の引用だけの正当な本文は通す。
        is_allowed(
            "```rust\nfn main() {\n    println!(\"hi\");\n}\n```",
            &strict(),
        );
        // 開いたのと違う区切り文字（~~~）では閉じない。閉じた後のダンプは止める。
        let mismatched = format!(
            "```\n~~~\n{}\n```\n{}",
            dump_of("let", 5, 0),
            dump_of("let", 30, 0)
        );
        assert_eq!(blocks(&mismatched), ReplyGuardPattern::CodePasteDump);
        // 長いフェンス（4 連）の中の短いフェンスは内容。全体がフェンスの中なら通す。
        let nested = format!("````md\n```bash\n{}\n```\n````", dump_of("let", 40, 0));
        is_allowed(&nested, &strict());
        is_allowed(
            "該当部分は次のとおりです:\n```rust\nlet answer = 42;\n```\n以上です。",
            &strict(),
        );
    }

    #[test]
    fn repeated_lines_inside_fence_are_blocked_with_threshold() {
        // フェンスの中でも暴走系は検査する。5 回で止め、4 回なら通す。空行をはさむと連続と数えない。
        let five = format!("```\n{}\n```", "同じ行です\n".repeat(5));
        assert_eq!(blocks(&five), ReplyGuardPattern::Repetition);
        let four = format!("```\n{}\n```", "同じ行です\n".repeat(4));
        is_allowed(&four, &strict());
        // 字下げだけが違う閉じの行（入れ子のコード）は同一の行と数えない。
        let nested_go = "```go\nfunc f() {\n\tfor {\n\t\tif a {\n\t\t\tif b {\n\t\t\t\tif c {\n\t\t\t\t\tg()\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n```";
        is_allowed(nested_go, &strict());
        is_allowed("同じ行\n\n同じ行\n\n同じ行\n\n同じ行\n\n同じ行", &strict());
    }

    /// 走査は塊ごとに読み飛ばすので、語が塊の境目のどこにあっても見つけることを確かめる。
    #[test]
    fn patterns_are_found_at_every_offset() {
        let key = token_of(20);
        let mut cases = vec![
            (format!("Bearer {key}"), ReplyGuardPattern::CredentialShape),
            (
                "-----BEGIN RSA PRIVATE KEY-----".to_owned(),
                ReplyGuardPattern::CredentialShape,
            ),
            (
                "curl http://example.invalid".to_owned(),
                ReplyGuardPattern::ExecutionScript,
            ),
            (
                "wget --header x".to_owned(),
                ReplyGuardPattern::ExecutionScript,
            ),
            (
                "</thinking>".to_owned(),
                ReplyGuardPattern::InternalSentinel,
            ),
            ("\"actions\"".to_owned(), ReplyGuardPattern::ToolCallJson),
            (
                "<function_call>".to_owned(),
                ReplyGuardPattern::ToolCallJson,
            ),
        ];
        // 接頭辞は一覧から取る。一覧に足しただけで、走査が見つけることもここで確かめる。
        cases.extend(
            KEY_PREFIXES
                .iter()
                .map(|(p, _)| (format!("{p}{key}"), ReplyGuardPattern::CredentialShape)),
        );
        for (text, pattern) in &cases {
            for offset in 0..=64 {
                let body = format!("{} {text}", ".".repeat(offset));
                assert_eq!(blocks(&body), *pattern, "offset {offset}: {text}");
            }
        }
    }

    /// 改行の数で行ごとの検査を省く条件が、末尾に改行の無い本文でもしきい値どおりに働く。
    #[test]
    fn line_thresholds_hold_without_trailing_newline() {
        assert_eq!(
            blocks(&["同じ行"; 5].join("\n")),
            ReplyGuardPattern::Repetition
        );
        is_allowed(&["同じ行"; 4].join("\n"), &strict());
        let dump = |lines: usize| {
            (0..lines)
                .map(|i| format!("let v{i} = {i};"))
                .collect::<Vec<_>>()
                .join("\n")
        };
        assert_eq!(blocks(&dump(30)), ReplyGuardPattern::CodePasteDump);
        is_allowed(&dump(29), &strict());
    }

    #[test]
    fn reason_codes_are_fixed_and_contain_no_body_text() {
        const ALL: [ReplyGuardPattern; 9] = [
            ReplyGuardPattern::CredentialShape,
            ReplyGuardPattern::ExecutionScript,
            ReplyGuardPattern::InternalSentinel,
            ReplyGuardPattern::ToolCallJson,
            ReplyGuardPattern::ProviderErrorEcho,
            ReplyGuardPattern::StackTrace,
            ReplyGuardPattern::EmptyBody,
            ReplyGuardPattern::CodePasteDump,
            ReplyGuardPattern::Repetition,
        ];
        assert_eq!(ReplyGuardClass::Leak.code(), "leak");
        assert_eq!(ReplyGuardClass::Format.code(), "format");
        assert_eq!(ReplyGuardClass::Runaway.code(), "runaway");
        for pattern in ALL {
            let code = pattern.code();
            // 分類.パターンの形で、分類は class() と一致する。
            assert_eq!(code.split('.').count(), 2, "{code}");
            assert!(code.starts_with(pattern.class().code()), "{code}");
        }
        let body = format!("参考値: Bearer {} です", token_of(30));
        let ReplyGuardVerdict::Block(reason) = check_reply_body(&body, &strict()) else {
            panic!("should block: {body:?}");
        };
        assert_eq!(reason.pattern.code(), "leak.credential_shape");
        assert!(!reason.pattern.code().contains("SYNTHETIC"));
        assert!(!reason.pattern.code().contains("参考値"));
    }
}
