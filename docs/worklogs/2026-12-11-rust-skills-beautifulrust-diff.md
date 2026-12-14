# Rust Skills・BeautifulRust と Pelway の差分棚卸し（Issue #1123）

- 調査日: 2026-12-11（JST）
- 調査者: 調査スレッド（T3 の worktree スレッド。opencode、`zai-coding-plan/glm-5.4`）
- 依頼: Issue #1123 の本文と、hatai のコメント（2026-12-10）「実施方法」
- 正本の版: `origin/main` の `ccb7a2cbc10d4537a36022218c86245ba4412e51`
- 進め方: skill `investigate-bug` の手順 1〜5 に沿いました。導入・取り込みはしていません。採用の判断は hatai が行います。

使う言葉です。「Rust Skills」は actionbook/rust-skills（Rust の質問を階層別のスキルへ振り分ける支援集）、「BeautifulRust」は morganlinton/BeautifulRust（Rust の執筆・レビュー・移植のスキル 3 つと clippy 設定）を指します。「正本」は AGENTS.md、`docs/agents/`、ローカル管理の役割スキル（review-pr、security-review、investigate-bug、implement-issue、pr-watch）を指し、「輸入スキル」は `skills-lock.json` が管理する 96 件を指します。

## 0. 結論

1. Rust Skills は新規に導入する素材ではありません。38 スキルが既に輸入されており、その版は上流 main の先頭と同じです。したがって Rust Skills の差分は「輸入済みスキルの中身」と「Pelway の正本や役割スキルが実際に参照する範囲」の差になります。38 件のうち使うように参照されているのは 5 件で、31 件はどこからも参照されていません。
2. BeautifulRust v1.6.0 は未輸入です。その判断規則の大半は、Rust Skills の輸入済みスキルか Pelway の security-review と重なります。Pelway の正本に無い判断規則のうち、レビュー指摘が繰り返し（2 回以上）確認できたのは 1 つ（早期リターンで後始末を飛ばさないよう、後始末を drop guard にする）です。1 件だけの指摘は A5（近いもの）・A7 と `as_conversions` 系にありますが、繰り返しには数えません。
3. 両素材が今の Pelway より厳しくする clippy 項目（BeautifulRust の `lints.toml` と Rust Skills の `pedantic = "warn"`）は、clippy 0.1.99 ではすべて既定が allow の項目です。BeautifulRust の表では `module_inception` だけが既定（warn）より緩くなる項目です（7 節の 4）。Issue #1090 の閾値（直近 4 週で同種 3 件以上、かつ機械的に検査できる）について、読めた 3 週間（2026-11-13〜12-03）にレビュー指摘 3 件が確認できたのは `clippy::undocumented_unsafe_blocks` の 1 件だけです（main に未修正の箇所が 2 箇所）。ただし 3 件はすべて nit で、うち 2 件は同じ箇所の再掲で、4 週間のうち 1 週間分（2026-12-04〜12-10）は確認できていません。hatai の決定（ https://github.com/hatai/Pelway/issues/1123#issuecomment-7605539952 ）で #1090 の lint 昇格の候補として引き継ぎました。昇格条件を満たすかは、#1090 の手順で判定されるまで未確認です。
4. 取り込みを推奨しないものは、rust-router を最初に読むルーティング、新規プロジェクトの既定設定（`unsafe_code = "warn"` は、`forbid` や `deny` の属性がある 9 クレートのライブラリよりは緩く、バイナリ・結合テスト・例と、属性が無い 8 クレートのライブラリでは今より厳しい。4.2 に説明と 16 件の計測を記載）、ソース内の lint 属性、ロック毒化の規則（Pelway の正本と既存コードと逆）、rust-review の 3 段分類、rust-port、参照されていない 31 スキルです。
5. 参考として、読めた 3 週間（2026-11-13〜12-03）のレビュー指摘 3,808 件のうち `.rs` ファイルを指すものは 412 件（10.8%）でした。件数の多い根本原因パターンは文書とコードの不一致と保護検査の不備で、両素材はこの 2 つを減らす規則を持っていません（この読み取りは調査者によるものです）。

## 1. 報告の読み取り

Issue #1123 は不具合の報告ではなく差分の棚卸しの依頼なので、skill `investigate-bug` の 10 項目は次の内容で読みました。

- 期待: 2 つの素材を Pelway の正本・輸入スキル 96 件・clippy 設定と突き合わせ、3 分類の差分表と差分ごとの取り込み経路の推奨が得られる。
- 実際: 差分表と推奨は 4・5 節のとおりです。取り込みはしていません。
- 対象: Rust Skills v2.0.9（38 スキル）、BeautifulRust v1.6.0（スキル 3 つと `lints/`）、Pelway の正本・輸入スキル・clippy 設定。
- 場所: 上流の 2 リポジトリ（GitHub API で読み取り）と、作業 worktree の `.agents/skills/`、`docs/agents/`、`mise.toml`、`crates/`。
- 版: 正本は `origin/main` の `ccb7a2c`。素材は上流 main の先頭 `5c40d3ad785193231b7d0dbfb8e1eb447e5edd94`（Rust Skills、2026-08-23）と `b9718436d77ee7bcf17cdcb6aa27628feb95d97a`（BeautifulRust、2026-11-08）。
- 時刻: 調査は 2026-12-11 04:55〜05:50 JST。clippy の計測は 05:04〜05:09 JST。
- 頻度・回帰か・最後に動いた版・重さ: 該当なし（不具合ではない）。

## 2. 素材と Pelway 側の前提

### 2.1 Rust Skills は輸入済みで、上流の最新と同一

- `skills-lock.json` に `actionbook/rust-skills` 由来の 38 スキル（コミット `5c40d3ad…`）があり、実体は `.agents/skills/` に 115 ファイルあります。
- 上流 main の先頭は同じコミットです。GitHub の `compare/5c40d3ad…...main` は `identical`（ahead 0、behind 0、差分ファイル 0）を返しました。
- 上流のルートにある AGENTS.md、CLAUDE.md、README.md、`hooks/`、`commands/`、`agents/` は取り込まれていません。
- ライセンスは、上流に LICENSE ファイルがなく、`metadata.json` と README のバッジが MIT を表示し、GitHub API の `licenseInfo` は null でした。この扱いは判断していません。
- 正本や役割スキルから使うように参照されているのは 5 件です: coding-guidelines と m06-error-handling（`.agents/skills/review-pr/SKILL.md:140`）、m07-concurrency（review-pr の 141 行、`docs/agents/investigate-bug-details.md:106`）、rust-router（`.agents/skills/pr-watch/SKILL.md:71`、rustc・clippy のエラー番号からの振り分け）、unsafe-checker（review-pr の 143 行、`.agents/skills/security-review/references/rust.md:79`）。
- 「従わない」と言及されるのが 2 件です: m09-domain と m10-performance（`docs/agents/investigate-bug-details.md:218`）。
- どこからも参照されないのが 31 件です: m01〜m05、m11〜m15 の 10 件、domain-* の 7 件、core-* の 4 件、LSP 系（rust-call-graph など）の 6 件、rust-daily、rust-learner、rust-skill-creator、meta-cognition-parallel。
- `docs/agents/external-skills.md:12` はこの状態を「適用ルールは…定めていない」と書いており、文書と実態は一致しています。

### 2.2 BeautifulRust は未輸入

- v1.6.0（2026-11-08）、MIT（LICENSE ファイルあり）。
- スキルは 3 つです: rust-best-practices（執筆用。SKILL.md 511 行と、出典 5 種の要約を置く `references/`）、rust-review（レビュー用、181 行）、rust-port（他言語からの移植用、144 行）。
- `lints/` に、`[lints]` として貼る表 `lints.toml`、閾値を置く `clippy.toml`、各 lint が発火することを確かめるクレート `check/` があります。
- 規則の出典は Google Rust Style Guide、Rust API Guidelines、Effective Rust、Rust Design Patterns、Microsoft Pragmatic Rust Guidelines です（README の 431〜447 行）。

### 2.3 Pelway の正本にある Rust の判断規則

- `.agents/skills/security-review/references/rust.md` の 9 節（外部入力と panic、秘密を持つ型、数値の変換、ファイルとパス、HTTP の経路とハンドラ、SQL とテナント分離、非同期と並行、unsafe と FFI、暗号）。
- review-pr の must-fix と nit の 2 分類（185〜190 行）と、観点として読むスキルの表（134〜156 行）。レビュー担当は観点を借りるだけで手順には従わず、スキルの推奨に合わないことだけを理由に must-fix にしません（153〜155 行）。
- `docs/agents/review/tests.md`（試験の観点）と review-pr の「確かめ方を弱める変更」の検査（105〜111 行）。
- `.clone()`、thiserror、anyhow、`# Errors`、`non_exhaustive`、bool 引数、`mem::take`、`deny(warnings)` の語は、AGENTS.md、`docs/agents/`、`docs/adr/`、主要な役割スキルのどこにもありませんでした（語による検索で確認）。

### 2.4 clippy 設定の現状

- ルートの `Cargo.toml`（13 行）にも各クレートの `Cargo.toml` にも `[lints]` がなく、`clippy.toml` もありません。
- `mise run clippy` は 3 本です: `cargo clippy --workspace --all-targets --locked -- -D warnings`、pelway-gateway の `--all-features`、pelway-contract の `--features ts-rs`（`mise.toml:124`〜126）。
- ソース内の属性は、ライブラリ全体にかかるものが 9 件（8 クレートの `lib.rs` の `#![forbid(unsafe_code)]` と、pelway-client-ui の `lib.rs` の `#![deny(unsafe_code)]`）、ライブラリの入口以外にあるモジュール単位の `#![forbid(unsafe_code)]` が 3 箇所（`crates/pelway-http/src/trace.rs:13`、`crates/pelway-contract/src/trace.rs:16`、`crates/pelway-at-rest/src/attachments.rs:16`。`pelway-http` はライブラリ全体には禁止の属性がなく、`trace` モジュールにだけあります）です。`allow` を指定する属性は 8 箇所です。うち 7 箇所は `#[allow(...)]` で、`crates/pelway-gateway/src/acp.rs` に 4、`crates/dev-llm-eval/src/lib.rs` に 2、`crates/pelway-llm/tests/gateway.rs:695` に 1 あります。残る 1 箇所は `crates/pelway-contract/src/ledger.rs:431` の `#[cfg_attr(not(test), allow(dead_code))]` で、テストのビルドのとき以外だけ `allow(dead_code)` が付く条件付きの指定です。`#[expect(...)]` は 0 箇所です。
- クレートの入口（`lib.rs` か `main.rs`）に forbid も deny も無いものが 8 クレート 10 ファイルあります（dev-client-probe、dev-llm-eval、dev-queue-compare、dev-smoke、pelway-agent-watch、pelway-http、pelway-llm、pelway-runner）。unsafe を使うファイルは 4 つです（`crates/dev-client-probe/src/bin/perf.rs`、`crates/pelway-agent-watch/src/io.rs`、`crates/pelway-llm/tests/gateway.rs`、`crates/pelway-llm/tests/pure.rs`）。

## 3. 計測（clippy）

### 3.1 方法

コードは変更せずに、BeautifulRust の `lints/clippy.toml` の写しを `CLIPPY_CONF_DIR` に置き、`mise run clippy` と同じ 3 本の対象に、pedantic と restriction のグループ、`clippy::redundant_clone`、rustc の `unsafe_op_in_unsafe_fn`、`missing_debug_implementations`、`missing_docs`、`unreachable_pub`、`rust_2018_idioms` を `-W` で渡しました。環境は Rust 1.99.1、clippy 0.1.99 です。

`CLIPPY_CONF_DIR` の設定が効いていることは、`clippy::unwrap_used` だけを有効にした 2 回の実行で確かめました（2026-12-11 16:21 JST、`--workspace --all-targets --locked`）。設定ありでは 90 件、設定なしでは 794 件（`tests/` の下 660、本体 134）でした。設定ありの 90 件はすべて `tests/` の下にあり、90 件すべてで、遡った関数定義に `#[test]` 系の属性がありませんでした（ヘルパー関数など）。`allow-unwrap-in-tests = true` は、`#[test]` を付けた関数と、親に `#[cfg(test)]` の付いた要素の中を許します（clippy の `unwrap_used` は `is_in_test` を呼び、rust-1.99.0 の `clippy_utils/src/lib.rs` の `is_in_test` はこの 2 つを調べます）。そのため `src/` の下の `#[cfg(test)]` のコードの 134 件は消えます。ファイルのパスで分けた「本体」と「テスト・例」と、この設定で clippy が例外とする範囲は別です（`src/` の下にも `#[cfg(test)]` のコードがあります）。

件数は lint×ファイル×行の組で重複を除いた数です（bin が lib のソースを再検査するため、検査対象ごとの生の件数は約 1.6 倍になります）。「本体」は `crates/*/src/` の下、「テスト・例」は `crates/*/tests/` と `crates/*/examples/` の下です。「うち直近 4 週」は、`git blame` の author-time が 2026-11-13T00:00:00Z 以降の行での件数です。

### 3.2 全体

147 ファイルに 14,573 件のヒットがありました。既定が warn や deny の lint のヒットは 0 件で、現在の CI が通っていることと整合します。

| グループ | 本体 | テスト・例 |
|---|---:|---:|
| restriction（BeautifulRust が指定したものを含む全体） | 8,448 | 4,961 |
| pedantic（全体） | 303 | 158 |
| nursery（`redundant_clone` だけを有効化） | 6 | 19 |
| rustc の `missing_docs` | 445 | 2 |
| rustc の `missing_debug_implementations` | 30 | 0 |
| rustc の `unreachable_pub` | 26 | 8 |
| rustc の `unsafe_op_in_unsafe_fn`、`rust_2018_idioms` | 0 | 0 |
| グループに属さない clippy の lint（`assert_is_empty` など） | 120 | 47 |

基準として、147 ファイルの行のうち本体 29,095 行の 42%（12,175 行）、テスト・例 21,653 行の 46%（9,867 行）が直近 4 週に書かれた行でした。直近 4 週に追加された本体行でのヒット 3,787 件のうち、3,511 件は pelway-dev[bot]、276 件は hatai のコミットでした。

## 4. 差分表

### 4.1 分類 A: 今の正本に無い判断規則

「機械的検査」は clippy の lint で検出できるか、「再発の証拠」は 6 節のレビュー指摘の件数です。略号は BR 執筆が BeautifulRust の rust-best-practices、BR レビューが rust-review、RS が Rust Skills のスキルです。行番号は各 SKILL.md のものです。

| # | 規則 | 出典 | 正本にあるか | 機械的検査 | 再発の証拠 | 推奨 |
|---|---|---|---|---|---|---|
| A1 | 借用検査を黙らせるための `.clone()` を避け、誰が所有するかを問い直す | BR 執筆 §3（62〜84 行）・§13（489 行）、RS m01（120 行）・m10（134 行）・m15（26・106・142 行） | 無い。m01 と m15 は未参照、m10 は「従わない」 | `redundant_clone`（本体 6、うち 4 週 3）だけが近い | 0 件 | 不採用を既定とする。入れるなら review-pr の観点表に m15 を 1 行足す |
| A2 | 早期リターンや巻き戻しでも必ず実行する後始末は drop guard にする（`let _guard = ..`。`let _ = ..` は即座に drop する） | BR 執筆 §6（341〜342 行）、RS m12（163 行） | 無い | 不可。`zombie_processes` は既定で有効だが早期リターンは検出しない | 13 件（PR #561・#609、`crates/pelway-agent-watch/src/io.rs`、複数ラウンドで再掲）。`io.rs:402` に同じ形が残る | 正本改訂 |
| A3 | ライブラリのエラー型は `std::error::Error` を実装し、`()`・`String`・`Box<dyn Error>` を公開エラー型にしない。`anyhow::Error` を公開 API に出さない。失敗は `# Errors` に書く | BR 執筆 §5（299〜324 行）、RS m06（155 行）・m13（168 行） | 無い | `missing_errors_doc`（本体 32、うち 4 週 9） | 0 件 | 不採用（全 17 クレートが `publish = false`） |
| A4 | panic を入力不良の報告に使わない。意図的な panic には値を含む理由を書き、`expect("理由")` を `unwrap()` より優先する | BR 執筆 §5（282〜294 行）、RS m15（27・97・107 行） | 外部入力への `unwrap` と `expect` だけ（`security-review/references/rust.md:27`） | `unwrap_used`、`missing_assert_message`、`panic_in_result_fn`（4.2） | 0 件 | 不採用（本体は 0 件） |
| A5 | 公開シグネチャに `bool` 引数を置かない。状態は enum、意味のある値は newtype で表す | BR 執筆 §4（142〜161 行）、RS m05（161・162・164 行） | 無い | `fn_params_excessive_bools`、`struct_excessive_bools`（4.2） | 0 件（近いのは PR #841 の `overloaded-sentinel-value` 1 件） | 不採用 |
| A6 | API の形（`&str` や `&[T]` を受け取る、所有権が要るときは値で受け取る、`Rc`・`Arc`・`RefCell` を公開シグネチャに出さない、`get_` 接頭辞を付けない、`#[non_exhaustive]`、sealed trait、具象型からジェネリクスへ） | BR 執筆 §3（86〜109 行）・§4（113〜255 行）、RS coding-guidelines（12〜16 行）・m04（151 行） | 無い | 既定で有効な `ptr_arg`・`get_first`・`new_without_default` は 0 件。`needless_pass_by_value`（本体 15）、`exhaustive_enums`（本体 78、うち 4 週 16） | 0 件 | 不採用（公開する crate が無い。既定 clippy で検出できる部分は守られている） |
| A7 | 戻り値を捨てると誤りになる関数に `#[must_use]` を付ける | BR 執筆 §4（171〜172 行）、RS m15（33・147 行） | 無い | `must_use_candidate`（本体 27、うち 4 週 10） | 1 件（PR #441、nit） | 不採用 |
| A8 | ロックの毒化は致命的とし、`into_inner` で回復しない | BR 執筆 §5（296〜297 行） | 正本と既存コードが逆（`security-review/references/rust.md:75`、`crates/pelway-auth/src/lib.rs:93`） | 該当なし | 該当なし | 不採用 |
| A9 | ライブラリかアプリケーションかを先に決め、アプリケーションは具象型と anyhow 系で単純に書く | BR 執筆 §1（27〜30 行） | 無い | 不可 | 確認せず | 不採用 |
| A10 | rustdoc の規約（公開項目すべてに `///`、最初の文は 1 行、`# Examples`→`# Errors`→`# Panics`→`# Safety` の順、例は `?` を使う）と、確認への `cargo doc --no-deps` の追加 | BR 執筆 §2（42 行）・§10（434〜449 行） | 無い（`mise run verify` に `cargo doc` は無い） | `missing_docs`、`missing_panics_doc`、`doc_markdown`（4.2） | 0 件 | 不採用を既定とする（8 節の判断 2） |
| A11 | lint の運用（ソースに `#![deny(warnings)]` を置かない、`[lints]` は Cargo.toml に 1 箇所、`#[allow]` より `#[expect]`） | BR 執筆 §2（45〜54 行） | CI の `-D warnings` と一致。`#[expect]` の利用は 0 箇所 | `allow_attributes`（4.2） | 0 件 | 4.2 のとおり |
| A12 | 依存とクレートの運用（`[workspace.lints]`、glob での再輸出なし、feature は追加的に、semver、`ctor` を使わない） | BR 執筆 §9（408〜432 行）、RS m11（149〜150 行） | deny.toml の許可リストと rust-supply-chain が依存を担う。`[workspace.lints]` は未設定 | clippy の `cargo` グループは未計測 | 確認せず | 不採用 |
| A13 | 公開する型と future を `Send` にしコンパイル時に確かめる。CPU を使う処理は `spawn_blocking` に移す | BR 執筆 §7（362〜383 行）、RS m07（181〜182 行） | async 内のブロッキング処理だけ（`security-review/references/rust.md:72`） | 不可 | 確認せず | 不採用 |
| A14 | 構造化ログ（`println!` と `dbg!` を避ける）、マジックナンバーは名前付き const、`format!` で組み立てる、glob import を避ける | BR 執筆 §6（326〜360 行）、RS coding-guidelines（34 行） | 無い | `print_stdout`、`print_stderr`、`string_add`、`wildcard_imports`（4.2） | 0 件 | 不採用 |
| A15 | エラーを聞き手ごとに分類し、回復戦略（再試行・後退・遮断器・期限）を決める | RS m13（154〜156 行）。BR には無い | 無い | 不可 | 確認せず | 不採用 |
| A16 | `static` に `G_` 接頭辞を付ける、std の mpsc を crossbeam に、std の Mutex を parking_lot に | RS coding-guidelines（17・81・82 行） | 無い。既存コードの慣習（std と tokio）と異なる | 不可 | 該当なし | 不採用 |
| A17 | rust-router を最初に読み、問いを分類してから専門スキルへ振り分ける | 上流 CLAUDE.md（3〜49 行、未輸入）、RS rust-router（76〜110 行） | pr-watch の 71 行だけがエラー番号からの振り分けとして参照 | 該当なし | 該当なし | 不採用（手順の二重管理） |
| A18 | 新規プロジェクトの既定設定（`[lints.rust] unsafe_code = "warn"`、`pedantic = "warn"`、edition 2024、rust-version 1.85） | 上流 AGENTS.md（5〜20 行、未輸入） | `unsafe_code = "warn"`（Cargo.toml の `[lints]`）は rustc への引数として渡されるため、ライブラリだけでなく同じパッケージのバイナリ・結合テスト・例にも付きます。`forbid`（8 クレート）と `deny`（pelway-client-ui）はライブラリの `src/lib.rs` にある属性で、これらのライブラリでは上流の `warn` より強いため変わりません。バイナリ・結合テスト・例と、属性が無い 8 クレートのライブラリ（2.4 節）では今より厳しくなります。toolchain は `mise.toml:24` で 1.99.1 を固定 | `pedantic` と rustc の `unsafe_code` は 4.2 | 該当なし | 不採用 |
| A19 | レビューの 3 段分類（Must fix・Should fix・Consider）、最初に clippy を実行する、良い点も書く | BR レビュー §2・§4 | review-pr の must-fix と nit の 2 分類と「PR のコードを実行しない」規則 | 該当なし | 該当なし | 不採用 |
| A20 | 他言語から Rust への移植手順（先にテストを移植する、API を先に設計する） | BR rust-port 全体 | 該当なし | 該当なし | 該当なし | 不採用（移植の題材が今は無い） |
| A21 | 参照されていない 31 スキル（domain-*、LSP 系、core-*、rust-daily、rust-learner など） | RS | `docs/agents/external-skills.md:12` が未定義と記載 | 該当なし | 該当なし | 不採用（除去は本 Issue の対象外。LSP 系は Issue #1121 と同じ領域） |

Issue の本文が例に挙げた「`.clone()` で誤魔化さない推論の型」は A1 です。この規則は正本に無く、輸入済みの m01・m10・m15 にだけあります。3 件ともレビューの観点には入っていないため、レビュー担当が読む経路にありません。

### 4.2 分類 B: 今より厳しい clippy 項目

「既定」は clippy 0.1.99 での既定のグループです。「指摘」は読めた 3 週間（2026-11-13〜12-03）のレビュー指摘の件数で、4 週間ぶんではありません。

| lint | 既定 | 出典 | 本体（うち 4 週） | テスト・例（うち 4 週） | 指摘 | 推奨 |
|---|---|---|---:|---:|---:|---|
| `undocumented_unsafe_blocks` | restriction | BR `lints.toml:41`、RS coding-guidelines `clippy-lints/_index.md:11` | 2（1） | 6（0） | 3 | hatai の決定（ https://github.com/hatai/Pelway/issues/1123#issuecomment-7605539952 ）で #1090 の lint 昇格の候補として引き継ぎ済み。昇格条件を満たすかは未確認（指摘は 3 週間で 3 件、すべて nit、うち 2 件は同じ箇所の再掲） |
| `unwrap_used` | restriction | BR 29 行、RS `_index.md:5` | 0（0） | 90（29） | 0 | 不採用（再発なし） |
| `expect_used` | restriction | BR は許可（30 行） | 41（14） | 182（83） | 0 | 不採用（BR も許可） |
| `panic_in_result_fn` | restriction | BR 31 行 | 0 | 0 | 0 | 不採用 |
| `missing_panics_doc` | pedantic | BR 32 行 | 10（4） | 0 | 0 | 不採用（判断 2） |
| `missing_errors_doc` | pedantic | BR 33 行 | 32（9） | 0 | 0 | 不採用（判断 2） |
| `missing_assert_message` | restriction | BR 34 行 | 0 | 13（4） | 0 | 不採用 |
| `allow_attributes` と `allow_attributes_without_reason` | restriction | BR 37〜38 行 | 7（4） | 1（0） | 0 | 不採用（再発なし。直す箇所は 8 箇所） |
| `multiple_unsafe_ops_per_block` | restriction | BR 42 行 | 0 | 0 | 0 | 不採用 |
| `fn_params_excessive_bools`（閾値 0） | pedantic | BR 45 行、`clippy.toml:7` | 11（6） | 5（0） | 0 | 不採用 |
| `struct_excessive_bools` | pedantic | BR 46 行 | 0 | 0 | 0 | 不採用 |
| `clone_on_ref_ptr` | restriction | BR 47 行 | 25（22） | 48（13） | 0 | 不採用（直近の 22 件は pelway-gateway の `acp` 機能。記法の好み） |
| `redundant_clone` | nursery | BR 48 行 | 6（3） | 19（7） | 0 | 不採用（A1 と同じ失敗で、再発の証拠は薄い） |
| `rc_buffer` | restriction | BR 49 行 | 0 | 0 | 0 | 不採用 |
| `exhaustive_enums` | restriction | BR 52 行 | 78（16） | 0 | 0 | 不採用（全 17 クレートが `publish = false`） |
| `string_add` | restriction | BR 55 行 | 0 | 6（2） | 0 | 不採用 |
| `wildcard_imports` | pedantic | BR 56 行 | 0 | 0 | 0 | 不採用 |
| `dbg_macro` と `todo` | restriction | BR 59〜60 行 | 0 | 0 | 0 | 不採用 |
| `print_stdout` と `print_stderr` | restriction | BR 61〜62 行 | 6（1）と 38（23） | 2（0）と 4（1） | 0 | 不採用（`print_stderr` の 38 件のうち 30 件は CLI の pelway-agent-watch。BR 自身が CLI の出力を例外とする） |
| `as_conversions` | restriction | BR 65 行 | 59（22） | 28（17） | 1 | 不採用を既定とする（6 節） |
| `cast_possible_truncation` | pedantic | BR 66 行 | 19（7） | 6（1） | （同上） | （同上） |
| `cast_sign_loss` | pedantic | BR 67 行 | 8（4） | 2（1） | （同上） | （同上） |
| `missing_debug_implementations` | rustc | BR 18 行 | 30（5） | 0 | 0 | 不採用（判断 2） |
| `missing_docs` | rustc | BR 19 行 | 445（57） | 2（2） | 0 | 不採用（判断 2） |
| `unreachable_pub` | rustc | BR 20 行 | 26（19） | 8（0） | 0 | 不採用（26 件すべて pelway-agent-watch の bin） |
| `unsafe_op_in_unsafe_fn` と `rust_2018_idioms` | rustc | BR 17・21 行 | 0 | 0 | 0 | 不採用 |
| rustc の `unsafe_code` | rustc（既定 allow） | 上流 AGENTS.md 15 行（未輸入）の既定設定 `unsafe_code = "warn"` | 10（9） | 6（0） | 0 | 不採用。適用先で強さが変わります。`forbid`（8 クレート）と `deny`（pelway-client-ui）はライブラリの `src/lib.rs` にある属性で、これらのライブラリでは上流の `warn` より強いため変わりません。バイナリ・結合テスト・例（同じパッケージのものも含む）と、属性が無い 8 クレートのライブラリでは今より厳しくなります。16 件はライブラリ以外の対象だけで、`crates/pelway-agent-watch/src/io.rs`（バイナリ）が 9 件、`crates/dev-client-probe/src/bin/perf.rs`（バイナリ）が 1 件、`crates/pelway-llm/tests/`（結合テスト）が 6 件です |
| `pedantic` のグループ指定 | グループ | 上流 AGENTS.md 19 行（未輸入） | 303（127） | 158（53） | 0 | 不採用（個別に判断する。件数の多い `doc_markdown` は文書の書式） |
| `#![warn(clippy::all)]` | グループ | RS coding-guidelines 92 行 | 該当なし | 該当なし | 0 | 不採用（C1） |

「指摘 1 件」は PR #372 の nit で、廃止予定の pelway-client-ui（Issue #766）を指しています。

rustc の `unsafe_code` の 16 件は、2026-12-11 20:55 JST に `-W unsafe_code` をワークスペース全体（`--all-targets`、`CLIPPY_CONF_DIR` なし）に渡して計測しました（ほかの表の数値は 05:04〜05:09 JST の計測です）。`unsafe_op_in_unsafe_fn` は `unsafe fn` の中の各操作を `unsafe` ブロックで囲むかを検査する別の lint です。16 件は 3.1 と同じ 3 本の構成（ワークスペースの既定の機能、pelway-gateway の全機能、pelway-contract の `ts-rs`）で `-W unsafe_code` をコマンドラインで渡して計測した数です（Cargo.toml の `[lints]` に置いてビルドした結果ではありません）。機能を有効にした 2 本（`export-contract-types` などのバイナリを含む）では警告は 0 件で、合計は 16 件のままでした（22:00 JST に確認）。ライブラリからは警告が出ていません。

### 4.3 分類 C: 既に正本にあるもの

| 規則 | 素材の出典 | Pelway の正本 |
|---|---|---|
| 警告をエラーにするのは CI の `-D warnings` で、ソースに `#![deny(warnings)]` を置かない | BR 執筆 §2（49〜50 行） | `mise.toml:126`、`docs/dev-environment.md:57`。ソースに `deny(warnings)` は 0 箇所 |
| `unsafe` のブロックごとに `// SAFETY:` を書く | BR 執筆 §8（390〜392 行）、RS unsafe-checker の safety-09 | `security-review/references/rust.md:81`。ただし未修正の 2 箇所が 4.2 に残る |
| `unsafe` を使わない | 上流 AGENTS.md は `unsafe_code = "warn"` | 9 クレートのライブラリで `forbid` か `deny`（これらのライブラリでは素材より厳しい。バイナリ・結合テスト・例と、属性が無い 8 クレートのライブラリでは素材の方が厳しく、4.2 に記載） |
| ロックの guard を `.await` をまたいで持たない | BR 執筆 §7（375〜377 行）、RS m07（182 行） | `security-review/references/rust.md:72`。clippy `await_holding_lock` は既定で有効 |
| 外部入力への `unwrap`・`expect`・添字、再帰の深さ、読み込みの大きさの上限 | BR レビュー §3、BR 執筆 §5 | `security-review/references/rust.md:27`〜29 |
| 秘密を `Debug` や `Display` で出さない | BR 執筆 §4（166〜167 行） | `security-review/references/rust.md:34`〜37 |
| `as` による切り捨てと桁あふれは `try_from` と `checked_*` で扱う | BR 執筆 §4（174〜175 行）、RS coding-guidelines | `security-review/references/rust.md:41`〜42 |
| 「確かめてから使う」を同じロックの中で行う | BR レビュー §3 | `security-review/references/rust.md:73` |
| テストは観測できる挙動を確かめ、確かめ方を弱めない | BR 執筆 §11、BR レビュー §3 | `docs/agents/review/tests.md`、review-pr の 105〜111 行 |
| 依存は許可リストで制限する | BR 執筆 §9、RS m11 | `deny.toml`、rust-supply-chain（review-pr の 144 行） |
| 整形は rustfmt に任せる | BR 執筆 §1 | `mise run fmt-check`（`mise.toml:116`） |

Pelway の正本はファイルとパス（`security-review/references/rust.md:45`〜50）と SQL とテナント分離について、両素材より詳しいです。

## 5. 取り込み経路の推奨

Issue #1090 の lint 昇格、正本改訂、不採用の 3 つで分けます。

- **#1090 の lint 昇格（候補 1 件。hatai の決定で #1090 に引き継ぎ済み）**: `clippy::undocumented_unsafe_blocks`。規則は正本にあり（4.3）、読めた 3 週間でレビュー指摘が 3 件あり（すべて nit、うち 2 件は同じ箇所の再掲）、main の `crates/pelway-agent-watch/src/io.rs:217` に未修正の箇所が残り、clippy で検査できます。直す箇所は 8 箇所です（本体 2、`crates/pelway-llm/tests/` の 6）。閾値（直近 4 週で同種 3 件以上）を満たすかは未確認で、#1090 の手順での判定に委ねます（8 節の判断 1）。
- **正本改訂（候補 1 件）**: A2 の drop guard。機械的に検査できないため lint には向きません。置き場所の選択肢は 8 節の判断 4 です。
- **不採用**: 上記以外のすべて。機械的に検査できる項目のうち、コードには出ているがレビュー指摘の再発が閾値に届かないもの（`as_conversions` 系、`missing_docs` 系、`exhaustive_enums`、`fn_params_excessive_bools`、`clone_on_ref_ptr`、`print_stderr`、`allow_attributes`）は、Issue #1090 の手順ができた後で判定し直す材料として 4.2 に残します。現在 0 件の項目（`panic_in_result_fn`、`struct_excessive_bools`、`rc_buffer`、`wildcard_imports`、`dbg_macro`、`todo`、`unsafe_op_in_unsafe_fn`）は有効化しても今はコストが 0 ですが、防ぐ失敗の再発が確認できないため、親 Issue #1085 の決定 2（現行モデルでも失敗が再現するかで判定する）に照らすと外します。

## 6. レビュー指摘の再発（Issue #1090 の閾値の材料）

読んだのは、週次ダイジェストの分類結果 3 週分です（2026-11-13〜11-19、11-20〜11-26、11-27〜12-03 の `classification.json`。棚卸し担当の worktree の `.eval-workspace/review-digest/`）。分類は週次の分類スレッドが `docs/agents/review-finding-classes.md` の分類表で行ったもので、私は件数を数え、該当しうるパターンの `.rs` の指摘本文を読みました。

- 3 週間の指摘は 3,808 件（579、2,165、1,064）で、`.rs` ファイルを指すものは 412 件でした。
- 件数の多い根本原因パターンは `doc-code-mismatch` 271 件、`record-evidence-mismatch` 245 件、`stale-doc-content` 241 件、`protection-check-incomplete` 156 件、`unhandled-input-variant` 137 件でした。
- 素材の規則に対応する指摘は次の 4 種でした。
  - `// SAFETY:` コメントの欠落: 3 件（11-20〜11-26 週、分類「設計」、パターン `unnecessary-complexity`）。PR #521 の `io.rs:155`（現 217 行）が 2 回、PR #561 の `io.rs:365` が 1 回です。3 件とも nit で、レビュー担当は Claude でした。
  - 子プロセスの回収（stdin への書き込みに失敗すると `?` で戻り `wait()` を呼ばない）: 13 件（同じ週、パターン `unhandled-failure-path`）。PR #561 と #609 で、複数ラウンドで再掲されました。`io.rs:402` に同じ形が残っています。
  - `as` による切り捨て: 1 件（PR #372、nit、pelway-client-ui）。
  - `#[must_use]` の付与: 1 件（PR #441、nit、pelway-client-ui）。
- bool 引数、rustdoc、`#[non_exhaustive]`、`#[allow]`、不要な clone、`println!` に対応する指摘はありませんでした。

## 7. 文書と実装の食い違い

AGENTS.md の「Code over docs」に従い、見つけた食い違いを挙げます。

1. `.agents/skills/coding-guidelines/clippy-lints/_index.md`（輸入品で、review-pr が Rust 差分の観点として読ませる）の分類が clippy 0.1.99 と食い違います。8 行の `linkedlist`（Perf）、9 行の `wildcard_imports`（Style）、12 行の `transmute_ptr_to_ptr`（Safety）は、実際はすべて pedantic（既定 allow）です。6 行の `needless_clone` は clippy 0.1.99 に存在しない lint 名です（近いのは nursery の `redundant_clone`）。
2. `.agents/skills/coding-guidelines/SKILL.md:92` は `#![warn(clippy::all)]` を推奨しますが、調査対象版の Pelway には `#![warn(clippy::all)]` も `#![deny(warnings)]` も無く、警告をエラーにする指定は `mise.toml:126` にあります（2.4 節に挙げた `forbid`・`deny`・`allow` の属性は別にあります）。取り込みの discipline により正本が優先されます。
3. 上流 AGENTS.md と CLAUDE.md の既定設定 `unsafe_code = "warn"` は、Pelway の 8 クレートの `forbid` と pelway-client-ui の `deny` より緩く、バイナリ・結合テスト・例と属性が無い 8 クレートのライブラリ（2.4 節）よりは厳しいです。後者の対象に `-W unsafe_code` を渡して 3 通りの構成で計測すると、警告が 16 件出ました（4.2）。Cargo.toml に設定を置いてビルドした結果までは確認していません。
4. BeautifulRust `lints/lints.toml:70`〜73 は 4 つの lint を「ノイズの多い pedantic」として allow にしますが、`module_name_repetitions` は restriction、`module_inception` は style（既定 warn）です。表をそのまま貼ると `module_inception` が許され、Pelway の現在の検査より緩くなります（現在 0 件なので影響は今はありません）。
5. BeautifulRust 執筆 §5 の「ロックの毒化は致命的、`into_inner` で回復しない」は、`security-review/references/rust.md:75`（毒化を `unwrap` して全要求の停止に広げないかを見る）と、`crates/pelway-auth/src/lib.rs:93` の「poison したロックは中身を取り出して使い続ける」という既存コードと逆です。

## 8. 判断を仰ぐ点

1. **`undocumented_unsafe_blocks` を Issue #1090 の最初の昇格候補にするか。** 判断材料: 読めた 3 週間で指摘 3 件があり（4 週間のうち 1 週間分は未確認）、すべて nit で、2 件は同じ箇所の再掲です。Issue #1090 の閾値（直近 4 週で同種 3 件以上）と、題名が対象とする「再発する must-fix」に当たるかは未確認です。当たらない場合でも、直す箇所は 8 箇所で、単独の Issue で足すことは可能です。
2. **rustdoc 系の lint を課すか。** `missing_docs` は本体に 445 件あります。全 17 クレートが `publish = false` で、読者は workspace 内の開発者だけです。課すなら既存分を一括で直す必要があります（clippy 自体に既存分を除外する仕組みは、確認した範囲では見当たりません）。
3. **参照されていない 31 スキルの扱い。** このまま残すか、観点に加えるか、除去するかです。A1 を採用するなら、review-pr の観点表に m15 を 1 行足す形が最も小さくなります。
4. **A2 の置き場所。** review-pr の観点表に m12-lifecycle を足す（輸入品を書き換えずに済む）か、`security-review/references/rust.md` に規則の文を足すかです。再発は `pelway-agent-watch` の 1 クレートに集中しています。

### hatai の決定（2026-12-11 09:37 JST）

決定記録は https://github.com/hatai/Pelway/issues/1123#issuecomment-7605539952 です。判断 1 から 4 を hatai が次のように決めました。

1. `undocumented_unsafe_blocks` は #1090 の lint 昇格の候補として引き継ぎました（ https://github.com/hatai/Pelway/issues/1090#issuecomment-7605534595 ）。指摘 3 件がすべて nit で、2 件が同じ箇所の再掲である点は留保として記載しました。「再発する must-fix」に当たらない場合の単独 Issue への切り出しは、#1090 側の判定に委ねています。昇格条件を満たすかは、ここでは未確認のままです。
2. rustdoc 系の lint は課しません（不採用）。
3. 参照されていない 31 スキルはこのまま残します（不採用）。A1 も不採用で、review-pr の観点表に m15 は足しません。
4. A2 は review-pr の観点表に m12-lifecycle を 1 行足す形を既定とし、Issue #1137 として起票しました。

上記の 2 件（lint 候補 1 件・正本改訂 1 件）以外は不採用です。

## 9. 未確認・できなかったこと

- レビュー指摘の分類結果は 3 週分だけです。2026-12-04〜12-10 の週の結果は手元にありませんでした。
- 分類は週次の分類スレッドの結果をそのまま使い、3,808 件をすべて読んだわけではありません。該当しうるパターンの `.rs` の指摘だけを読みました。「再発の証拠なし」は「3 週間の分類結果に該当が無い」ことを意味し、失敗が起きていないことの証明ではありません。
- clippy の `cargo` グループと nursery の `large_stack_arrays` は計測していません。
- BeautifulRust の `references/`（出典の要約）、`evals/`、MCP サーバー、`benchmarks/` は読んでいません。Rust Skills の domain-* 7 件と LSP 系 6 件は見出しと一部だけです。
- `#[allow]` を `#[expect]` に替えたとき、feature の有効・無効の両方で期待どおりにいくかは確認していません。
- 上流 Rust Skills のライセンス表示の扱いは判断していません。

## 10. 使ったスキルと証拠の場所

- 使ったスキル: `investigate-bug`、`ja-text-communication`（報告の書式）。
- clippy の生の出力と集計: `/tmp/opencode/i1123/`（`clippy.json`、`clippy-gw.json`、`clippy-ct.json`、`u-all.tsv`、`blame3.tsv`、`final.txt`）。再起動で消える可能性があります。
- 上流から取得したファイル: `/tmp/opencode/rust-skills/` と `/tmp/opencode/beautifulrust/`。
- レビュー指摘の分類結果: `/home/hatai/.t3/worktrees/Pelway/t3-ed788207-87cdbd02f51dbabc/.eval-workspace/review-digest/` の 3 週分（結合した抜き出しは `/tmp/opencode/i1123/digest/rows.json`）。

計測の再現コマンドです。`<作業ディレクトリ>` に BeautifulRust の `lints/clippy.toml` を置き、`CLIPPY_CONF_DIR` と `CARGO_TARGET_DIR` に指定します。3 本の対象は `mise.toml:126` の `mise run clippy` と同じです。

```bash
FLAGS='-W clippy::pedantic -W clippy::restriction -W clippy::redundant_clone -W unsafe_op_in_unsafe_fn -W missing_debug_implementations -W missing_docs -W unreachable_pub -W rust_2018_idioms'
export CLIPPY_CONF_DIR=<作業ディレクトリ> CARGO_TARGET_DIR=<作業ディレクトリ>/target
mise exec -- cargo clippy --workspace --all-targets --locked --message-format=json -- $FLAGS > ws.json
mise exec -- cargo clippy -p pelway-gateway --all-targets --all-features --locked --message-format=json -- $FLAGS > gw.json
mise exec -- cargo clippy -p pelway-contract --all-targets --features ts-rs --locked --message-format=json -- $FLAGS > ct.json
```

件数は、3 つの出力を合わせて `crates/` の下の警告を lint×ファイル×行で重複なく数えます（lint 名は `message.code.code`、位置は最初の span の `file_name` と `line_start`）。「本体」と「テスト・例」はファイルのパスで分けます。

```bash
cat ws.json gw.json ct.json | jq -r 'select(.reason=="compiler-message") | .message as $m | select($m.level=="warning") | select(($m.spans[0].file_name // "") | startswith("crates/")) | [($m.code.code // "none"), $m.spans[0].file_name, ($m.spans[0].line_start|tostring)] | @tsv' | sort -u
```

「うち直近 4 週」は、ヒットした各行の `git blame --line-porcelain` の author-time が 2026-11-13T00:00:00Z 以降かで分けます。

rustc の `unsafe_code` の 16 件（4.2）は、上の 3 本のコマンドについて、`CLIPPY_CONF_DIR` を解除して（`unset CLIPPY_CONF_DIR`。この計測では設定していません）、`-- $FLAGS` を `-- -W unsafe_code` に替えたものを実行し、その出力（`uws.json`、`ugw.json`、`uct.json`）を次で数えます。`CARGO_TARGET_DIR` は上で設定したものを使います。

```bash
unset CLIPPY_CONF_DIR
mise exec -- cargo clippy --workspace --all-targets --locked --message-format=json -- -W unsafe_code > uws.json
mise exec -- cargo clippy -p pelway-gateway --all-targets --all-features --locked --message-format=json -- -W unsafe_code > ugw.json
mise exec -- cargo clippy -p pelway-contract --all-targets --features ts-rs --locked --message-format=json -- -W unsafe_code > uct.json
```

```bash
cat uws.json ugw.json uct.json | jq -r 'select(.reason=="compiler-message") | .message as $m | select(($m.code.code // "") == "unsafe_code") | select(($m.spans[0].file_name // "") | startswith("crates/")) | [$m.spans[0].file_name, ($m.spans[0].line_start|tostring)] | @tsv' | sort -u
```
