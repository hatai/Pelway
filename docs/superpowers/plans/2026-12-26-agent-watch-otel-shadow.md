# agent-watch の OTel 受信口と並行測定（shadow）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 通知の動きを変えずに、T3 の OTel の合図を受け取り、今の定期取得が見つけた変化と突き合わせてログに出す。

**Architecture:** 合図の取り出し（`signal.rs`）と突き合わせ（`compare.rs`）を、時刻を引数で受け取る純粋な処理として lib に置く。受信口（`otlp.rs`）は専用スレッドの axum で動き、`Mutex` で守った `Comparator` に合図を渡す。`main.rs` は今の周回のまま、`step` が返した変化を `Comparator` に知らせる。

**Tech Stack:** Rust（edition 2024）、serde / serde_json、axum 0.8.9、tokio 1

**Spec:** `docs/superpowers/specs/agent-watch-otel-signal.md`。この計画は「進め方」の 1 番目の PR だけを扱う。`on` の処理は、並行測定の結果が出てから別の計画にする。

## Global Constraints

- 切り替えの値は `off`・`shadow`・`on`。既定は `off`。設定ファイルは `~/.config/pelway-agent-notify/agent-watch-signal`、環境変数 `PELWAY_AGENT_WATCH_SIGNAL` を優先する
- この PR では `on` は未対応。ログに 1 行出して `off` として動かす
- 待ち受けは `127.0.0.1` だけ。ポートは既定 43180、`PELWAY_AGENT_WATCH_OTLP_PORT` で変えられる。パスは `POST /v1/traces` だけ
- 応答: 正しい要求 200、JSON 以外の形式 415、16 MiB 超 413、読めない JSON 400
- 合図の名前は `orchestrationV2.EventSink.write` と `orchestrationV2.EventSink.writeIfRunCurrent` の完全一致。スレッド ID は属性 `orchestration_v2.thread_id`
- 本文と、スレッド ID 以外の属性は、ログにも状態ファイルにも書かない
- `off` と `shadow` で、通知・受信箱・起こし・状態ファイルの形を変えない。`State` に項目を足さない
- 新しい依存は `axum = { version = "=0.8.9", default-features = false, features = ["http1", "tokio"] }` と `tokio = { version = "1", features = ["rt", "net"] }` だけ
- PR の大きさは `mise run pr-size` の目標（追加 800 行）に収める
- 文書とコメントは事実だけを書く（AGENTS.md「Facts over history」）

## Review Focus

- 完了の合図が欠け、実行中の合図だけがあるスレッド → 「合図あり」と数えない（Task 2 `mid_run_signal_does_not_match`）
- 定期取得が、合図の届く前に変化を見つける → 30 秒待って「合図あり」と数える（Task 2 `late_signal_matches_with_negative_lead`）
- 1 つの要求に、形の崩れた記録と正しい合図が混ざる → 正しい合図は取り出す（Task 1 `malformed_span_does_not_hide_others`）
- ポートが使用中 → 通知は今までどおり続く（Task 3 `shadow_port_in_use_keeps_notifying`）
- 読めない要求だけが届き続ける → 受信できているとは見なさない（Task 3 `rejected_requests_do_not_count_as_received`）

## File Structure

| ファイル | 役割 |
|---|---|
| Create `crates/pelway-agent-watch/src/signal.rs` | 切り替えの値の解釈、OTLP の JSON から合図を取り出す |
| Create `crates/pelway-agent-watch/src/compare.rs` | 合図の記録、変化との突き合わせ、除外の判定、ログの行の組み立て |
| Create `crates/pelway-agent-watch/src/otlp.rs` | HTTP の受信口（`main.rs` 側のモジュール） |
| Modify `crates/pelway-agent-watch/src/{lib,main,io}.rs`、`Cargo.toml`、`Cargo.lock` | 組み込み |
| Modify `crates/pelway-agent-watch/tests/once.rs` | 結合テスト |
| Modify `docs/agents/agent-watch.md`、`docs/dev-environment.md` | 挙動と測定の手順 |

---

### Task 1: 切り替えの値と合図の取り出し

**Files:**
- Create: `crates/pelway-agent-watch/src/signal.rs`（テストは同じファイルの `mod tests`）
- Modify: `crates/pelway-agent-watch/src/lib.rs`（`pub mod signal;`）

**Interfaces:**
- Produces:
  - `#[derive(Debug, Clone, Copy, PartialEq, Eq)] pub enum Mode { Off, Shadow }`
  - `pub fn parse_mode(text: Option<&str>) -> (Mode, Option<&'static str>)`。2 つ目は警告の理由（`"unknown-mode"` か `"on-not-supported"`）
  - `#[derive(Debug, Clone, PartialEq, Eq)] pub struct Signal { pub thread_id: String, pub ended_ms: i64 }`
  - `pub fn extract_signals(body: &[u8]) -> Result<Vec<Signal>, serde_json::Error>`

- [ ] **Step 1: 失敗するテストを書く**

```rust
fn span(name: &str, end: &str, thread: Option<&str>) -> serde_json::Value {
    let attrs = match thread {
        Some(id) => json!([{"key": "orchestration_v2.event_count", "value": {"intValue": "1"}},
                           {"key": "orchestration_v2.thread_id", "value": {"stringValue": id}}]),
        None => json!([]),
    };
    json!({"name": name, "endTimeUnixNano": end, "attributes": attrs})
}
fn body(spans: Vec<serde_json::Value>) -> Vec<u8> {
    json!({"resourceSpans": [{"scopeSpans": [{"spans": spans}]}]}).to_string().into_bytes()
}
const WRITE: &str = "orchestrationV2.EventSink.write";
const WRITE_RUN: &str = "orchestrationV2.EventSink.writeIfRunCurrent";
const END: &str = "1798266895756876218";

#[test]
fn extracts_both_signal_names() {
    let got = extract_signals(&body(vec![span(WRITE, END, Some("a")), span(WRITE_RUN, END, Some("mcp:b"))])).unwrap();
    assert_eq!(got, vec![
        Signal { thread_id: "a".into(), ended_ms: 1_798_266_895_756 },
        Signal { thread_id: "mcp:b".into(), ended_ms: 1_798_266_895_756 },
    ]);
}
#[test]
fn ignores_other_spans_and_missing_ids() {
    let got = extract_signals(&body(vec![
        span("orchestrationV2.EventSink.providerBatch", END, Some("a")),
        span("orchestrationV2.EventSink.writeOther", END, Some("a")),
        span(WRITE, END, None),
        span(WRITE, END, Some("")),
    ])).unwrap();
    assert!(got.is_empty());
}
#[test]
fn malformed_span_does_not_hide_others() {
    let got = extract_signals(&body(vec![
        json!({"name": 42}),
        span(WRITE, "not-a-number", Some("a")),
        json!({"name": WRITE, "endTimeUnixNano": END, "attributes": "x"}),
        span(WRITE, END, Some("ok")),
    ])).unwrap();
    assert_eq!(got.iter().map(|s| s.thread_id.as_str()).collect::<Vec<_>>(), ["ok"]);
}
#[test]
fn end_time_may_be_a_json_number() {
    let mut s = span(WRITE, END, Some("a"));
    s["endTimeUnixNano"] = json!(1_798_266_895_756_876_218_u64);
    assert_eq!(extract_signals(&body(vec![s])).unwrap()[0].ended_ms, 1_798_266_895_756);
}
#[test]
fn empty_is_ok_and_garbage_is_err() {
    assert!(extract_signals(b"{}").unwrap().is_empty());
    assert!(extract_signals(br#"{"resourceSpans":[]}"#).unwrap().is_empty());
    assert!(extract_signals(b"not json").is_err());
    assert!(extract_signals(b"").is_err());
    assert!(extract_signals(b"[]").is_err());
}
#[test]
fn mode_values() {
    assert_eq!(parse_mode(None), (Mode::Off, None));
    assert_eq!(parse_mode(Some("off\n")), (Mode::Off, None));
    assert_eq!(parse_mode(Some(" shadow\n")), (Mode::Shadow, None));
    assert_eq!(parse_mode(Some("on")), (Mode::Off, Some("on-not-supported")));
    assert_eq!(parse_mode(Some("")), (Mode::Off, Some("unknown-mode")));
    assert_eq!(parse_mode(Some("Shadow")), (Mode::Off, Some("unknown-mode")));
}
```

- [ ] **Step 2: 失敗を確かめる**

Run: `cargo nextest run -p pelway-agent-watch --locked --lib signal`
Expected: コンパイルエラー（`extract_signals` が無い）

- [ ] **Step 3: `signal.rs` を実装する**

最上位が object でなければ `Err`。それより内側の形の崩れは、その記録だけを飛ばす。大半の記録は合図ではないので、名前が一致した記録だけ属性を調べる。

- [ ] **Step 4: テストが通ることを確かめる**

Run: `cargo nextest run -p pelway-agent-watch --locked --lib signal`
Expected: 6 passed

- [ ] **Step 5: コミット**

```bash
git add crates/pelway-agent-watch/src/signal.rs crates/pelway-agent-watch/src/lib.rs
git commit -m "feat(agent-watch): extract thread signals from OTLP traces"
```

---

### Task 2: 変化と合図の突き合わせ

**Files:**
- Create: `crates/pelway-agent-watch/src/compare.rs`（テストは同じファイル）
- Modify: `crates/pelway-agent-watch/src/lib.rs`（`pub mod compare;`）

**Interfaces:**
- Consumes: `signal::Signal`、`parse_utc_epoch(&str) -> Option<i64>`（秒。小数は切り捨て）
- Produces（時刻はすべて UNIX ミリ秒の `i64`）:
  - `pub struct Comparator`、`Comparator::new(started_ms: i64) -> Self`
  - `pub fn on_request(&mut self, signals: Vec<Signal>, now_ms: i64)`。正しい要求ごとに、合図が空でも呼ぶ
  - `pub fn on_change(&mut self, thread_id: &str, event: &str, updated_at: &str, now_ms: i64)`
  - `pub fn tick(&mut self, now_ms: i64) -> Vec<String>`。出すべきログの行（先頭の `agent-watch: ` は付けない）を、起きた順に返す

決まり:

- 対応する合図は、同じスレッド ID で `ended_ms >= (parse_utc_epoch(updated_at) - 2) * 1000` のもののうち、受信が最も早いもの
- 変化から 30,000 ミリ秒以内に受信した合図までを対象にする。合図があれば次の `tick` で、無ければ 30 秒を過ぎた最初の `tick` で行を出す
- 行の形は `SIGNAL compare thread=<ID> event=<種類> matched=true lead_secs=<小数 1 桁>`、`SIGNAL compare thread=<ID> event=<種類> matched=false`、`SIGNAL compare thread=<ID> event=<種類> excluded=<理由>`。`lead_secs` は（変化を見つけた時刻 − 受信時刻）
- `on_change` は `finished`・`failed`・`cancelled`・`waiting` 以外を無視する
- 除外は変化を見つけた時点で、次の順に決める。`silent`: 最後の正しい要求（まだ無ければ起動）から 90 秒以上たった。`startup`: 起動から 5 分以内。`resumed`: 90 秒以上の途切れの後の、最初の要求から 5 分以内。`updated-at`: `updated_at` を読めない。`window`: 捨てた合図の `ended_ms` の最大値が、上の基準の時刻以降
- 合図は受信順に最大 20,000 件、受信から 15 分まで持つ
- 途切れが 90 秒に達したら `SIGNAL silent` を 1 回、次の正しい要求の後に `SIGNAL active silent_secs=<途切れの全体の秒数>` を 1 回出す。`tick` の間に途切れて戻った場合も、両方をこの順で出す

`silent` の判定で、設計書にある確かめの `t3 thread show` は `on` だけの処理とする。`shadow` では今の一覧の取得が 30 秒ごとに T3 を呼ぶためである。

- [ ] **Step 1: 失敗するテストを書く**

```rust
const T: i64 = 1_798_266_600_000; // = 2026-12-26T06:30:00Z
const UPDATED: &str = "2026-12-26T06:30:00.900Z";
fn sig(id: &str, ended_ms: i64) -> Signal { Signal { thread_id: id.into(), ended_ms } }
/// 起動から 10 分たち、直前まで要求が届いている状態
fn warm() -> Comparator {
    let mut c = Comparator::new(T - 600_000);
    for s in (0..=600).step_by(60) { c.on_request(vec![], T - 600_000 + s * 1000); }
    assert!(c.tick(T).is_empty());
    c
}

#[test]
fn completion_signal_matches() {
    let mut c = warm();
    c.on_request(vec![sig("a", T + 900)], T + 5_000);
    c.on_change("a", "finished", UPDATED, T + 17_500);
    assert_eq!(c.tick(T + 17_500), ["SIGNAL compare thread=a event=finished matched=true lead_secs=12.5"]);
    assert!(c.tick(T + 60_000).is_empty());
}
#[test]
fn mid_run_signal_does_not_match() {
    let mut c = warm();
    c.on_request(vec![sig("a", T - 2_001), sig("b", T + 900)], T + 1_000);
    c.on_change("a", "finished", UPDATED, T + 10_000);
    assert!(c.tick(T + 39_999).is_empty());
    assert_eq!(c.tick(T + 40_001), ["SIGNAL compare thread=a event=finished matched=false"]);
}
#[test]
fn late_signal_matches_with_negative_lead() {
    let mut c = warm();
    c.on_change("a", "waiting", UPDATED, T + 2_000);
    c.on_request(vec![sig("a", T + 900)], T + 9_000);
    assert_eq!(c.tick(T + 50_000), ["SIGNAL compare thread=a event=waiting matched=true lead_secs=-7.0"]);
}
#[test]
fn signal_after_grace_does_not_match() {
    let mut c = warm();
    c.on_change("a", "failed", UPDATED, T + 2_000);
    c.on_request(vec![sig("a", T + 900)], T + 32_001);
    assert_eq!(c.tick(T + 33_000), ["SIGNAL compare thread=a event=failed matched=false"]);
}
#[test]
fn stalled_is_not_compared() {
    let mut c = warm();
    c.on_change("a", "stalled", UPDATED, T);
    assert!(c.tick(T + 40_000).is_empty());
}
#[test]
fn startup_silent_and_resumed_are_excluded() {
    let mut c = Comparator::new(T);
    c.on_request(vec![], T + 1_000);
    c.on_change("a", "finished", UPDATED, T + 2_000);
    assert_eq!(c.tick(T + 2_000), ["SIGNAL compare thread=a event=finished excluded=startup"]);

    let mut c = warm();
    c.on_change("a", "finished", UPDATED, T + 90_000);
    assert_eq!(c.tick(T + 90_000), ["SIGNAL silent", "SIGNAL compare thread=a event=finished excluded=silent"]);
    c.on_request(vec![], T + 120_000);
    c.on_change("b", "finished", UPDATED, T + 121_000);
    assert_eq!(c.tick(T + 121_000), ["SIGNAL active silent_secs=120", "SIGNAL compare thread=b event=finished excluded=resumed"]);
}
#[test]
fn gap_between_ticks_is_still_reported() {
    let mut c = warm();
    c.on_request(vec![], T + 95_000);
    assert_eq!(c.tick(T + 96_000), ["SIGNAL silent", "SIGNAL active silent_secs=95"]);
}
#[test]
fn unreadable_updated_at_and_dropped_window_are_excluded() {
    let mut c = warm();
    c.on_change("a", "finished", "", T);
    assert_eq!(c.tick(T), ["SIGNAL compare thread=a event=finished excluded=updated-at"]);
    let mut c = warm();
    c.on_request((0..20_001).map(|_| sig("x", T + 900)).collect(), T + 1_000);
    c.on_change("a", "finished", UPDATED, T + 2_000);
    assert_eq!(c.tick(T + 2_000), ["SIGNAL compare thread=a event=finished excluded=window"]);
}
```

- [ ] **Step 2: 失敗を確かめる**

Run: `cargo nextest run -p pelway-agent-watch --locked --lib compare`
Expected: コンパイルエラー（`Comparator` が無い）

- [ ] **Step 3: `compare.rs` を上の決まりどおりに実装する**

合図は受信順の `VecDeque` 1 本で持つ。

- [ ] **Step 4: テストが通ることを確かめる**

Run: `cargo nextest run -p pelway-agent-watch --locked --lib compare`
Expected: 8 passed

- [ ] **Step 5: コミット**

```bash
git add crates/pelway-agent-watch/src/compare.rs crates/pelway-agent-watch/src/lib.rs
git commit -m "feat(agent-watch): compare polled changes with OTel signals"
```

---

### Task 3: 受信口と見張りへの組み込み

**Files:**
- Create: `crates/pelway-agent-watch/src/otlp.rs`
- Modify: `crates/pelway-agent-watch/Cargo.toml`、`Cargo.lock`、`src/main.rs`、`src/io.rs`
- Test: `crates/pelway-agent-watch/tests/once.rs`

**Interfaces:**
- Consumes: Task 1 の `parse_mode`・`extract_signals`、Task 2 の `Comparator`
- Produces:
  - `otlp.rs`: `pub fn start(port: u16, comparator: Arc<Mutex<Comparator>>) -> Result<SocketAddr, String>`。結び付けまでを呼び出し元で済ませ、受信は専用スレッドで続ける
  - `io.rs`: `pub fn signal_mode_text() -> Result<Option<String>, String>`。環境変数があればその値、無ければ設定ファイルを `read_conductor_file` と同じ検査で読む
  - `io.rs`: `pub fn otlp_port() -> u16`。0〜65535 の数でなければ、ログを出して 43180
  - `Watcher` に `comparator: Option<Arc<Mutex<Comparator>>>`（`off` は `None`）

動き:

- `main` は lock を取った後に受信口を始める。`--dry-run` では始めない
- 起動のログ: 成功 `agent-watch: SIGNAL shadow listening=127.0.0.1:<port>`、失敗 `agent-watch: SIGNAL disabled reason=bind-failed`、設定の警告 `agent-watch: SIGNAL disabled reason=<警告の理由>`、設定ファイルを読めない `agent-watch: SIGNAL disabled reason=mode-file-unreadable`。`off` では何も出さない
- `cycle` は `step` の直後に、`step` が返した変化だけを `on_change` に渡す（CI と補助記録の `stalled` は渡さない）。時刻はその時点で取り直す
- `main` のループは `cycle` の後に毎回 `tick` を呼び、行を標準エラーに出す。一覧に失敗した周回でも呼ぶ
- `Mutex` は合図の追加、`on_change`、`tick` の間だけ持つ。JSON の解析、`t3` の呼び出し、ログの出力の間は持たない

- [ ] **Step 1: 失敗する結合テストを書く**

`tests/once.rs` に足す。環境変数は、`Sandbox` が子プロセスに渡しているものに加えて `PELWAY_AGENT_WATCH_SIGNAL=shadow`、`PELWAY_AGENT_WATCH_OTLP_PORT=0`（空いているポートを OS が選ぶ）を渡す。補助として次を足す。

- `fn shadow_child(sb: &Sandbox) -> (std::process::Child, u16)`: 引数なし・`PELWAY_AGENT_WATCH_POLL_SECS=1` で起動し、標準エラーの `listening=` の行からポートを読む。10 秒で現れなければ失敗。標準エラーの残りは別スレッドで `fake/stderr` に書き続ける
- `fn post(port: u16, content_type: &str, body: &[u8]) -> u16`: `TcpStream` で HTTP/1.1 の要求を送り、ステータスを返す（`Connection: close`）。偽の `curl` が PATH にあるため、外部の `curl` は使わない

| テスト | 確かめること |
|---|---|
| `shadow_receiver_status_codes` | `application/json` の `{}` が 200。`application/json; charset=utf-8` の `{}` も 200。`application/x-protobuf` が 415。`not json` が 400。16 MiB + 1 バイトの `Content-Length` が 413。`GET /v1/traces` が 405。`/other` が 404 |
| `shadow_keeps_inbox_and_state_shape` | `five_events` と同じ入力を `off` と `shadow` で動かす。受信箱の各行は `occurred_at` を除いて一致し、状態ファイルの最上位のキーの集合も一致する。`shadow` の標準エラーに `SIGNAL compare` と `excluded=startup` がある |
| `shadow_port_in_use_keeps_notifying` | テスト側で `127.0.0.1:0` を取り、その番号を渡して動かす。`reason=bind-failed` が出て、受信箱に `five_events` の知らせがすべて書かれ、終了コードは 0 |
| `rejected_requests_do_not_count_as_received` | `otlp.rs` の単体テスト。`not json` の要求の後、`Comparator` の `tick(起動 + 90_000)` が `["SIGNAL silent"]` を返す。`{}` の要求の後は、その受信から 90 秒未満の `tick` が空 |
| `signal_mode_from_file_and_env` | 設定ファイルに `shadow` と書くと `listening=` が出る。環境変数 `off` を足すと出ない。`on` は `reason=on-not-supported`。設定ファイルが symlink なら `reason=mode-file-unreadable` |
| `shadow_logs_no_payload` | 属性に `secret-marker` を含む合図と、`secret-marker` を含む壊れた本文を送る。標準エラーと状態ファイルのどちらにも `secret-marker` が無い |

- [ ] **Step 2: 失敗を確かめる**

Run: `cargo nextest run -p pelway-agent-watch --locked -E 'test(shadow) + test(signal_mode) + test(rejected_requests)'`
Expected: FAIL（`listening=` の行が出ない）

- [ ] **Step 3: 依存を足し、`otlp.rs`、`io.rs`、`main.rs` を実装する**

`Cargo.toml` に Global Constraints の 2 行を足し、`cargo check -p pelway-agent-watch` で `Cargo.lock` を更新する。受信口は `std::net::TcpListener` を `127.0.0.1` に結び付けて `set_nonblocking(true)` にし、専用スレッドの current-thread runtime で `axum::serve` に渡す。本文の上限は `DefaultBodyLimit::max(16 * 1024 * 1024)`、本文は `Bytes` で受ける。

`main.rs` 冒頭の説明に、設定ファイル、環境変数、`shadow` が通知を変えないことを足す。

- [ ] **Step 4: 対象のテスト、全テスト、clippy を通す**

Run（互いに独立なので並行してよい。cargo の lock で待つ分は順に進む）:
- `cargo nextest run -p pelway-agent-watch --locked`
- `cargo clippy -p pelway-agent-watch --all-targets --locked -- -D warnings`
- `mise run fmt-check`
- `mise run deny-check`

Expected: すべて終了コード 0。既存の 194 件と、足したテストがすべて PASS

- [ ] **Step 5: コミット**

```bash
git add crates/pelway-agent-watch Cargo.lock
git commit -m "feat(agent-watch): receive OTLP traces in shadow mode"
```

---

### Task 4: 文書と全体の確認

**Files:**
- Modify: `docs/agents/agent-watch.md`（「状態ファイルと送信リトライ」の前に「OTel の合図の並行測定」の節）
- Modify: `docs/dev-environment.md`（「pitchfork について」に手順）

- [ ] **Step 1: `agent-watch.md` に節を足す**

書くこと: `shadow` は通知を変えないこと、設定ファイルの場所と値、受信口が本文を保存しない理由、認証を付けない理由、ログの行の読み方。秒数や上限は書き写さず、`src/compare.rs` と `src/otlp.rs` を指す。詳しい設計は設計書へのリンクにする。

- [ ] **Step 2: `dev-environment.md` に、始め方・集計・戻し方を足す**

始め方:

```bash
mise run agent-watch-install
printf 'shadow\n' > ~/.config/pelway-agent-notify/agent-watch-signal
pitchfork restart agent-watch
```

続けて、実行中のスレッドが無いときに T3 の「Settings → Maintenance → Diagnostics」で traces の送り先を `http://127.0.0.1:43180/v1/traces` にし、T3 サーバーを再起動する。

集計:

```bash
pitchfork logs agent-watch --raw --no-pager --since "$(date -d '3 days ago' '+%Y-%m-%d %H:%M:%S')" | grep -o 'SIGNAL compare .*' |
  sed -E 's/thread=[^ ]+ //; s/ lead_secs=.*//' | sort | uniq -c
```

CPU は `ps -o cputimes=,etimes= -p "$(pgrep -x pelway-agent-wa)"` の 1 つ目を 2 つ目で割る（プロセス名は 15 文字で切れる）。agent-watch が動かす `t3` は含まない。

戻し方: 設定ファイルに `off` と書いて `pitchfork restart agent-watch`。T3 の送り先は残してもよく、T3 の再起動は要らない。

- [ ] **Step 3: 文書とコードを照合する**

Run: `mise run doc-claims`
Expected: 終了コード 0。出た行を 1 件ずつコードと照合し、合わないものを直すか消す

- [ ] **Step 4: 全体を確かめる**

Run: `mise run verify` と `mise run pr-size`
Expected: どちらも終了コード 0

- [ ] **Step 5: コミット**

```bash
git add docs/agents/agent-watch.md docs/dev-environment.md
git commit -m "docs: describe agent-watch OTel shadow measurement"
```

## この計画の外

- 常駐している agent-watch の入れ替え、設定の `shadow` への変更、T3 の設定と再起動は、マージ後に hatai の了承を得て行う
- `on` の処理、切り替えの自動化、既定の変更
