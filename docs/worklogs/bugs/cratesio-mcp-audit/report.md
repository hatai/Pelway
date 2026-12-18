# cratesio-mcp の監査と計測: 29 tool はすべて読み取り専用、計測で観測した外部通信は 5 host

調査の対象は Issue #1122（親 #1085 の「Rust エージェント向けツールの監査と試行」の cratesio-mcp）。joshrotenberg/cratesio-mcp v0.7.0 をコード監査し、隔離 worktree でビルドして計測した。採用の決定と本流への組み込みはしていない（決定は試行の数字を見て hatai が行う）。§6 で判断を仰いだ 3 点のうち Q2・Q3 は hatai の決定で済み、Q1 は 2026-12-15 の決定更新で、当初の問いに挙げた差と OSV の追加送信項目について確定した。redirect 先を制限しない挙動と caller の入力内容の確認は決定済みの範囲に含めず、運用上の注意として残る。試行用の binary（§1.10）と登録の手順書（§4）を用意した。Devin による試行は hatai の手作業のあとに行う。

## 結論

| 確認したこと | 結果 | 根拠 |
|---|---|---|
| MCP の tool に書き込み系があるか | なし。29 tool すべて `readOnlyHint=true` `destructiveHint=false` `idempotentHint=true`。tool から状態を変える経路は 0 | `tools/list` の実測 29/29。§1.1・§1.2 |
| crates.io・OSV へ送る情報 | crate 名・版のほかに、自由文の検索語（`search_crates`、256 文字まで）、`get_alternatives` が公開 metadata の keyword から組み立てる検索語、GitHub の username、keyword・category の slug も送る。OSV への tool の問い合わせに crate の版は含まれない。POST には crate 名と ecosystem が入り、`audit_dependencies` は OSV が返した advisory id を GET の path に送る。ページが続く場合は応答の page token も後続の POST の対応する query に入る | 記録プロキシで 553 要求を捕捉。§1.3・§1.4 |
| spec に名前のない通信先 | 3 つある。docs.rs、raw.githubusercontent.com、static.crates.io（crates.io の README 応答の redirect 先として観測）。初期 URL の host は固定だが、redirect 先は制限されていない（§1.3） | 同上 |
| 存在しない crate・版を弾けるか | 弾けた。架空の crate 名 20/20、架空の版 20/20 が `not found`。実在する crate 45/45、実在する版 20/20 が取得できた | §2.2 |
| レジストリとの一致 | `max_stable_version` が sparse index と 45/45 一致。版の一覧 45/45、yank の旗は 3 crate・392 版で不一致 0 | §2.3 |
| 脆弱性の通知（`audit_dependencies`・`get_crate_health`） | 判断に使えない。版を送らず名前だけで問い合わせるため、最新版の 22 crate 中 16 で「既知の脆弱性あり」と出る（同じ版を指定して OSV に直接聞くと 16 のうち 15 は 0 件、chrono は 1 件） | §1.7 |
| ドキュメントの tool（`get_doc_item` など） | 項目の path の解決が不完全。実在する `semver::Version::parse` が `not found` になる | §1.7 |
| T3 で実装担当（Devin）に配れるか | T3 の MCP の登録は環境または project 単位で、担当ごとの範囲は無い。Devin の実装担当だけに渡す候補は host 側の Devin の設定（`~/.config/devin/mcp_config.json`）だけ。実機では未検証 | §4 |
| 依存の既知の問題 | pinned な Cargo.lock の serde_json 1.0.149 に RustSec 3 件。yank 済みの pin-project-lite 0.2.16 を含む | §1.8 |
| 試行用 binary | hatai の決定どおり pinned な source から自前 build した。system の OpenSSL に link するので `LD_LIBRARY_PATH` も登録項目の `env` も要らない。sha256 は、この host では toolchain と system の gcc の組に対応して変わることが観測された（2026-12-11 は `caa769ac…`、gcc の更新後の 2026-12-12 は `b93a6f20…`） | §1.10 |

推奨（§5）: 限定つきで Devin による試行に進む価値はある。使うのは実在・版・yank・metadata・feature・依存の照会に限る。脆弱性の通知とドキュメントの tool は判断に使わない。§6 の Q2・Q3 は hatai の決定で済んだ。Q1 は 2026-12-15 の決定更新で、当初の問いに挙げた差と OSV の追加送信項目について確定した。redirect 先を制限しない挙動と caller の入力内容の確認は決定済みの範囲に含めず、運用上の注意として残る（§6）。

## 報告の読み取り

Issue #1122 は不具合ではなく道具の監査の依頼なので、skill `investigate-bug` の報告項目は次の内容で読んだ。不具合向けの項目には「該当なし」と、その理由を書く。

- 期待: cratesio-mcp を監査し、存在しない crate・版の幻覚の防止と依存の照会に使えるかを、外部通信の範囲を含めて確認する。受け入れ条件は Issue #1122 本文の 4 つ（コード監査レポート、T3 で Devin に配れるかの確認、試行記録、採用可否の推奨）。
- 実際: この報告がコード監査レポートと計測。「T3 で Devin に配れるか」は静的に読めた範囲まで（§4）。「試行記録」は調査スレッドによる脚本つきの照会の例まで（§3。Devin による試行は未実施）。推奨は §5。
- 対象: joshrotenberg/cratesio-mcp v0.7.0、crates.io の公開 crate `cratesio-mcp` 0.7.0。照会の相手には Pelway の外部の直接依存 45 crate と Pelway の実 bump を使った。
- 場所: 隔離 worktree `t3-96b7ad54-eead242928ec4f25`（origin/main `9a50ed27f` から）と `/tmp/opencode/i1122/`。サーバーは stdio transport で起動し、外向きの通信はすべて同じ host の記録プロキシを通した。
- 版: commit `025b7bdf58398845b09ad6774fedf2bccc63f9bb`（tag v0.7.0。2026-12-10 JST 時点の main の head でもある）。crates.io の `.crate`（sha256 `20a6df3e…`、index の cksum と一致）の `src/`・`Cargo.lock`・`tests/`・`Cargo.toml.orig` はこの commit と同じだった。
- 時刻: 2026-12-10 23:30 頃から翌 01:30 頃まで（JST）。計測は 23:57 から 00:47 まで。
- 頻度: 該当なし（不具合の報告ではない）。計測は各 1 回。
- 回帰か / 最後に動いた版: 該当なし。
- 重さ: 該当なし（不具合ではない）。
- 症状: 該当なし（不具合の報告ではない）。監査で見つかった tool の制限は §1.7、採用時の限定は §5 に書く。
- 修正済みか: 該当なし（Pelway 側で修正する不具合ではない）。upstream の制限はこの PR では直していない。
- 根本原因: 該当なし（不具合ではない）。脆弱性の通知とドキュメントの path の制限について、コード上の仕組みは §1.7 に書く。
- 修正案: 該当なし（不具合の修正ではない）。採用時の限定と、登録前に必要な隔離確認は §5・§7 に書く。

## 1. コード監査

行番号は cratesio-mcp の commit `025b7bdf` のもの。

### 1.1 公開されるもの

`initialize`・`tools/list`・`prompts/list`・`resources/templates/list` の実測: tool 29、prompt 6、resource template 3（`crates://{name}/info`、`crates://{name}/readme`、`crates://{name}/docs`）、静的な resource 0。サーバーは `cratesio-mcp` 0.7.0。

| tool（必須の引数） | 通信先 | 1 回の要求 | 所要 |
|---|---|---|---|
| `search_crates`（query） | crates.io | 1 | 2.10 s |
| `get_crate_info`（name） | crates.io | 1 | 1.42 s |
| `get_crate_versions`（name） | crates.io | 1 | 1.25 s |
| `get_crate_version`（name, version） | crates.io | 1 | 0.76 s |
| `get_crate_features`（name） | crates.io | 1 | 1.08 s |
| `get_dependencies`（name） | crates.io | 2 | 1.61 s |
| `get_reverse_dependencies`（name） | crates.io | 1 | 1.12 s |
| `get_downloads`（name） | crates.io | 1 | 0.35 s |
| `get_version_downloads`（name） | crates.io | 1 | 0.98 s |
| `get_crate_authors`（name） | crates.io | 1 | 0.85 s |
| `get_owners`（name） | crates.io | 1 | 1.41 s |
| `get_user`（username） | crates.io | 1 | 0.60 s |
| `get_user_stats`（username） | crates.io | 2 | 2.20 s |
| `get_summary`（なし） | crates.io | 1 | 0.91 s |
| `get_categories`（なし） | crates.io | 1 | 0.89 s |
| `get_category`（slug） | crates.io | 1 | 1.42 s |
| `get_keywords`（なし） | crates.io | 1 | 0.61 s |
| `get_keyword`（id） | crates.io | 1 | 0.97 s |
| `compare_crates`（crates） | crates.io | 8（2 crate） | 8.44 s |
| `get_dependency_tree`（name） | crates.io | 22（深さ 2） | 21.62 s |
| `get_alternatives`（name） | crates.io | 5 | 4.56 s |
| `get_release_timeline`（name） | crates.io | 1 | 0.47 s |
| `get_crate_readme`（name） | crates.io → static.crates.io | 3 | 1.89 s |
| `get_crate_changelog`（name） | crates.io → raw.githubusercontent.com | 10（tokio） | 3.66 s |
| `audit_dependencies`（name） | crates.io、api.osv.dev | 3 | 3.63 s |
| `get_crate_health`（name） | crates.io、api.osv.dev | 5 | 4.45 s |
| `get_crate_docs`（name） | docs.rs | 1 | 0.79 s |
| `get_doc_item`（name, item_path） | docs.rs | 0（2 番目以降） | 0.00 s |
| `search_docs`（name, query） | docs.rs | 0（2 番目以降） | 0.00 s |

29 tool と resource 3 件をそれぞれ 1 回呼び、`isError` は 0 件。所要は 1 回ずつの測定で、crates.io への要求間隔の既定値 1000 ms（`--rate-limit-ms`）に支配される。`search_docs` の `query` は手元の rustdoc JSON に対する照合で、外には送らない。この表の要求数と所要は、tool に渡した引数の全組が残っていないため、計測時の記録であって、この報告だけから同じ値を再計算できる集計ではない（「再現できる数字の範囲」）。

### 1.2 書き込み系の有無

- tool の定義は `src/main.rs:280-308`（29 件）。注釈は全 tool が `src/tools/annotations.rs:25-32` の `read_only_open_world()` を使う。
- 状態を変える API は client library にだけある。`src/client/*.rs` の公開メソッド 62 個のうち 22 個（`publish`、`yank_version`、`add_owners`、`create_token`、`delete_crate` など）が状態を変える。tools・resources・prompts から呼ぶ client メソッドは 22 個（+ docs.rs の `fetch_rustdoc`）で、この 22 個との交わりは空集合（検索で確認）。
- 認証も無効。token を渡す `with_auth` の呼び出し元は、`src/client/tests.rs` を除いた `src/` には定義（`src/client/mod.rs:277`）だけで、`AppState::new` は `auth: None` の client を作る（`src/state.rs:60-66`、`src/client/mod.rs:226`）。token を読む環境変数は無い。実測でも `Authorization`・`Cookie` を送った要求は 0/553。
- tool を個別に無効にする option は無い。CLI の引数は transport・rate limit・cache・timeout だけで（`src/main.rs:50-210`）、`--minimal` は prompt・resource・completion を出さない（`src/main.rs:106-110`）。無効にすべき書き込み系の tool が無いので、読み取り専用に「切る」必要は無い。
- 書き込む可能性がほかに 2 つあるが、どちらも MCP 経由では届かない。
  - `plugin install/update/uninstall/status` は `claude mcp add` と `codex mcp add`（と remove・get）を起動する（`src/plugin.rs:857-893`）。対象は Claude Code と Codex の 2 つだけ（`src/plugin.rs:101-103`）で、Devin は無い。
  - サーバーの自前コードには明示的な file への書き込みは見つからなかった。cache はすべて memory 上（`src/deps_cache.rs:32`、`src/docs/cache.rs:23`）。この文は §4 と同じ検索範囲の結果で、依存を含めた実行時の file access の結論ではない。
- README の「~46 endpoints … full read and write coverage」（README.md:13、306-307）は client library の説明で、MCP の tool については書いていない。README の tool 一覧（29 件）は実測と一致した。

### 1.3 外部通信（静的）

初期 URL の host はコードに固定で、環境変数や引数では変えられない。ただし cratesio-mcp は reqwest の redirect 既定を変えていない。crates.io・OSV・docs.rs の client はいずれも `reqwest::Client::builder()` に redirect policy を渡さない（`src/client/mod.rs:214-217`、`src/client/osv.rs:178-181`、`src/client/docsrs.rs:130-133`）。reqwest 0.12.28 の既定は redirect を 10 hop まで追う（`reqwest/src/redirect.rs:3-4`、`:160-164`）。したがって応答が別 host へ redirect した場合、cratesio-mcp はその host への接続を拒否しない。ここでは初期 URL と、計測で観測した redirect 先を分ける。

| 宛先 | 送るもの | 根拠 |
|---|---|---|
| `https://crates.io/api/v1` | GET のみ。crate 名（先頭が ASCII 英字、英数字と `-` `_`、64 文字まで）、正確な semver の版、page・sort、検索語 `q`（256 文字まで。`search_crates` では caller の自由文、`get_alternatives` では公開 metadata の keyword から組み立てた語）、`ids[]`（crate 名の一括照会）、username、slug | `src/client/mod.rs:204`、`src/client/crates.rs:22-33`、`src/client/validate.rs:21`、`:86-122`、`:146-156` |
| `https://static.crates.io`（観測した redirect 先） | 要求は README 取得の GET。crates.io の `/crates/{name}/{version}/readme` への GET が 302 で向ける先へ、client は応答の `Location` に従って GET を出す。送信するのは redirect 先 URL の host・path・query と通常の header で、今回の記録では redirect 元を指す `Referer` もあった。README 本体は応答で受け取るもので、送信項目ではない。redirect 先 URL の詳細な path・query は生ログが失われたため未確認。固定の初期 URL ではなく、redirect 先が変われば client はその先へも接続しうる | 実測（§1.4）、`src/client/versions.rs:71-76`、`src/client/mod.rs:214-217` |
| `https://api.osv.dev/v1` | `POST /v1/query` は top-level に `{"package":{"name":<crate 名>,"ecosystem":"crates.io"}}` を持ち、`POST /v1/querybatch` は `queries` の各要素に同じ `package` を持つ。tool が呼ぶ問い合わせでは `version` はどちらでも常に省略される。`querybatch` の応答に `next_page_token` があると、後続の POST の対応する query にはその token も入る。`audit_dependencies` は応答にあった advisory id を `GET /v1/vulns/{id}` の path に入れて詳細を取る | `src/client/osv.rs:169`、`:219-230`、`:243-315`、`:317-323`、`src/tools/audit.rs:165-184` |
| `https://docs.rs` | GET `/crate/{name}/{version}/json.gz`。版は `latest` か正確な semver | `src/client/docsrs.rs:121`、`:156-164` |
| `https://raw.githubusercontent.com` | GET `/{owner}/{repo}/HEAD/[{crate 名}/]{changelog の file 名}`。owner・repo は crates.io の crate metadata の `repository` から取り、file 名は 8 通りの固定値 | `src/client/mod.rs:221`、`src/client/changelog.rs:116-125`、`:159`、`:204-221` |

client library には版を指定する `query_package(name, version)` もある（`src/client/osv.rs:199-216`）が、v0.7.0 の MCP tool からは呼ばれない。tool が使うのは、`get_crate_health` の版を持たない `query_package_any`（`src/tools/health_check.rs:103`）と、`audit_dependencies` の `query_packages_any`（`src/tools/audit.rs:171`）だけである。つまり版を送る能力は client library には残るが、この MCP server の tool 経路では POST に crate の版は載らない。

要求 header は `User-Agent`（`cratesio-mcp (https://github.com/joshrotenberg/cratesio-mcp)`、`src/state.rs:60`）と `Accept`、`Accept-Encoding`、`Host` だけだった（POST には `Content-Type`・`Content-Length`、static.crates.io には redirect 元の `Referer` もある）。

ADR-0008（製品の LLM 推論の国内完結）が対象とする製品データは、この tool が自動に送る項目には含まれない。ただし tool の引数は agent が書いたものがそのまま送られる。`search_crates` の `query` は自由文で、上流の検証は 256 文字までという長さだけで、内容が公開情報かどうかは見ない（`src/client/validate.rs:150-156`）。code の断片や未公開の crate 名を貼ればそれも crates.io へ送られる。

### 1.4 外部通信（動的）

server の外向きをすべて記録プロキシを通して、10 回の実行（発見、全 tool、幻覚の検出、入力検証、脚本、etc.）を捕捉した。

- CONNECT 48、要求 553、計測で観測した host は 5 つ: crates.io GET 420、api.osv.dev POST 30・GET 76、docs.rs GET 11、raw.githubusercontent.com GET 9、static.crates.io GET 7。これは実行時の制限ではなく、今回の応答・入力で観測した範囲である（redirect の扱いは §1.3）。
- `Authorization`・`Cookie` を送った要求は 0。要求の body は api.osv.dev の `POST /v1/query`（23）と `POST /v1/querybatch`（7）だけで、30 件のうち `"version"` を含むものは 0。GET 76 件はすべて、OSV が返した advisory id を path に入れる `GET /v1/vulns/{id}` だった。page token はコード上の条件つきの送信項目だが、今回の記録では POST body に現れなかった。確かめた範囲では、OSV へ送ったのは crate 名・ecosystem・advisory id だけで、crate の版と page token は送っていない。
- crates.io への path の形: `/api/v1/crates/{name}` 182、`/api/v1/crates/{name}/{version}` 141、`/api/v1/crates/{name}/{version}/dependencies` 68、`/api/v1/crates?q=…` 8、`/api/v1/crates?ids[]…` 2 など。この `q` 付き 8 件は path の集計で、tool 別の内訳ではない。`search_crates` は 1 回の呼び出しで 1 つの `q` を送る（`src/tools/search.rs:54-65`）。一方 `get_alternatives` も、公開 metadata の keyword から組み立てた語を同じ `/api/v1/crates?q=…` に送る（`src/tools/alternatives.rs:63-99`、`src/client/crates.rs:21-33`）。そのため path の件数だけでは 2 つの tool を区別できない。この 8 件は §1.4 の 10 回の実行をまとめた集計で、どの語をどの実行で何回送ったか、および toolchain を揃えた再計測（§1.10）との対応は、生ログが失われたため未確認である。「再現手順」には `search_crates` に送ったと記録された語が 9 種類あるが、それぞれが 553 件の集計のどの実行に入り、8 件のどれに対応するかも未確認である。8 件と 9 種類は同じ分母の数として扱わない。
- 発見（`initialize`・`tools/list`・`prompts/list`・`resources/templates/list`）の間の外向きは 0 件。

### 1.5 入力検証

`validate.rs` が crate 名・版・path 区切りを検証してから要求を出す（`src/client/validate.rs:86-186`）。実測では不正な入力 43 件（`../../../etc/passwd`、`~/.ssh/id_rsa`、`BEGIN RSA PRIVATE KEY` などの 11 種を 3 tool に送った 33 件と、長すぎる検索語、空の名前、`^1`、`latest` など 10 件）がすべて `isError` で、33 件の path 走査は要求を 1 件も出さなかった。43 件の完全な入力と tool ごとの割り当ては残っていないため、43/43 は計測時の記録であって再現できる集計ではない。docs.rs の維持者が cratesio-mcp の User-Agent での走査を upstream Issue #203（2026-12-03）で報告し、同じ日に検証を足した修正 (#204) が v0.7.0 に含まれている。

### 1.6 HTTP transport と hosted instance

`--transport http` は認証が無く、Origin の検証も無効（`src/main.rs:682-699`）。loopback で試すと、証明なしの `initialize`・`tools/list`・`tools/call` と、外部の `Origin` と無効な `Authorization` を付けた `tools/list` が 200 を返した。既定の bind は `127.0.0.1:3000`（`src/main.rs:89-95`）。README が案内する hosted instance（`https://cratesio-mcp.fly.dev/`）は公開された HTTP transport で、認証についての記載は README に無い。問い合わせは運用者から見える。今回は呼んでいない。upstream の open な Issue 2 件（#162・#163）はこの運用に関するもの。採用するなら local の stdio だけに限る。

### 1.7 結果の正しさに関する所見

- 脆弱性の通知は版を見ない。`audit_dependencies` は crate と依存の名前だけを OSV に送る（`src/tools/audit.rs:165-184`）、`get_crate_health` も名前だけで聞く（`src/tools/health_check.rs:101-107`、`:196-205`）。最新版について tool が「Known vulnerabilities: N」と出した数と、同じ版を指定して OSV に直接聞いた数を比べると、22 crate 中 16 で食い違い、hyper は 14 対 0、rustls は 14 対 0、tokio は 13 対 0 だった（§2.5）。
- ドキュメントの tool は path の解決が不完全（`src/docs/format.rs:220-249`）。module だけをたどり、impl の中の関数や再輸出はたどれない。実在する `semver::Version::parse` と `serde_json::from_str` は `not found` になり、`semver` の `parse` は 3 つの異なる関数が同じ報告 path `parse` になる（§2.6）。
- 出力が大きい。`get_crate_info` は `structuredContent` に版の一覧を載せるので、tokio で 191,746 文字（人の読む `content` は 431 文字）。`get_crate_changelog`（tokio）は `content` が 195,327 文字に達した。§2.1。
- 検索は実在を保証しない。`search_crates` は `isError` を返さず、架空の `serde-validated` に対して別の crate `serde-validate` を含む 3 件を返した（§2.2）。

### 1.8 依存とサプライチェイン

- Cargo.lock は 315 package（314 は crates.io の index だけ。git 依存は無い）。この host では 207 crate を compile した（build script を持つ crate が 21、proc-macro crate が 14）。
- `cargo deny` 0.20.2（cratesio-mcp 自身の `deny.toml`、2026-12-11 JST 実行）: advisories FAILED、bans・licenses・sources は ok。脆弱性 3 件はすべて serde_json 1.0.149（RUSTSEC-2026-0649、-0650、-0659。修正は 1.0.157 以上と 1.0.156 以上）。yank 済みの pin-project-lite 0.2.16 を 1 件含む。Pelway の lock は serde_json 1.0.157 と pin-project-lite 0.2.19。
- license は MIT OR Apache-2.0。maintainer は実質 1 人（contributions 124 と 1）。
- release の binary は upstream の GitHub Actions（cargo-dist 0.30.4）が作る。`.github/workflows/release.yml` に build の attestation は見つからなかった。

### 1.9 この host での build

pinned な source を `cargo build --release --locked` で build すると 58.70 s（wall clock 64.65 s、最大 RSS 約 1.3 GB）、binary は 19,245,712 byte。Cargo.lock は変わらなかった（sha256 `093f90a9…`）。ただし、この binary は linuxbrew の OpenSSL 4 に動的 link し（`libssl.so.4`・`libcrypto.so.4`）、`LD_LIBRARY_PATH=/home/linuxbrew/.linuxbrew/lib` を付けないと起動しない（`error while loading shared libraries: libssl.so.4`）。upstream の release binary（x86_64-unknown-linux-gnu、`libssl.so.3` を要求）は何も付けずに起動し、tool の一覧・注釈・入力 schema は自前の build と同じだった（29/29）。

この binary を build したのは rustc 1.94.1（rustup の stable）と linuxbrew の OpenSSL 4.1.1 で、Pelway の toolchain 1.99.1 ではなかった（build を `mise.toml` の効かない場所で行ったため）。§2 の計測はこの binary で行った。

### 1.10 試行用 binary（pinned な source からの自前 build）

hatai の決定（[Issue #1122 の決定コメント](https://github.com/hatai/Pelway/issues/1122#issuecomment-7605524570)）は upstream の release binary ではなく pinned な source の自前 build だったので、§1.9 の 2 つの問題（`LD_LIBRARY_PATH` が要ること、toolchain が Pelway と違うこと）を解消した binary を作った。登録の手順は [Issue #1122 の統合手順書](https://github.com/hatai/Pelway/issues/1122#issuecomment-7607650040) に置いた。

```bash
OPENSSL_LIB_DIR=/usr/lib/x86_64-linux-gnu OPENSSL_INCLUDE_DIR=/usr/include \
  cargo +1.99.1-x86_64-unknown-linux-gnu build --release --locked
```

| 項目 | 値 |
|---|---|
| source | commit `025b7bdf`（§「報告の読み取り」の版と同じ）。`Cargo.lock` の sha256 は `093f90a9…` のまま |
| toolchain | rustc 1.99.1 (58cf8f9c3 2026-10-13) と cargo 1.99.1。rustc は binary の `.comment` section、cargo は `--version` で確認 |
| OpenSSL | system の 3.0.13（`libssl-dev`）。`OPENSSL_LIB_DIR` と `OPENSSL_INCLUDE_DIR` で指定。付けないと linuxbrew の OpenSSL が選ばれて §1.9 の binary になる |
| 所要 | 50.51 s（wall clock 57.80 s、最大 RSS 約 1.3 GB、207 crate） |
| 成果物 | 20,231,792 byte。sha256 は 2026-12-11 の build が `caa769ac8fb1c3c6a7a3fc43f1fda8e7370cd5fbeab899965a40e9d7dd2ffff4`、2026-12-12 の再 build が `b93a6f20ab0e1c6397efcc26fb654a98734e8c02217e9c9f29aee811ecee63c6`（同じ byte 数。理由は「再現性」の項） |
| 動的 link | `libssl.so.3`・`libcrypto.so.3`・`libgcc_s.so.1`・`libm.so.6`・`libc.so.6`（`readelf -d`）。既定の検索 path にあるので `LD_LIBRARY_PATH` は要らない |
| 起動 | `env -i <binary> --version` が `cratesio-mcp 0.7.0` を出す（終了コード 0） |
| 本物への照会 | 環境変数を `HOME` と `PATH` だけにして（proxy・`SSL_CERT_FILE` なし）`get_crate_version serde 1.0.230` が成功 |

- 再現性: この host では、sha256 が toolchain と system の gcc（依存 crate の C の部分と binary の `.comment` section）の組に対応して変わることが観測された。2026-12-11 は同じ手順を 3 回（置き場所と `target/` を変える）行い、3 回とも `caa769ac…` だった（片方は GitHub の archive を `curl` で取る、統合手順書どおりの形）。2026-12-12 の machine の再起動時に gcc-13 が `13.3.0-6ubuntu2~24.04.1` から `13.3.0-6ubuntu2~24.04.2` に更新され（`/var/log/dpkg.log`）、同じ手順の 2 回の build は 2 回とも `b93a6f20…` になった。source・`Cargo.lock`・rustc・OpenSSL は同じ。確認したのはこの machine だけ。ほかの machine では未確認。
- 2026-12-12 の再 build では、起動（`env -i`）と `get_crate_version serde 1.0.230` の照会（環境変数は `HOME` と `PATH` だけ）だけを確認した。下の「計測のやり直し」は 2026-12-11 の binary で行った。
- 計測のやり直し: この binary で §2 の主な計測をやり直した。件数は同じだった（架空の crate 名 20/20、架空の版 20/20、実在 45/45・20/20、`max_stable_version` の一致 45/45、yank の旗の不一致 0、入力検証 43/43、脆弱性の通知の食い違い 16/22）。`get_crate_info` の遅延は最小 0.30 s・中央値 0.99 s・p95 1.43 s・最大 1.52 s。計測で観測した host は同じ 5 つで、記録プロキシの error は 0 件。版の一覧や yank の件数の一部は registry が進んだ分だけ前回と違う（例: chrono が 96 版）。
- 留保: lock は監査したまま使う（serde_json 1.0.149 の RustSec 3 件は残る。§1.8）。`cargo update -p serde_json` はしていない。

## 2. 計測

実行は 2026-12-10 23:57 から 2026-12-11 00:47 まで（JST）。server は自前の build（§1.9）を使った。

### 2.1 起動と固定 cost

| 項目 | 値 |
|---|---|
| `initialize` | 0.010 s（release binary は 0.016 s） |
| `tools/list` | 0.002 s |
| RSS（発見のあと） | 22.3 MB（全 tool を 1 回ずつ呼んだあと 27.8 MB、脚本のあと 32.7 MB） |
| `tools/list` の JSON | 56,059 文字（29 tool。中央値 1,714、最大 3,896。`outputSchema` が 32,621 文字） |
| `initialize` の JSON | 2,863 文字（`instructions` 2,326 文字） |
| `prompts/list` / `resources/templates/list` | 2,033 / 593 文字（`--minimal` では 99 / 111 文字） |
| `get_crate_info` の遅延（45 crate） | 最小 0.37 s、中央値 1.01 s、p95 1.42 s、最大 1.55 s |
| `get_crate_info` の `structuredContent` | 最小 3.6K、中央値 21K、p95 132K、最大 192K 文字（45 crate の合計 1.80M 文字）。`content` は中央値 400 文字 |

client が `structuredContent` を model に渡すかどうかは client 次第で、Devin では未検証。

### 2.2 存在しない crate・版

sparse index に無いことを確かめてから使った。架空の crate 名 20 件に対する `get_crate_info` は 20/20 が `Tool error: Crates.io API error: not found: /crates/<name>`。`get_crate_version` も 20/20。先頭の 5 件に対する `audit_dependencies`・`get_crate_health`・`get_crate_versions`・`get_crate_docs`・`get_dependency_tree` は 25/25 が `isError` で、それぞれ要求は 1 件だけ（閉じる側に倒れる）。実在する crate（Pelway の直接依存 45）は 45/45 が取得できた。

架空の版（最新版の patch を 1 つ上げたもの、20 件）に対する `get_crate_version` は 20/20 が `not found`。`get_dependencies`・`get_crate_readme`・`audit_dependencies` も 5/5 ずつ `isError`。Pelway の lock の実在する版 20 件は 20/20 が取得でき、`num` は要求した版と一致し、yank は 0 件だった。MSRV（`rust_version`）は 18/20、license は 20/20 で得られた。

### 2.3 レジストリとの一致

crates.io API（tool 経由）と sparse index（直接取得）を Pelway の直接依存 45 crate で比べた。`max_stable_version` と index の最新の非 yank・非 pre-release は 45/45 一致。`max_version` も 45/45。版の一覧の長さは 45/45 一致。yank の旗は chrono（95 版、22 件 yank）、tokio（201 版、6 件）、rand（96 版、2 件）の 392 版で不一致 0 だった。392 版の完全な版一覧はここに残っていないため、版の一覧の長さと yank の旗の件数は計測時の記録であって再現できる集計ではない。この時点で API が index に遅れる例は無かった。

### 2.4 外向きの集計

§1.4 のとおり。tool 別の要求数は §1.1 の表。

### 2.5 脆弱性の通知の誤検出

Pelway の lock にある 22 crate について、`get_crate_health` が「Known vulnerabilities: N」と出した N と、最新版を指定して OSV `/v1/query` に直接聞いた件数を比べた。22 crate と版の完全な一覧は残っていないため、この比較の 16/22 は計測時の記録であって再現できる集計ではない。

| crate（最新版） | tool の N | 版を指定した OSV |
|---|---|---|
| hyper（1.13.1） | 14 | 0 |
| rustls（0.23.48） | 14 | 0 |
| tokio（1.54.1） | 13 | 0 |
| h2（0.4.21） | 7 | 0 |
| time（0.3.55） | 4 | 0 |
| ring（0.17.14） | 3 | 0 |
| chrono（0.4.45） | 2 | 1（RUSTSEC-2026-0543、unmaintained） |
| tempfile・getrandom・libc・reqwest・zeroize・x509-cert | 0 | 0 |

22 crate のうち 16 で tool の数が版を指定した結果と違った。Pelway の lock に無い crate 6 件（proptest、insta、compact_str、secrecy、tracing-appender、test-log）でも、`audit_dependencies` は 4・4・53・0・13・2 件の finding を出し、crate 自身の最新版を指定した OSV は 6 件とも 0 だった。この 6 件は `audit_dependencies` が crate 本体と依存を数える参考例で、22 crate の最新版だけを比べた集計とは分母が違う。Pelway が既に持つ `mise run deny-check`（版を見る）を置き換えるものではない。

### 2.6 ドキュメントの tool の path

| crate | path | 結果 |
|---|---|---|
| semver | `Version` | 取得可（2,504 文字） |
| semver | `Version::parse` | `Item not found` |
| semver | `parse` | 取得可（904 文字。`search_docs` の 3 件は同じ path を報じる） |
| serde_json | `from_str`、`de::from_str`、`serde_json::de::from_str` | 取得可 |
| serde_json | `serde_json::from_str`、`Value::from_str` | `Item not found` |

## 3. 試行記録（調査スレッドによる脚本つきの照会）

Devin による試行ではない。調査スレッドが stdio の client から tool を呼び、依存の更新・追加の場面で必要な照会を脚本として実行した。返事はすべて 2026-12-11 JST の registry の実データ。脚本の完全な入力と実行順は残っていないため、往復数と所要は計測時の記録であって再現できる集計ではない。

- 更新（U1）: Pelway の実 bump（`478126896`、`07dea6018`）の対象 5 件（agent-client-protocol 5.6.1、croner 5.0.1、rmcp 3.12.0、sha2 0.11.3、serde 1.0.230）を `get_crate_version` と `get_crate_info` で確かめた。5/5 が実在し yank は 0。公開日・MSRV・license が 1 回で取れた。bump の時点からさらに新しい版があるのは 2/5（agent-client-protocol は 5.8.0、rmcp は 3.13.0）。往復は tool 10 回、外向き 10 要求、合計 9.5 s。
- yank（U2）: §2.3。
- 追加（A1）: Pelway の lock に無い crate 6 件について、実在 6/6、最新版が index と一致 6/6、MSRV（1.60 から 1.88）、license、必須の依存の数（1 から 7）が得られた。tool 24 回、外向き 118 要求、合計 57.3 s。
- 推定を潰した例（H）:
  - crate 名 `rmcp-client` は存在しない（`not found`）。`search_crates` の上位は `rmcp`、`rmcp-macros`、`agent-client-protocol`。往復 2 回。
  - `tokio 1.54.2` は存在しない。最新は 1.54.1。往復 2 回。
  - tokio に feature `async-io` は無い（`full`、`rt-multi-thread`、`macros`、`fs`、`signal`、`io-std` はある）。往復 1 回。
  - `semver::Version::parse` は実在するのに `not found`（§2.6。tool の側の誤り）。
  - rand は lock に 0.8.8 と 0.10.4 があり、registry の最新は 0.10.5。`get_crate_info` は最新だけを出すので、major ごとの最新は `get_crate_versions` で見る。往復 2 回。
- 調査スレッド自身の記憶による推定（J、Devin ではない）: 先に記憶を書き下ろしてから確かめた。最新版の推定は 8/8 が古かった（anyhow 1.0.98 は実在するが最新は 1.0.105、reqwest 0.12.19 に対して 0.13.5、hyper 1.6.0 に対して 1.13.1 など）。crate 名の存在は 4/4 正しかった。feature は reqwest の `rustls-tls` が最新の 0.13.5 には無く 0.12.19 にはあった（major をまたぐ改名）。tool 25 回、外向き 28 要求、合計 30.4 s。

副産物: Pelway の直接依存 45 crate のうち 13 crate は、registry の最新版が lock に無い（agent-client-protocol 5.6.1 に対して 5.8.0、http 1.5.0 に対して 1.6.0、rmcp 3.12.0 に対して 3.13.0、slint 1.18.1 に対して 1.19.1、rand 0.10.4 に対して 0.10.5 など）。この報告の対象外なので触れない。

## 4. T3 で実装担当（Devin）に配れるか

実機では確かめていない。読み取りだけで分かったことは次のとおり。

- T3 自身の MCP の登録（`t3_mcp_servers_read`・`t3_mcp_server_update`）の範囲は環境または `projectId` で、provider instance（担当）ごとの指定は無い。この環境の登録は 0 件だった。tool の定義上は Pelway の project に登録すると reviewer（`codex_review`・`devin_review`・`claude_review`）を含む全 thread に渡る（実機では未検証）。Devin の reviewer で外部 MCP として残ってよいのは、T3 の `t3-code` と「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーだけである（[表](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/docs/dev-environment.md#L466-L474)、[運用に入る条件](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/docs/dev-environment.md#L682-L690)）。cratesio-mcp はその表に無い。したがって hatai が表に追加しない限り、T3 の project 単位の登録は Devin の reviewer の運用条件に反する。Codex・Claude の reviewer でも、外部 MCP とウェブ検索を外す確認条件（[Codex](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/docs/dev-environment.md#L476-L542)、[Claude](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/docs/dev-environment.md#L544-L580)）に反する。よってこの経路は #1089 を悪化させる。
- Devin CLI は `XDG_CONFIG_HOME`（なければ `~/.config`）からユーザー設定の場所を決め、`--config` は `config.json` だけを差し替える（[`docs/dev-environment.md` L653](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/docs/dev-environment.md#L653)）。実装担当の `devin-impl`（`scripts/agent-sandbox/devin-impl:6-7`）は wrap mode で動き、wrap mode では `~/.config/devin` と `~/.local/share/devin` は mask しない（`scripts/agent-sandbox/sandbox-shell:161-164`）。よって host の `~/.config/devin/mcp_config.json` に登録すれば実装担当の Devin から見える可能性が高い。reviewer の `devin_review` は専用の root（`~/.config/devin-review-root/`）で動き、`devin` と `devin-review-root` は link しない（[`docs/dev-environment.md` L644](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/docs/dev-environment.md#L644)）ので、渡らない可能性が高い。
- 形は `{"mcpServers": {"<名前>": {"command": "<絶対 path>", "args": [...]}}}`（`~/.config/devin-review-root/devin/mcp_config.json` の key と型だけを読んで確認。value は読んでいない）。
- repository 側の `.devin/mcp_config.json`（project 層）でも渡せる可能性があるが、reviewer も PR の checkout の `.devin/` を読みうる（[`docs/dev-environment.md` L611](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/docs/dev-environment.md#L611)）。`.devin/` を変える PR はレビューを委託できない（[`implement-issue` L256](https://github.com/hatai/Pelway/blob/9e24bb907788e6091c2bebaab954fc865a87f79f/.agents/skills/implement-issue/SKILL.md#L256)）。実装担当だけに限るには向かない。
- binary は Devin から見える絶対 path に置く。stdio の MCP server は Devin の wrap namespace の中で動く。そこでは `~/.config/devin` と `~/.local/share/devin` が読めるので、MCP server には file を読まないことが要る。cratesio-mcp の server 部分（tools・resources・prompts・state・cache・client・docs・middleware）の自前コードには、明示的な file の読み書きと process の起動が無い（`std::fs`・`File`・`std::process`・`env::var` を検索して、test の 1 件だけが当たった）。ただしこの結論はその検索範囲に限る。依存を含めた実行時のファイルアクセスまでは確認していない。固定された TLS 実装は CA の file・directory を読み（rust-native-tls v0.2.18 の `src/imp/openssl.rs:286-299`）、この報告の計測でも `SSL_CERT_FILE` を使った（「再現手順」）。したがって server process 全体が file を読まないことや、資格情報が見えないことは、この検索では確認できていない。通常環境への登録と Devin による試行は、統合手順書 §2.3 の検証環境での隔離確認（資格情報 path と T3 の接続用環境変数の遮蔽、子プロセスへの継承）に合格することが前提になる。`plugin` の subcommand（`src/plugin.rs`）は例外で、`claude`・`codex` を起動するが MCP 経由では呼べない（§1.2）。

host の設定（`~/.config/devin/mcp_config.json`）は sandbox の外なので、この調査では触っていない。

hatai の決定（Q3）を受けて、この経路で登録する手順書を [Issue #1122 のコメント](https://github.com/hatai/Pelway/issues/1122#issuecomment-7607650040) に出した（Issue #1121 の rust-analyzer-mcp と 2 サーバー分を 1 回で登録する）。cratesio-mcp の登録項目は `command`、`args`（`--transport stdio --minimal`）、`disabledTools`（判断に使わない 5 tool）で、`env` は無し。追記の script は一時ディレクトリで 11 通りの場合で試した。この前提は hatai の試行に進む判断を変えるものではなく、登録作業の安全条件である。統合手順書 §2.3 の隔離確認に合格するまでは、通常環境への登録と Devin による試行をしない。

なお、統合手順書 §6 には、この報告の限定を省いている文が 2 つある。

- 「cratesio-mcp の server 部分には file の読み書きと process の起動がありません」という文は、この報告の限定を省いている。現在の報告の結論は、自前コードの検索範囲で明示的な file の読み書きと process の起動が見つからなかったことに限る。依存と起動経路を含めた server process 全体の実測は未検証なので、手順書の実行でも §2.3 の隔離確認を前提とする。
- 「cratesio-mcp は crates.io・api.osv.dev・docs.rs・raw.githubusercontent.com・static.crates.io へ読み取りに出ます」という文は、5 host を通信先の一覧として書いている。この報告では 5 host は今回の計測で観測した範囲で、実行時の制限ではない（§1.3・§1.4）。redirect 先は制限されていない。

## 5. 採用可否の推奨

判断は hatai。数字を見た限りの推奨は次のとおり。

- 進める価値はある（限定つき）。実在・版・yank・metadata（MSRV・license・公開日）・feature・依存の一覧の照会は、sparse index との一致が 45/45・392 版で不一致 0 で、架空の crate 名・版を 20/20・20/20 で弾く。記憶による最新版の推定が 8/8 古かったのに対して、1 往復 1〜2 s で正しい版が取れる。
- 限定: `audit_dependencies` と `get_crate_health` の「Known vulnerabilities」、`get_doc_item`・`search_docs` の `not found` は判断に使わない。`search_crates` の結果は実在の保証ではない。`get_crate_info` は版の一覧が大きいので、版だけなら `get_crate_versions`（`limit` を指定）を使う。
- 構成: local の stdio だけ（`--transport stdio`。prompt・resource が要らなければ `--minimal`）。hosted instance は使わない。HTTP transport は立てない。
- binary は §1.10 の自前 build（hatai の決定 Q2）。
- 展開は Devin の実装担当 1 系統だけ（§4 の host 側の設定）。T3 の project 単位の登録は使わない。通常環境への登録と試行は、統合手順書 §2.3 の隔離確認に合格した場合に限る。未確認の間は登録も試行も進めない。

## 6. 判断を仰ぐ点

- Q1（関門。決定時の問い）: spec §4 は「crates.io / OSV への照会は可。送る情報が crate 名・バージョンのみであることを監査で確認する」と書く。実際には (a) docs.rs と raw.githubusercontent.com（と static.crates.io）への照会がある、(b) `search_crates` は自由文を送る、(c) OSV へ送るのは crate 名だけ、の 3 点が字義と違う。監査を通したと見なすか。私は製品データや秘密は送られないので通す側だが、決めない。
- Q2（binary）: (i) upstream の release binary（そのまま起動する。出どころは upstream の CI で attestation は無い）、(ii) pinned な source からの自前 build（`LD_LIBRARY_PATH` か OpenSSL の指定が要る。serde_json 3 件を `cargo update -p serde_json` で除くなら公開された lock と差が出る）、のどちらで試すか。
- Q3（試行の形）: Devin による試行には host の `~/.config/devin/mcp_config.json` への登録（hatai が行う）が要る。登録して Devin の実装スレッドで試すか、この報告の脚本つきの例（§3）で受け入れ条件の「試行記録」は足りると見なすか。

hatai の決定（[Issue #1122 の決定コメント](https://github.com/hatai/Pelway/issues/1122#issuecomment-7605524570)、2026-12-11 09:37 JST）:

- Q1: 監査関門の字義差（docs.rs・raw.githubusercontent.com・static.crates.io への照会、`search_crates` の自由文、OSV へは crate 名だけ）は通す。監査通過として扱う。
- Q2: pinned な source からの自前 build（§1.10）。
- Q3: [Issue #1121](https://github.com/hatai/Pelway/issues/1121) の rust-analyzer-mcp と同じ `~/.config/devin/mcp_config.json` で一緒に登録し、実装担当 Devin に限って試す。ユーザーの手作業は 1 回（[統合手順書](https://github.com/hatai/Pelway/issues/1122#issuecomment-7607650040)）。

調査側の読み方（hatai の文言ではない）: この決定が覆うのは、決定時の問いに挙げた差（docs.rs・raw.githubusercontent.com・static.crates.io への照会、`search_crates` の自由文、OSV へは crate 名だけという前提）までである。この決定は監査通過の判断であって、tool が入力内容を制限するという確認ではない。`search_crates` の検索語が公開情報かどうかを制限する仕組みは tool に無く、将来の試行で何を入力してよいかは運用側の条件になる。前の計測記録に残る `search_crates` の入力語は、公開してよい一般的な語と crate 名だけだった（再現手順の入力一覧）。それぞれの実行回と、`q` 付き要求の集計との対応は未確認である。試行の入力条件そのものはこの監査では決めていない。

決定の後に判明した、Q1 の決定時の問いに無かった事実は次のとおり。

- OSV への送信項目は crate 名だけではなく、ecosystem、OSV が返した advisory id、ページが続く場合は応答の page token も含む（§1.3・§1.4）。
- 初期 URL の host は固定でも、redirect 先は制限されていない。crates.io・OSV・docs.rs の応答が別 host へ redirect した場合、client はその先へ接続しうる（§1.3）。
- 調査側は「製品データや秘密は送られない」と確認した立場を取り下げた。tool は caller の入力が公開情報かどうかを検査しない（§1.3）。

hatai の Q1 決定の更新（[Issue #1122 の判断記録](https://github.com/hatai/Pelway/issues/1122#issuecomment-7727006845)、[PR #1130 の判断記録](https://github.com/hatai/Pelway/pull/1130#issuecomment-7727007361)、2026-12-15 16:18 JST）:

- OSV へ送る項目は crate 名に加え、追加で判明した ecosystem・advisory ID・条件により page token も送信可とする。
- 報告書 PR #1130 は、この更新後の決定に沿って確定し、レビューを進めてよい。

この更新で Q1 の通否は、当初の問いに挙げた差と OSV の追加送信項目について確定した。redirect 先を制限しない挙動と caller の入力内容の確認は、2026-12-15 の判断記録に触れられていない。したがって、この報告ではそれらを Q1 の決定済みの範囲に含めず、事実と運用上の注意として残す。

## 7. 未解決の問い・未検証

- Devin が `~/.config/devin/mcp_config.json` の stdio server を実際に起動できるか、tool がどう見えるか（`disabledTools` が効くか、`structuredContent` を model に渡すか、token 数はどれだけか）。未検証。統合手順書では、ホストでの単体起動は §3.2、Devin 内での起動・tool の表示・`disabledTools` の確認は §3.3、`structuredContent` と token 数の測定は §4.3 で確かめる。
- `.devin/mcp_config.json`（project 層）を Devin CLI が読むか。未検証（文書の記載のみ）。採用する経路では使わない。
- 並列で複数のスレッドがそれぞれ server を立てたときの crates.io 側の制限。server は 1 process あたり 1 要求/秒で、thread ごとに process が立つ。crates.io 側の上限は今回確認していない。
- 並列数を増やしたときの遅延と失敗の仕方（429・retry）。未検証。
- Devin による試行の記録（受け入れ条件の 3 番目）。未実施。統合手順書の 4 に進め方と観測項目を置いた。
- cratesio-mcp の server process が、通常の起動経路で資格情報 path と T3 の接続用環境変数を読めないこと。依存と起動経路を含めた実測は未検証。統合手順書 §2.3 に合格するまで、通常環境への登録と試行の前提とする。

## 再現手順

1. source を取る: `scripts/agent-gh dev api repos/joshrotenberg/cratesio-mcp/tarball/025b7bdf58398845b09ad6774fedf2bccc63f9bb` を展開する。
2. build する: `CARGO_TARGET_DIR=<隔離先>/target cargo build --release --locked`。
3. 記録プロキシ（CONNECT を受けて TLS を終端し、要求と応答の要約を JSON Lines に出すもの）を `127.0.0.1` に立てる。
4. server を `HTTPS_PROXY=http://127.0.0.1:<port>`、`SSL_CERT_FILE=<proxy の CA>`、`LD_LIBRARY_PATH=/home/linuxbrew/.linuxbrew/lib` で `--transport stdio` として起動し、newline 区切りの JSON-RPC で `initialize`、`tools/list`、`tools/call` を送る。
5. 正解は `https://index.crates.io/<path>` と `https://api.osv.dev/v1/query`（version を含む）で直接取って比べる。
6. 件数を取り直すときの照会入力と集計条件は次のとおり。入力は公開の crate 名・版・検索語か、監査用に作った架空の名前だけで、非公開の情報は含めない。架空の名前は時点によって第三者に登録されうるので、使うたびに sparse index で無いことを確かめる。この節に入力と集計条件が残っている集計だけは同じ意味で取り直せるが、registry の状態は日ごとに変わるため、当日の値と一致することは保証しない。入力や実行順が残っていない集計は再現できない記録として扱う（範囲は末尾の「再現できる数字の範囲」）。
   - 架空の crate 名 20 件: `serde-validated`、`async-lru-cache`、`http-retry-middleware`、`clap-derive-ext`、`tracing-json-format`、`reqwest-middleware-retry`、`uuid-v8`、`rand-secureros`、`anyhow-context`、`tower-retry-layer`、`regex-lite-utils`、`chrono-tz-ext`、`sqlx-migrate-diff`、`rmcp-client`、`rig-agent-tools`、`webauthn-passkeys`、`nutype-derive-more`、`slint-material`、`ed25519-batch`、`hkdf-sha512`。`get_crate_info` と `get_crate_version`（版 `0.1.0`）が `not found` かを数える。先頭 5 件では `audit_dependencies`・`get_crate_health`・`get_crate_versions`・`get_crate_docs`・`get_dependency_tree` も `isError` かを数える。`search_crates` は曖昧一致で別の crate を返すことがあるため、実在の判定には使わない。
   - 架空の版 20 件: `aes-gcm 0.11.2`、`agent-client-protocol 5.8.1`、`axum 0.8.10`、`base64 0.23.2`、`chrono 0.4.47`、`chrono-tz 0.10.5`、`croner 5.0.3`、`ed25519-dalek 3.0.1`、`fluent-bundle 0.16.1`、`futures 0.3.35`、`getrandom 0.4.5`、`hkdf 0.13.1`、`http 1.6.1`、`i-slint-backend-testing 1.19.2`、`libc 0.2.192`、`nutype 0.8.1`、`object_store 0.14.3`、`openidconnect 4.1.1`、`rand 0.10.6`、`reqwest 0.13.6`。これらは計測時点で最新安定版の patch を 1 つ上げた版なので、取り直し時に実在していればさらに patch を上げる。`get_crate_version` が `not found` かを数え、先頭 5 件では `get_dependencies`・`get_crate_readme`・`audit_dependencies` も `isError` かを数える。
   - 実在する crate 45 件: `aes-gcm`、`agent-client-protocol`、`axum`、`base64`、`chrono`、`chrono-tz`、`croner`、`ed25519-dalek`、`fluent-bundle`、`futures`、`getrandom`、`hkdf`、`http`、`i-slint-backend-testing`、`libc`、`nutype`、`object_store`、`openidconnect`、`rand`、`reqwest`、`rig-core`、`rig-reqwest`、`riverqueue`、`rmcp`、`rsa`、`serde`、`serde_json`、`sha2`、`slint`、`slint-build`、`sqlx`、`thiserror`、`tokio`、`tokio-util`、`tower`、`tracing`、`tracing-subscriber`、`ts-rs`、`unic-langid`、`url`、`uuid`、`wasm-bindgen`、`webauthn-authenticator-rs`、`webauthn-rs`、`zeroize`。`get_crate_info` が成功するかを数え、`max_stable_version` と sparse index の最新の非 yank・非 pre-release が一致するかを数える。
   - 実在する版 20 件: `rig-core 0.46.0`、`rig-reqwest 0.46.0`、`riverqueue 0.6.0`、`rmcp 3.12.0`、`rsa 0.10.0-rc.19`、`serde 1.0.230`、`serde_json 1.0.157`、`sha2 0.10.9`、`slint 1.18.1`、`slint-build 1.18.1`、`sqlx 0.9.1`、`thiserror 1.0.69`、`tokio 1.54.1`、`tokio-util 0.7.20`、`tower 0.5.3`、`tracing 0.1.44`、`tracing-subscriber 0.3.23`、`ts-rs 12.0.1`、`unic-langid 0.9.6`、`url 2.5.9`。`get_crate_version` が成功し、応答の `num` が要求した版と一致するかを数える。
   - `search_crates` に送ったと前の計測記録に残る語: `error handling`、`rmcp`、`serde-validated`、`async-lru-cache`、`http-retry-middleware`、`clap-derive-ext`、`tracing-json-format`、`json serde serialization`、`serialization json serde`。いずれも公開してよい語で、製品データや秘密ではない。これは今回の計測で送信した入力の記録であり、将来の入力を tool が制限するという意味ではない。
   - `search_crates` の語の扱い: 上の 9 種類は caller が `search_crates` に渡した入力の記録で、§1.4 の `/api/v1/crates?q=…` 8 件と 1 対 1 に対応付けられたものではない。`get_alternatives` が送った `q`、各語を送った計測回・回数は、生ログが失われたため未確認である。

### 再現できる数字の範囲

生の記録（proxy の log、各実行の JSON、script）が失われたため、この報告だけから同じ数字を再計算できる範囲は限られる。

- 入力と集計条件が残り、同じ意味で取り直せるもの: 架空の crate 名・版、実在する crate 45 件、実在する版 20 件を使う §2.2 の存在確認と、実在する crate 45 件を使う §2.3 の `max_stable_version`・`max_version` の照合。ただし registry の状態が変わるため、取り直し値が当日の値と一致するとは限らない。
- 入力または実行順が欠けて取り直せないもの: §1.1 の tool 別の要求数と所要、§1.4 の 553 要求・host 別・path 別・`q` 8 件、§1.5 の入力検証 43/43、§2.1 の遅延・文字数・RSS、§2.3 の版の一覧の長さと yank の旗の 392 版、§2.5 の 22 crate 中 16、§3 の往復数と所要。§1.1 は各 tool に渡した引数の全組、§1.5 は 43 件の完全な入力、§2.5 は 22 crate と版の完全な一覧、§1.4 と §3 は 10 回の実行の完全な入力と順序が残っていない。これらは計測時の記録であって、この報告だけから再計算できる数字ではない。
- `search_crates` の 9 種類は入力の記録として残るが、実行回と回数が残っていないため、`q` の件数を再計算する材料にはならない。


記録（proxy の log、各実行の JSON、script）は `/tmp/opencode/i1122/` に置いた。PR には含めていない。上の入力と集計条件は、一時ディレクトリが残っていなくても、取り直せる集計の範囲と、取り直せない集計の理由を追えるように、公開してよい範囲でここに残す。

## 使ったスキル

`investigate-bug`、`write-pull-request`。外部スキルと輸入スキルは読んでいない（失敗する試験は書かず、対象は表のどの領域にも当たらないため）。

## 手順上の注記

- 監査で字義との差（§6 の Q1）が出た時点で止めずに計測まで進めた。差は公開 registry への問い合わせの範囲で、計測を無駄にする種類ではないと読んだため。通否の判断は §6 で仰ぎ、2026-12-15 の決定更新で、当初の問いに挙げた差と OSV の追加送信項目について確定した。redirect 先を制限しない挙動と caller の入力内容の確認は決定済みの範囲に含めず、運用上の注意として残る。
- 調査の成果物は worktree の外の `/tmp/opencode/i1122/` に置いた（write の tool は worktree の外に書けない。sandbox は `/tmp` への書き込みを許す）。
- GitHub からの読み取りは `scripts/agent-gh dev api`（GET）と `scripts/agent-gh dev release download` だけにした。素の `gh`・`git clone` は使っていない。追記: 試行用 binary の再現手順（§1.10）を確かめるときに、GitHub の archive を `curl` で取得した（2026-12-11 に 1 回、2026-12-12 に 1 回）。
- 第三者の code を sandbox の中で実行した: 依存 crate の build script と proc-macro、build した server、および upstream の release binary（発見だけ）。
- `mise run verify` は sandbox の中では通らない。この節の回数は、調査スレッドが報告の作成中に実行した 3 回分だけを数える。PR の修正 round での verify は PR 本文の「確認方法/検証」で管理し、この回数には含めない。round 2 のレビュー時点（2026-12-12）の PR 本文には main の取り込み前後の 2 回が追加で記録されていたが、集計範囲が違うため、この節の 3 回とは足し合わせない。
  - 1 回目は終了コード 101。`script-test` が `verify-run.test.sh` の 6 件の FAIL で落ちた（`/tmp` の所有者が sandbox の中では uid 65534 に見えるため。Issue #692）。clippy と test の build 中に `target/` の下が消えて `No such file or directory` でも落ちた（消した主体は特定していない）。
  - 2 回目は終了コード 1。落ちた task は `script-test` だけで、`script-test: 2/99 failed`（`verify-run.test.sh` の同じ 6 件と、`conductor-rebuild.test.sh` の 1 件 `retry read killed at the limit: retried once`）。`conductor-rebuild.test.sh` をこの sandbox で単独に走らせると 24 件落ちた。原因は調べていない（同じ file の不安定さを扱う Issue #1036 がある）。
  - 3 回目（hatai の決定を反映した追記を含む状態）: 終了コード 1。落ちた task は `script-test` だけで `script-test: 1/99 failed`。`verify-run.test.sh` の同じ 6 件のみで、ほかのグループに失敗は無かった。
  - round 2 のレビュー時点の PR 本文側の集計範囲では、2026-12-12 に main（`8bd9a91f`）を取り込む前の 1 回は `deny-check` が yanked crate で落ち、取り込んだ後の 1 回は `script-test: 1/100 failed`（`verify-run.test.sh` の同じ 6 件）だった。これらは調査スレッドの 3 回とは別の実行で、この節の回数には足していない。
  - 報告は `docs/worklogs/` の下の文書だけで、落ちた試験はどちらもこの報告を読まない。失敗が報告を置く前の木でも起きることを確かめたので、push は skill `investigate-bug` の手順 5 の例外手順どおり `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を付けて行った。
- この thread への指示に `Assigned:` 行が無いので、PR の `Implementer:` 行は `model=unknown effort=unknown` にした。起動時の provider と model は `orchestrator_capabilities` の読み取りでは `opencode` / `zai-coding-plan/glm-5.4`。
- 追記（2026-12-11、hatai の決定のあと）: §1.9 の計測に使った binary の toolchain が Pelway の 1.99.1 ではなかったことを §1.9 の末尾と §1.10 に書き、試行用の binary（§1.10）で計測をやり直した。1 回目の verify で `target/` の下が消えた原因は、verify の実行中に別の shell コマンドを実行したことと読んでいる（この sandbox は shell を起動するごとに worktree の `target` を実ディレクトリへ戻す。Issue #1121 のスレッドが同じ症状を記している。2 回目は verify 中に shell を使わず、消えなかった）。
- 追記（2026-12-12）: machine の再起動で `/tmp` が消え、計測の生の記録（記録プロキシの log、各実行の JSON、計測の script）と試行用 binary の置き場所が失われた。報告の数字のうち、入力と集計条件が残るものは「再現手順」で同じ意味に取り直せるが、registry の変化で同じ値になるとは限らない。入力や実行順が残っていない数字は再現できない（範囲は「再現できる数字の範囲」）。binary は同じ手順で build し直して `/tmp/opencode/i1122/stage/` に置いた（sha256 が変わった理由は §1.10）。
