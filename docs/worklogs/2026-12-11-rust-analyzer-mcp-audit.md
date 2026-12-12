# rust-analyzer-mcp の監査と計測の記録（Issue #1121）

調査日: 2026-12-10 〜 2026-12-11（JST）
調査者: 調査スレッド（T3 の worktree スレッド、opencode・`zai-coding-plan/glm-5.4`）
依頼: Issue #1121 の hatai コメント（2026-12-10）「コード監査 → 隔離 worktree で計測・試行 → 数字つきレポートまで。監査で落ちたらそこで終了し、その旨を記録する」
正本の版: `origin/main` の `9a50ed27f88f8a82d8ba9f10b094ee7def946194`

## 0. 結論

- rust-analyzer-mcp（Rust の言語サーバー rust-analyzer を MCP サーバーとして公開する道具。MCP は Model Context Protocol の略で、エージェントが外部の道具を呼ぶためのプロトコルです）自身がファイルを書き込む経路は、監査した版（main の `6b0e839`）に 1 件もありませんでした。公開する 12 個のツールのうち 8 個は照会、3 個は編集内容をデータとして返すもの、1 個は解析対象の workspace を切り替えるものです。
- ツールを絞る機能はありません。12 個のツールは常にすべて公開され、`rust_analyzer_rename`・`rust_analyzer_format`・`rust_analyzer_set_workspace` を隠す指定も、読み取り専用であることを機械的に示す注釈（MCP の `annotations`）もありません。
- T3 の機能で配ると、レビュー担当 3 系統すべてに同じツールが見えます。レビュー担当 `devin_review` の「接続している MCP サーバーは `t3-code` だけ」という条件に反するため、Issue #1089 の fail-closed（設定の不備なら何もせず止まる運用）を増やします。この経路は監査条件を満たしません。
- 実装担当の Devin だけに配るには、Devin 自身のユーザー層設定（`~/.config/devin/mcp_config.json`）を使うことになります。この経路は、MCP サーバーとその子プロセスが、エージェントの exec と同等以上で、`~/.config/devin`・`~/.local/share/devin` の資格情報と T3 の接続用環境変数を隠す隔離の内側で動くと確認できる場合に限り監査条件を満たす見込みです。`devin-impl` の外側の bwrap の内側にいるだけでは、Devin 本体と同じく資格情報を読めるため足りません。実際には配って確かめていません。
- 計測の結果、採用の判断に効く事実が 3 つ分かりました。計測対象の `9a50ed27` では Pelway の toolchain に `rust-analyzer` と `rust-src` の部品が無く、`rust-src` が無い状態では clean なファイルに誤りの診断 93 件を出します。解析対象ごとの初回起動は 34〜40 秒かかり、最初の照会は 1 回失敗します。起動の長さは機械の負荷に強く依存し、負荷の平均が 20〜27 のときは同じコピーで最初の応答まで 220 秒かかりました。
- Devin による試行（受け入れ条件の 3 番目）は、プロジェクト外の MCP 登録と、資格情報の遮蔽を含む隔離の確認が未完了のため実施していません。この記録の試行の節は、同じ問い合わせをスクリプトで流した代用の記録です。

## 1. 報告の読み取り

Issue #1121 は不具合の報告ではなく道具の監査の依頼なので、skill `investigate-bug` の 10 項目は次の内容で読みました。

- 期待: rust-analyzer-mcp が読み取り専用で使えるか、そして実装エージェントの型・参照に関する推測を照会で置き換えられるかが、数字で判断できる。
- 実際: 監査と計測は済み、Devin による試行は未実施（プロジェクト外の MCP 登録と、資格情報の遮蔽を含む隔離の確認が未完了）。
- 対象: `zeenix/rust-analyzer-mcp`（MIT ライセンス）と、配る相手である T3 の実装担当 Devin。
- 場所: T3 の worktree 群（開発機）。計測は調査スレッドの sandbox 内の `/tmp/opencode/i1121/` で実施。
- 版: 監査対象は main の `6b0e839d06017a5a5ac6b4e28a4a5bf389e53993`（2026-10-30）。公開版は crates.io の 0.4.0（タグ `v0.4.0` = `78966b1`、2026-08-22）。Pelway 側は `9a50ed27`。
- 時刻: 計測は 2026-12-11 00:00 〜 00:11（JST）。
- 頻度: 該当なし（不具合ではない）。
- 回帰か: 該当なし。
- 最後に動いた版: 該当なし。
- 重さ: 該当なし（不具合ではない）。

受け入れ条件と、この記録の対応は次のとおりです。

| 受け入れ条件（Issue 本文） | 状態 | 根拠 |
|---|---|---|
| コード監査レポート（公開ツール一覧、書き込み系の有無と無効化可否、`--features` / `--config` で実ビルド設定に合わせられるか） | 済み | 2 節・3 節 |
| T3 で実装担当（Devin）に MCP を配れるかの確認 | 文書と道具の界面まで確認、実配布は未実施 | 4 節 |
| 試行スレッドでの記録（照会で潰せた推測・取りこぼしの例と往復数） | 未実施（代用の記録のみ） | 6 節 |
| 採用可否の推奨 | あり | 7 節 |

## 2. コード監査

### 2.1 対象の概観

GitHub API（2026-12-11 JST）の値です。スター 107、fork 23、open な Issue 20、作成 2025-08-24、最終 push 2026-10-30、コミット 144 件。直近のコミットは Zeeshan Ali Khan と IconRunner05 の 2 人によるものです。公開版 0.4.0 のあとに 13 件のコミットがあり、そのうちの一部がツールの挙動を変えます（2.6 で後述）。

### 2.2 公開ツール一覧

`src/mcp/tools.rs` の `get_tools()`（4 行目から）が返す 12 個です。分類は調査者によります。

| 分類 | ツール | 個数 |
|---|---|---|
| 照会（結果を返すだけ） | `rust_analyzer_hover`、`_definition`、`_references`、`_completion`、`_symbols`、`_workspace_symbols`、`_diagnostics`、`_workspace_diagnostics` | 8 |
| 編集内容をデータとして返す（ファイルは変えない） | `rust_analyzer_format`、`_code_actions`、`_rename` | 3 |
| 解析対象の workspace を切り替える | `rust_analyzer_set_workspace` | 1 |

公開版 0.4.0 は 11 個で、`rust_analyzer_workspace_symbols` は main にだけあります。

### 2.3 書き込み系の有無

- サーバー自身のファイルへの書き込みは 0 件です。`src/` の本番コードのファイル操作は `tokio::fs::read_to_string` の 4 か所だけです（`src/mcp/server.rs:76`、`:103`、`src/mcp/handlers.rs:354`、`:372`）。`#[cfg(test)]` の試験コードには `std::fs::read_to_string` がありますが（`src/mcp/server.rs:453`）、実行時の経路ではありません。`std::fs::write`、`File::create`、`remove_file` に一致する箇所はありません。
- `rust_analyzer_rename` は編集内容を返すだけです。`src/mcp/handlers.rs:290` から `:343` までが該当し、実際の出力には `"applied": false` が付いていました。モジュール名を変えたときのファイル操作（作成・改名・削除）も `file_operations` というデータとして返します。
- `rust_analyzer_format` は `src/mcp/handlers.rs:244` から `:261` までで、整形の差分を返すだけです。
- LSP（言語サーバーとその利用側の間のプロトコル）の `workspace/applyEdit` で編集を受け取る経路はありません。クライアントの能力宣言（`src/lsp/client.rs:266` から `:345`）に `applyEdit` が無く、rust-analyzer からの要求に答える `answer_request`（`src/lsp/connection.rs:275` から `:312`）が受け付けるのは `workspace/configuration` と `window/workDoneProgress/create` の 2 種だけで、ほかは辞退します。
- 動的な確認: Pelway のコピー 1804 ファイルの内容の hash を、`format`・`rename`・`code_actions` を呼ぶ前後で比べ、4 回の実行すべてで一致しました。

間接的な副作用は 2 つあります。

- サーバーは `rust-analyzer` を PATH から探して起動します（`src/lsp/client.rs:93` から `:117`）。`rust-analyzer` は cargo を動かすので、依存クレートの build script と proc-macro のコードが実行され、`target/` に成果物が書かれます。計測では `target/` は 2.4 GB になりました。エージェントがその workspace で `cargo check` をするのと同じ信頼関係です。
- `rust_analyzer_set_workspace` は受け取ったパスを制限しません（`src/mcp/handlers.rs:509` から `:537`）。計測では、最初の workspace の外のディレクトリへ 0.3〜0.4 秒で切り替わりました。切り替え先で cargo が動くので、このサーバーが sandbox の外で動いていると、worktree の外へ書き込む経路になります。

この 2 つ目の経路があるため、「サーバー自身がソースファイルを書き換えるツールを持たない」ことと「読み取り専用の道具として切れる」ことは別です。`set_workspace` は任意のパスを受け、切り替え先で rust-analyzer を自動起動します。rust-analyzer へ渡す既定の設定では build script と proc-macro が有効です（`src/settings.rs:93` から `:110`）。各ツールの `file_path` も absolute path と `file://` URI を受け、workspace の中に制限されません（`src/mcp/tools.rs:13` など）。したがって、MCP サーバーがエージェントの sandbox の外で動く配置では、プロンプト注入を受けたエージェントが指定した workspace の build script や proc-macro を sandbox の外で実行させられます。

### 2.4 無効化可否

- 書き込み系のツールは 2.3 のとおり 0 件なので、無効化する対象はありません。
- ツールを絞る指定はありません。`tools/list` は `get_tools()` の固定の一覧を返し（`src/mcp/server.rs:298`）。ビルド設定を変えるコマンド行の選択肢は `--all-features`、`--features`、`--no-default-features`、`--config` の 4 つだけです（`src/cli.rs:70` から `:78`）。
- `rust-analyzer` は `PATH` から探し（`src/lsp/client.rs:582` から `:591`）、見つからなければ `HOME/.cargo/bin/rust-analyzer` を試します。子プロセスへ明示的に渡す環境変数は `XDG_CACHE_HOME`、`CARGO_TARGET_DIR`、`TMPDIR` の 3 つだけで（`src/lsp/client.rs:105` から `:113`）、`rust-analyzer` の場所や公開するツールを指定する変数はありません。
- MCP の注釈はありません。ツール定義は `name`、`description`、`inputSchema` の 3 項目だけです（`src/protocol/mcp.rs:36`）。`initialize` の応答も `capabilities: {"tools": {}}` です。計測でも、注釈を持つツールは 12 個中 0 個でした。

### 2.5 `--features` / `--config` で実ビルド設定に合わせられるか

コマンド行の指定は rust-analyzer の設定に写ります（`src/settings.rs:93` から `:128`）。Pelway のコピーで 4 通りの起動を試して、3 つとも効きました。

| 確認したこと | 起動時の指定 | 結果 |
|---|---|---|
| feature で隠れたコードを解析できる | `--features pelway-gateway/acp` | 指定なしでは `acp.rs` の `MaybeUndefined` の hover が `null`。指定ありでは `agent_client_protocol::serde_util` の enum と分かった |
| rust-analyzer 経由で clippy を診断に使える | `--config check.command=clippy` | clippy 専用の指摘（`needless_bool`、`len_zero`）が警告 2 件として出た。指定なしでは 0 件 |
| `-D warnings` を渡せる | さらに `--config 'check.extraArgs=["--","-D","warnings"]'` | 同じ 2 件が警告ではなくエラーになった |

限界が 2 つあります。

- サーバー 1 つにつき設定は 1 つです。Pelway の検査は 3 回の呼び出しです（`mise.toml` の `clippy` タスク。workspace 全体の既定の feature、`pelway-gateway` の `--all-features`、`pelway-contract` の `--features ts-rs`）。1 つのサーバーでは 3 回分を同時に再現できません。
- feature を指定しないとき、隠れたコードの照会は `null` で、理由は書かれません。

### 2.6 供給元の状態

- 依存は `Cargo.lock` に 292 パッケージ（名前が同じで版が違うもの 18 組）、このうち実行時に必要なもの 80 パッケージ（`cargo tree -e normal`）。git を取得元にする依存は 0 件です。
- Pelway の `deny.toml` で cargo-deny 0.20.2 を上流の `Cargo.lock` に掛けると、`advisories FAILED, bans FAILED, licenses ok, sources ok` でした。advisories の失敗 8 件（脆弱性 7 件と取り下げ 1 件）のうち実行時の依存に当たるのは、`bytes` 1.10.1（RUSTSEC-2026-0007）、`serde_json` 1.0.143（RUSTSEC-2026-0649・0650・0659）、`url` 2.5.7（RUSTSEC-2026-0592）の 3 クレート 5 件と、取り下げ済みの `pin-project-lite` 0.2.16 です。`crossbeam-epoch` と `h2` の 2 件は開発用の依存だけにあります。bans の失敗は、開発用依存 `test-support = { path = "test-support" }` を Pelway の規則が版の指定の無い依存（ワイルドカード）と数えたものです。
- MCP サーバー自身の通信経路は標準入出力だけで、ネットワークに接続口を公開しません。子プロセスの通信や解析対象からの入力経路はここでは確認していません。ただし上流の `Cargo.lock` のまま `--locked` で build すると、修正版がある依存を古いまま取り込みます。
- 上流の CI は Action をタグで指定しています（`release.yml` の 58・63・73 行目と `rust.yml` の 84 行目）。コミット hash での固定はありません。crates.io への公開は release-plz が自動で行います（`release-plz.toml` の `publish = true`）。
- 公開版 0.4.0 には、workspace の読み込みが終わる前に照会へ `null` や `[]` を返す欠陥があります。main のコミット `b40f37f`（2026-09-12）が 30 秒まで待って理由を返すように直しましたが、未公開です（v0.4.0 のコードを読んで分かったことで、v0.4.0 を実行して確かめてはいません）。main の版も `--version` は `0.4.0` と出るので、版番号では両者を区別できません。

### 2.7 文書とコードの不一致（上流の README 対象）

- ツールの数: README は 11 個を載せています。main のコードは 12 個で、`rust_analyzer_workspace_symbols` の説明がありません。
- `rust_analyzer_format` の戻り値: README は「整形済みなら空の配列を返す」と書きます。計測では `null` でした。
- `rust_analyzer_workspace_diagnostics` の範囲: README は「workspace 全体の診断」と書きます。計測では、そのセッションで開いた 2 ファイル分だけが返りました。rust-analyzer 1.99.1 はこのツールが使う LSP の要求 `workspace/diagnostic` に `unknown request` と答えています（`ERROR unknown request` が stderr の記録に実行ごとに 1 行）。

## 3. 計測

### 3.1 方法

- 対象: Pelway の `9a50ed27` を `git archive` で `/tmp/opencode/i1121/pelway-snap` に展開したコピー（1804 ファイル、`Cargo.lock` に 873 パッケージ、17 クレート）。どの worktree にも書き込まないためにコピーを使いました。このコピーでは rust-analyzer がファイル監視の警告 `notify error: No path was found.` を実行ごとに数回出しました（原因は調べていません）。
- 使った版: rust-analyzer-mcp は main の `6b0e839` を `cargo build --release --locked` で build（実時間 23.7 秒、CPU 時間 55.5 秒、binary 2.63 MB）。rust-analyzer は 1.99.1（`58cf8f9`、2026-10-13）、rust-src も 1.99.1。両方とも Rust の配布サーバー `static.rust-lang.org/dist/2026-10-15/` から取り、sha256 が `channel-rust-1.99.1.toml` の記載と一致することを確かめました（rust-analyzer `5f2613d6…57bf`、rust-src `e485a88c…f22d`）。共有の toolchain には足していません。
- 環境: 調査スレッドの sandbox 内。論理 CPU 24 個、負荷の平均 0.8〜5.0。cargo は toolchain のものを直接使い、mbx を経由させませんでした。crates.io のキャッシュは既に 1942 件ありました。`target/` は冷間の実行では空から始めました。「冷間・`rust-src` あり」の 1 回だけは、2.5 の確認のために `pelway-contract` へ小さな module を 1 つ加えたコピーで実施しました（`i1121_probe.rs`。clippy の指摘 2 件を含む関数 1 つ）。
- 手順: MCP の要求を stdio で送る Python の script（`/tmp/opencode/i1121/harness.py`）で、`initialize`、`tools/list`、`resolve_decider`（`crates/pelway-contract/src/approval.rs:118`）への hover・definition・references・`workspace_symbols`、`diagnostics`、`format`、`rename`、`code_actions`、`workspace_diagnostics`、`set_workspace` をこの順に 1 回ずつ呼びました。失敗や「不完全」の注記を返した呼び出しは、エージェントがやり直すのと同じように呼び直しました。
- 正解との比べ方: definition の位置と references の件数は、`crates/` 以下の `.rs` ファイルを語の一致で検索した結果（定義 1 か所、使用 1 か所の計 2 か所）と比べました。

### 3.2 結果

4 通りの実行の数値です。「冷間」は `target/` が空、「暖間」は同じコピーで 2 回目以降の起動です。

| 条件 | 最初に正しい hover を受け取るまで | 失敗した hover の往復 | 診断が揃うまで | 不完全だった診断の往復 | clean なファイルの診断 | プロセス群の最大メモリ | 同時実行した rustc の最大数 |
|---|---|---|---|---|---|---|---|---|
| 冷間・`rust-src` 無し | 33.8 秒 | 1 回 | 66.2 秒 | 1 回 | エラー 93 件 | 8453 MiB | 24 |
| 暖間・`rust-src` 無し | 5.9 秒 | 0 回 | 8.0 秒 | 0 回 | エラー 93 件 | 4185 MiB | 0 |
| 暖間・`rust-src` あり | 8.8 秒 | 0 回 | 11.5 秒 | 0 回 | エラー 0 件 | 5250 MiB | 0 |
| 冷間・`rust-src` あり | 40.0 秒 | 1 回 | 72.1 秒 | 0 回 | エラー 0 件 | 10230 MiB | 24 |

各列の意味は次のとおりです。

- 「失敗した hover の往復」は、`rust-analyzer is still loading the workspace after 30s. …` というエラーで返った呼び出しの回数です。冷間では 1 回目が 30.0 秒待って失敗し、2 回目が成功しました。
- 「clean なファイルの診断」は `crates/pelway-contract/src/approval.rs` を `rust_analyzer_diagnostics` で調べた `errors` の件数です。main の検査が通っているはずのコードです。2.5 の確認では、rust-analyzer-mcp に `check.command=clippy` を指定し、rust-analyzer 経由で clippy の診断を出させています。独立した比較検証として、Pelway のコピーへ `cargo clippy` を直接走らせてはいません。
- 「プロセス群の最大メモリ」は、MCP サーバーとその子プロセス（rust-analyzer、proc-macro サーバー、cargo、rustc）の RSS（プロセスが使っている物理メモリ）の合計の最大値を 0.5 秒間隔で測ったものです。

読み取れること:

- `rust-src` が無いと、誤りの診断が出ます。内訳は `unresolved-macro-call` 66 件、E0425 が 13 件、E0599 が 12 件、E0282 が 2 件で、rust-analyzer の stderr に `ERROR can't load standard library, try installing rust-src` が出ています。`rust_analyzer_workspace_diagnostics` は同じ状態で 2 ファイル合計 556 件を返しました。計測対象の `9a50ed27` における Pelway の toolchain は `mise.toml` で `rustfmt`、`clippy`、`llvm-tools` の 3 部品だけを宣言しており、`rust-analyzer` も `rust-src` も入っていません。
- 正しさは、hover・definition・references では `rust-src` の有無にかかわらず正解と一致しました（4 回の実行すべて）。definition は 1 か所、references は 2 か所で検索結果と同じです。
- 冷間の 1 回の起動で、`target/` は 2.4 GB、CPU 時間は 10 分 8 秒〜10 分 43 秒（user）になりました。

### 3.3 環境ごとの読み替え

この計測はエージェントのスレッド内での使用と次の点が違います。実運用ではここが変わる可能性があります。

- T3 が起動する MCP サーバーは、エージェントの sandbox の外で動く見込みです。T3 自身の MCP サーバーについては `docs/dev-environment.md:428` に「T3 のサーバーの中で動き、レビュースレッドの sandbox・ネットワーク制限・`GH_CONFIG_DIR` の差し替えが効かない」とあります。利用者が追加する標準入出力のサーバーで同じかは確かめていません。
- cargo が mbx を経由すると、キャッシュの場所と冷間の長さが変わります。
- 複数のスレッドが同時に使うと、スレッドごとに rust-analyzer が 1 つ動きます。

### 3.4 追計測: 機械の負荷が高いときの起動

- 2026-12-11 01:14 〜 01:18 に、同じコピー（`target/` あり、`rust-src` あり）で `rust_analyzer_references` を最初の呼び出しとして実行しました。最初の応答まで 220 秒かかりました。その直後の負荷の平均（1 分・5 分・15 分）は 19.8・23.8・27.0 で、ほかのプロセスの rustc が動いていました。
- MCP サーバーの stderr の記録では、`Starting rust-analyzer process` が 01:14:00、`rust-analyzer reports quiescent: true` が 01:18:00 でした。
- 1 回の呼び出しは 30 秒で「still loading」のエラーで返るため、220 秒は失敗 7 回のあとの成功と読めます。呼び出しの回数は記録していないので、所要時間からの推定です。
- 同じコピーで負荷の平均が 0.8〜5.0 のときは 8.8 秒でした（3.2 の表）。

## 4. T3 で実装担当（Devin）に配れるか

- T3 の MCP サーバーの設定は環境単位かプロジェクト単位です。T3 の文書（`pingdotgg/t3code` の `docs/user/tools.md`）に「T3 Code can add MCP servers to the agent sessions on an environment」とあり、受け取るのは「Claude, Codex, Grok Build, OpenCode and the ACP agents」と書かれています。ACP は Agent Client Protocol の略で、T3 が Devin などのエージェントを起動するためのプロトコルです。Devin は ACP のエージェントなので、レビュー担当の `devin_review` も同じものを受け取ります。担当や役割ごとに絞る項目は、読んだ範囲の T3 の文書（`docs/user/` の `tools.md`、`providers-acp.md`、`project-settings.md`）にも、このスレッドから呼べる道具 `t3_mcp_server_update` の引数（`environmentId`、`projectId`、`name`、`server`）にもありません。
- 現在、環境に登録された MCP サーバーは 0 件です（`t3_mcp_servers_read` の応答が空）。
- リポジトリの `t3.json` に MCP サーバーを書く欄はありません（schema が `additionalProperties: false` で、項目は `scripts` など）。
- `delegate_task` で Devin に渡せる選択肢は `mode`、`thought_level`、`speed` の 3 つで、MCP サーバーの指定はありません。
- レビュー担当への影響は 3 系統で異なります。
  - `devin_review`: `mcp_list_tools` で「サーバーは `t3-code` だけ」であることを確認する運用です（`docs/dev-environment.md` の「ツールの制限と一覧の取り方」）。サーバーが 1 つ増えるとこの条件に反します。
  - `codex_review`: T3 のサーバーを `~/.codex-review/config.toml` の `[mcp_servers.*]` で名前を指定して止める運用です（`docs/dev-environment.md:421`）。新しいサーバー分の記述を足さないと見えます。
  - `claude_review`: `mcp__` で始まるツールが一覧に無いことを確認する運用です（`docs/dev-environment.md:509`）。`mcp__<サーバー名>__…` が増えます。
- skill `review-pr` の fail-closed の基準は担当ごとに違います。`claude_review` では、GitHub を変更できるかに関わらず `mcp__` で始まるツールが一覧に残っていれば運用に使えません（`docs/dev-environment.md:509`）。`codex_review` での fail-closed の基準は「GitHub を変更できるツール」です（`.agents/skills/review-pr/SKILL.md:23`）。rust-analyzer-mcp のツールは GitHub を変更できないので、`codex_review` ではこの基準だけでは即座の fail-closed に当たらないと読めます。ただし判定はレビュー担当の判断で、`rename`、`format`、`set_workspace` を書き込み系と読む余地は残ります（推定）。
- Devin だけに配る経路は、Devin のユーザー層設定です。`docs/dev-environment.md` の「MCP とスキルの取り込み」に、Devin CLI は `XDG_CONFIG_HOME`（既定は `~/.config`）の `devin/mcp_config.json` を読むこと、`devin_review` は専用のルートで動かすのでふだんの `~/.config/devin/mcp_config.json` は読まないことが書かれています。実装担当の起動ラッパー `scripts/agent-sandbox/devin-impl` は `XDG_CONFIG_HOME` を変えていません。リポジトリ内の `.devin/mcp_config.json` を使う方法は適しません。`docs/dev-environment.md:545` はこのファイルを Devin CLI がプロジェクト層として読むファイルに挙げており、委託のレビューは PR の head の checkout で動くため、PR が足した設定を `devin_review` が読みうるためです（`devin_review` で実際に読まれるかは試していません）。
- この経路は T3 の機能ではなく、リポジトリの外の設定です。`docs/dev-environment.md` の記載例では、リポジトリ外の設定は hatai が手で適用しています。

`docs/dev-environment.md` の「実装担当の sandbox（agent-sandbox）」では、Devin のプロセスは `credentials.toml` を読める一方、agent のコマンドは `~/.local/share/devin` がマスクされたネストした namespace で動くと説明されています。そのため、Devin 本体側の wrap namespace にいるだけでは、コマンド側と同じ遮蔽とは言えません。

確かめていないこと:

- Devin の `mcp_config.json` の書式と、Devin が起動する MCP サーバーとその子プロセスが、エージェントの exec と同等以上で、資格情報を隠す隔離の内側で動くか。`devin-impl` の外側の bwrap の内側にいるだけでは不十分です。
- T3 に登録した標準入出力のサーバーが sandbox の外で動くか。

## 5. 監査条件との照合

親 Issue #1085 の spec（コメント 7584866774）の「MCP 2件」の採用条件は「読み取り専用で切れること。書き込み系ツールを無効化できるかを監査で確認し、レビュー環境の fail-closed 問題（#1089）を悪化させない」です。

| 条件 | T3 の機能で配る場合 | Devin のユーザー層設定だけで配る場合 |
|---|---|---|
| 読み取り専用で切れること | 満たさない。書き込み系ツールは 0 件だが、T3 が起動する標準入出力サーバーが各エージェントの sandbox の内側で動くことは確認できず、sandbox の外なら `set_workspace` と build script・proc-macro の経路で任意のコードを実行できる | 条件付き。MCP サーバーとその子プロセスが、エージェントの exec と同等以上で、`~/.config/devin`・`~/.local/share/devin` の資格情報と T3 の接続用環境変数を隠す隔離の内側で動くことを確認できれば、エージェント自身が `cargo check` をするのと同じ信頼関係になる。`devin-impl` の外側の bwrap の内側にいるだけでは不十分で、確認できるまでは満たさない |
| #1089 を悪化させない | 満たさない（`devin_review` の条件に反する） | レビュー担当には見えない見込み（未検証） |

監査は経路によって落ち方が分かれました。T3 の機能で配る限りは監査で落ちます。Devin のユーザー層設定に限る場合は、MCP サーバーとその子プロセスが、エージェントの exec と同等以上で、資格情報を隠す隔離の内側で動くことを確認できれば落ちない見込みです。`devin-impl` の外側の bwrap への所属だけでは不十分で、その確認ができるまでは、「読み取り専用で切れる」を満たしたとは言えません。この確認は資格情報を持たない検証環境で行い、合格してから通常の Devin 環境で設定を有効にします。計測の数値はこの配置の確認に関係なく必要なため、経路の判断を待たずに実施しました。

## 6. 試行の記録（スクリプトによる代用）

Devin による試行は実施していません。代わりに、3.1 の手順で分かった例を、受け入れ条件の 3 番目と同じ形で記します。エージェントによる試行ではないため、参考にしてください。

照会で確定できたこと（暖間では各 1 往復、冷間では最初の 1 往復が失敗）:

- `resolve_decider` の定義場所: `approval.rs:118`（1 から数える）。definition が返す位置は検索結果と一致しました（4 回中 4 回）。
- `resolve_decider` の使われている場所: references は 2 か所（定義と `ledger.rs:192` の使用）で、検索結果の 2 か所と一致しました（4 回中 4 回）。「使われていないのでは」という推測を 1 往復で排除できます。
- `ApprovalPolicy` の定義場所: `workspace_symbols` は 1 件（`approval.rs:95`）を返しました。
- feature で隠れた型: `--features pelway-gateway/acp` のとき、`MaybeUndefined` が `agent_client_protocol::serde_util` の enum であることが 1 往復で分かりました。

取りこぼしの例:

- 冷間起動直後の照会は 30.0 秒待ってエラーになり、1 往復が無駄になります（冷間の 2 条件でそれぞれ 1 回）。
- `rust-src` が無い環境では、diagnostics が clean なファイルにエラー 93 件を出します（2 条件）。誤りを正しいものとして受け取る恐れがあります。
- feature を指定しないと、隠れたコードの hover が理由のない `null` で返ります（1 回）。
- `workspace_symbols` の検索は曖昧一致で、`resolve_decider` の問いに無関係な試験関数 `create_card_resolves_the_decider_at_creation` が混ざりました（返った 2 件のうち 1 件）。ツールの説明にこの注意が書かれています。
- `rust_analyzer_workspace_diagnostics` は開いたファイル分しか返しません（2 ファイル）。
- `rust_analyzer_format` は整形済みのファイルに `null` を返します。README は空の配列と説明しているため、失敗と読む余地があります。

## 7. 推奨

- T3 の MCP サーバー機能（環境またはプロジェクト単位の `mcpServers`）への組み込みは、推奨しません。レビュー担当 3 系統すべてにツールが見えて #1089 を悪化させ、ツールを絞って避けることもできないためです。
- 実装担当の Devin だけに配ることは、Devin のユーザー層設定で、かつ MCP サーバーとその子プロセスが、エージェントの exec と同等以上で、資格情報を隠す隔離の内側で動くと確認できるなら、監査条件を満たす見込みです。試す場合は、先に次の前提をそろえます。
  - toolchain に `rust-analyzer` と `rust-src` を足す（`mise.toml` の `rust.components` の変更）。足さないと診断は使えません。
  - 起動引数で `check.command=clippy`、`check.extraArgs=["--","-D","warnings"]`、対象の feature を指定する。
  - 解析対象ごとに、初回は 34〜40 秒と 1 回の失敗した往復、最大メモリ 5〜10 GB、`target/` 2.4 GB を受け入れる。
  - main の `6b0e839` をコミット hash で固定して build する。公開版 0.4.0 は読み込み中に無答を返します。採用時の build では、上流の `Cargo.lock` の既知の脆弱性を `cargo update -p` で解消する。今回の統合手順の試行では、監査・計測と同じ上流 lock の binary を使い、依存の更新は試行の必須条件にしない。採用時は更新した build に替える。
  これらの前提をそろえた最終的な起動設定について、次の順序で進めます。
  1. 通常の Devin 環境で設定を有効にする前に、資格情報を持たない検証環境で、最終的に使う起動設定のまま MCP サーバーを起動し、起動経路と子プロセスの隔離を確認する。Devin が起動する MCP サーバーとその子プロセスが、エージェントの exec と同等以上で、`~/.config/devin`・`~/.local/share/devin` の資格情報と T3 の接続用環境変数を隠す隔離の内側で動くことを確認する。`devin-impl` の外側の bwrap にいるだけでは確認にならない。環境変数の遮蔽は、検証環境の親プロセスに置いた無害な代替値がサーバーと子プロセスに渡らないこと、または通常環境と同じ起動経路で変数が明示的に除去される根拠で確かめる。親プロセスに変数が無いことだけでは確認にならない。確認できない場合は通常環境で有効にせず、試行もしない。
  2. 1 に合格してから、通常の Devin 環境で設定を有効にする。通常環境で最初に起動する前に、通常の起動経路と作業ディレクトリで実際に参照する設定を確定し、既存分を含む両サーバーの有効な定義が検証済みの設定と一致することを確認する。`~/.config/devin/mcp_config.json` を照合しただけでは、`XDG_CONFIG_HOME` などで別の設定が参照される場合に足りない。既存の同名項目を保持したまま、検証済みと違う設定で起動してはいけない。実際に参照する設定を確定できない、一致しない、または 1 の確認を欠く場合は通常環境の試行を止める。
- 受け入れ条件の 3 番目（Devin による試行）は、資格情報を持たない検証環境での登録・起動と隔離の確認、合格後のプロジェクト外の MCP 登録が未完了のため実施していません。

## 8. hatai の判断と残りの確認

初回報告時点（2026-12-11 00 時台 JST）では、次の 3 点が hatai の判断待ちでした。

1. Devin による試行をどう進めるか。
   - (a) Devin のユーザー層設定 `~/.config/devin/mcp_config.json` に hatai が手で登録して試す。レビュー担当には見えない見込みですが、T3 の外の設定です。
   - (b) T3 の環境設定に登録して試す。実装・レビューの全員に見え、3 系統のレビュー担当の設定に拒否の記述が要ります。#1089 の条件に反します。
   - (c) 試さずにこの記録で終える。受け入れ条件の 3 番目は未達のままです。
2. 試す場合、`mise.toml` の `rust.components` への `rust-analyzer` と `rust-src` の追加を試行に含めるか。含めない場合は診断ツール 2 個が誤情報を返す状態で使うことになります。
3. 試す場合の題材 Issue（Issue 本文の未決事項）。

その後、Issue #1121 に次の決定が記録されています。

1. 配り方は (a) の Devin のユーザー層設定で試すこと、`mise.toml` の `rust.components` への追加を試行に含めることが決まりました（[hatai の判断、2026-12-11 00:38 JST](https://github.com/hatai/Pelway/issues/1121#issuecomment-7591392045)）。`rust.components` の変更は [PR #1132](https://github.com/hatai/Pelway/pull/1132) として main に入りました。
2. 試行の題材は候補 A（`DecideRequest` の改名）に決まりました（[hatai 決定、2026-12-11 09:37 JST](https://github.com/hatai/Pelway/issues/1121#issuecomment-7605525008)）。
3. rust-analyzer-mcp と cratesio-mcp の登録は 1 回に統合することになり、手順は [Issue #1122 の統合手順書](https://github.com/hatai/Pelway/issues/1122#issuecomment-7607650040) に集約されました。この監査の条件に合わせ、統合手順書にも、資格情報を持たない検証環境で起動経路と子プロセスの隔離を確認し、合格してから通常の Devin 環境で設定を有効にして照会する順序を反映しています。

残っているのは、資格情報を持たない検証環境で最終的な起動設定のまま登録・起動し、MCP サーバーとその子プロセスが資格情報を読めず T3 の接続用環境変数も引き継がない隔離で動くことの確認です。環境変数の遮蔽は、親プロセスに置いた無害な代替値が渡らないこと、または通常環境と同じ起動経路で明示的に除去される根拠で確かめます。合格後は、通常環境で最初に起動する前に、通常の起動経路と作業ディレクトリで実際に参照する設定を確定し、既存分を含む両サーバーの有効な定義が検証済みの設定と一致することを確認します。その参照先がプロジェクト外の `~/.config/devin/mcp_config.json` のときはそこへ登録し、別の設定ルートを参照するときはこの手順では進めません。その後に確かめるのは、Devin のスレッドでツールが見えること、レビュー担当 3 系統それぞれのツール一覧に見えないことです。統合登録の手作業は、この順序の反映と再レビュー通過まで控えます。これらは hatai の手作業と別の試行の範囲なので、この PR には含めません。

## 9. 既定からの逸脱

- 保存先: skill `investigate-bug` の既定は `docs/worklogs/bugs/<slug>/report.md` です。この作業は不具合の調査ではなく道具の監査・計測なので、日付付きの worklog に置きました。承認する指示は Issue #1121 の hatai コメント「成果物は Issue への監査・計測レポート（文書として残る価値があれば Draft PR も可）」で、保存先の指定はありません。範囲はこの調査だけです。
- 道具の導入と起動: `docs/agents/investigate-bug-details.md` の「外部スキルの使い方の詳細」は道具の導入と MCP サーバーの起動をしないとしています。Issue #1121 の hatai コメント「隔離 worktree で計測・試行」により、調査対象の rust-analyzer-mcp と rust-analyzer・rust-src を `/tmp/opencode/i1121/` の下に置いて起動しました。共有の toolchain、T3 の設定、Devin の設定は変えていません。
- ブランチ: 調査スレッドの worktree に T3 が付けた `t3/investigate-issue-1121` をそのまま使います。

## 10. 使ったスキル

`investigate-bug`、`ja-text-communication`、`write-pull-request`（Draft PR の本文のため）。

## 11. 証拠の場所

計測に使ったファイルはすべて `/tmp/opencode/i1121/` の下にあります。再起動で消える可能性があります。

- `upstream/`: 監査対象のソース（`6b0e839`）。
- `harness.py`、`probe.py`: 計測の script。
- `results-cold.json`、`results-warm-nosrc.json`、`results-warm-src.json`、`results-cold-src.json`: 4 通りの実行の記録。
- `probe-A-default.json`、`probe-B-acp.json`、`probe-C-clippy.json`、`probe-D-clippy-D.json`: 2.5 の確認の記録。
- `mcp-*.stderr.log`、`probe-*.stderr.log`: MCP サーバーの stderr の記録。
- `deny.log`: cargo-deny の出力。
- `bin/ra/rust-analyzer`、`bin/rust-src/`: 取り出した rust-analyzer と rust-src。
