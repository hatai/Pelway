# 調査報告: Kache のコード監査と worktree 並行計測（Issue #1120）

調査日: 2026-12-10 〜 2026-12-11（JST）
調査者: GLM（glm-5.4）調査スレッド（agent-sandbox 内。`origin/main` の `9a50ed2` から作った隔離 worktree）
依頼: Issue #1120「Kache の監査と計測」と、親 Issue #1085 の spec コメント「3. Kache」

## 1. 結論

Kache をこのマシンで worktree 5 本並行に使っても、ディスク使用量は半減しませんでした。既定の設定ではディスクは 4.6% 増え、ハードリンクによる共有を手動で有効にした設定でも 2.9% 減るだけでした。テストの結果はキャッシュのあり・なしで一致しました。一方で、コンパイル成果物は 1 ファイルもバイト単位で一致しませんでした。採用するかどうかは hatai の判断です。この調査は判断材料をそろえるところまでで、採用も本流への組み込みもしていません。

ここでの言葉づかいです。Kache は、cargo と rustc の間に入ってコンパイル結果を溜め、同じコンパイルを省くツールです（`RUSTC_WRAPPER` として動きます）。溜め先のディレクトリを「ストア」と呼びます。キャッシュが空の状態を「コールド」、溜まった状態を「暖気」と呼びます。

表 1 は、Pelway を worktree 5 本で並行にビルドしたときのディスク使用量です。値は `du` で数えた実際の占有バイト数を GiB（2 の 30 乗バイト）に直したもので、ストアと 5 本の `target/` を合わせた場合にハードリンクで共有された分は 1 回だけ数えています。

| 条件 | ストア | `target/` 1 本あたり | 合計 | キャッシュなし比 |
|---|---:|---:|---:|---:|
| キャッシュなし | なし | 18.98 GiB | 94.90 GiB | − |
| Kache 既定・コールド（空のストアに 5 本を並行ビルド） | 20.48 GiB | 16.72 GiB | 99.28 GiB | +4.6% |
| Kache 既定・暖気（溜まったストアに新規 5 本を並行ビルド） | 25.18 GiB | 16.72 GiB | 105.48 GiB | +11.1% |
| Kache・`shared_hardlink_restores = true`・暖気 | 29.87 GiB | 16.9 GiB | 92.20 GiB | −2.9% |
| Kache・ストアを別 mount に置いた場合・暖気 | 21.42 GiB | 16.72 GiB | 105.02 GiB | +10.7% |

表 1: worktree 5 本並行のディスク使用量。各条件とも 1 回ずつの計測です（コールドのみ 2 回計測し、差は 0.001% 未満でした）。

ディスクが減らない理由は 2 つです。第 1 に、このマシンのファイルシステムは ext4 で copy-on-write のクローン（reflink）が使えず、Kache は実行ファイルとテストバイナリを必ずコピーで復元します。実行ファイルとテストバイナリは、キャッシュなしでビルドした `target/` 1 本の 57.2% を占めます。第 2 に、ストア自体が 20 GiB 前後のディスクを使います。

ビルド時間は 7.3 節にまとめました。CPU 時間で見ると、暖気済みストアでの新規 worktree のビルドはキャッシュなしの約 7 分の 1 でした。壁時計（経過時間）は、同じ条件でも他スレッドの負荷により最大 37% 違ったため、「明確な短縮」と断定できる資料にはなりませんでした。負荷を揃えて計測し直した結果は、同じディレクトリの `retest-build-time.md` にあります。

正しさの検証は 7.4 節です。`cargo test --workspace` の結果は、キャッシュなし・Kache コールド・Kache 暖気の 3 条件で同一でした（各 782 件通過、0 件失敗、2 件無視）。バイト単位では、同じパスで比べた `.rlib`・`.rmeta`・`.so`・実行ファイルの計 1,624 本は、すべて不一致でした。差は Kache が成果物に書き込むパスの置換（`/kache/.cargo`、`/proc/self/cwd`）によるものです。Kache 自身の検証モード（キャッシュから復元したファイルを再コンパイル結果と比べる）でも、911 件中 20 件がパスだけでは説明できない差として分類されました（7.4 節）。Issue の受け入れ条件は「成果物とテスト結果が一致すること。食い違いが 1 件でもあれば不採用として記録する」と定めています。この文言どおりに適用すると、成果物の食い違いがあるため「不採用として記録する」に該当します。バイト単位の一致まで要求するかは、hatai に判断していただく点です（9.1）。

## 2. 報告の読み取り（investigate-bug の様式）

- 期待: worktree 5 本並行でディスクが半減以下、または暖気時のビルドが明確に短縮すること。正しさは絶対条件（食い違い 1 件でも不採用）（Issue #1120 の受け入れ条件、#1085 の spec「3. Kache」）。
- 実際: ディスクは既定で +4.6%（暖気では +11.1%）。最良の条件でも −2.9%。テスト結果は一致。成果物はバイト単位で不一致。
- 対象: Pelway リポジトリ（`main` の `9a50ed27f88f8a82d8ba9f10b094ee7def946194`）と、Kache `v2.5.1`。マシンは minisforum-1 の WSL2（Linux 6.18.58.1、ext4、論理 CPU 24、メモリ 38 GiB）。
- 場所: 計測は `/tmp/opencode/kache/exp/` に作った調査専用の clone（`git clone --shared`）と、その worktree で行いました。T3 の worktree 群（`~/.t3/worktrees/Pelway/`）には書き込んでいません（agent-sandbox が `/home` を読み取り専用にするためです）。
- 版: 上記のとおりです。ツールチェーンは rustc 1.99.1（58cf8f9c3）と cargo 1.99.1 です。
- 時刻: 2026-12-10 23:30 顷から 2026-12-11 03:45 顷まで（JST）。
- 頻度: 該当しません（不具合の報告ではないため）。各条件 1 回ずつの計測です。
- 回帰か: 該当しません。
- 最後に動いた版: 該当しません。
- 重さ: 該当しません（不具合ではないため）。

## 3. 監査対象と調べ方

- Kache は Kunobi Ninja（Zondax AG）が Apache-2.0 で公開しているツールです（<https://github.com/kunobi-ninja/kache>）。監査した版はタグ `v2.5.1`（コミット `e3ea9d69554f50b679c3409ddc0f51c2d8a10a52`、2026-12-07T00:18:56Z 公開）です。
- 監査時点の `main` の先端は `7d4b0d4` で、タグより 10 コミット先でした。差は yanked（取り下げ）になった依存の差し替え（ecdsa 0.17.0 → 0.17.1、serde 1.0.229 の除外）と、cache-key・build-script・scheduler の修正（kunobi-ninja/kache の #2169・#2168・#2171・#2170）です。試行にはリリース版の v2.5.1 を使ったため、これらの修正は入っていません。
- ソースは GitHub API の tarball から取得しました（`src/` 約 35.7 万行、`crates/` 約 10.8 万行）。全行は読んでいません。外部通信・プロセス起動・ファイル書き込み・kill の各経路を検索で洗い出し、該当する箇所と公式ドキュメントを読みました。
- 試行にはリリース資産 `kache-x86_64-unknown-linux-musl.tar.gz`（19,296,182 バイト）を使いました。計算した sha256、公開されている `.sha256`、GitHub が資産に付ける digest の 3 つが一致しました（`af8c4f205bde66cf650efd35d9d912f9d631e3a19cbe410850600186cb9d00f1`）。
- 供給元の確認は途中までです。GitHub のリリース構成証明（in-toto の `release/v0.2`）は付いていましたが、これは当該リポジトリのリリースとして公開されたことを示すものです。どのソースからどう作られたかの証明ではありません。`.asc` 署名は公開鍵を取得していないため検証していません。
- 依存は `Cargo.lock` で 630 パッケージ（crates.io 617、リポジトリ内 13、git 依存なし）でした。`build.rs` は 2 か所で、外部通信もファイルの書き換えもしませんでした。

## 4. コード監査

### 4.1 何を実行するか

- 実行ファイルは `kache`（cargo から呼ばれるクライアント）と `kache-engine`（CLI・常駐プロセス・ビルドスクリプトの起動）の 2 つです。キャッシュの対象になる最初のコンパイルで、`kache-engine daemon run` という常駐プロセスを自動で起動します（`src/main.rs:1604`）。既定では止まりません（`cache.daemon_idle_timeout_secs = 0`）。
- 起動する子プロセスは、本物の rustc と rustc が呼ぶリンカー、`git`、`cargo metadata`、`pgrep` です。`git` は worktree の探索にだけ使い、`-c core.fsmonitor=false` を付けて読み取りだけを行います（`src/worktree_discovery.rs:149`）。`systemctl`・`launchctl`・`schtasks` は `kache daemon install` 等のサービス管理のときだけです。
- プロセスを殺す経路は、Kache 自身が起動したコンパイラの子プロセスだけを対象にしていました。
- ビルドスクリプトの実行もキャッシュします（Linux では既定で有効）。ビルドスクリプトの実行ファイルを Kache を呼ぶ起動器に差し替え、`target/<profile>/.kache-build-script-shims/` に `kache-engine` の写しを置きます。この写しは、以後その `target/` でビルドするときに動きます（`launcher/build_script.rs`）。
- worktree 間で incremental コンパイルの状態を取り込む機能（`cache.seed_incremental`、既定で有効）は、stable の rustc に `-Zremap-cwd-prefix` を渡します。そのために対象の rustc 子プロセスへだけ `RUSTC_BOOTSTRAP=1` を設定します（`src/compile.rs:272`）。

### 4.2 どこに書くか

- ストア（Linux では `$XDG_CACHE_HOME/kache`。`KACHE_CACHE_DIR` で変更できます）に、SQLite の索引 `index.db`、成果物の実体 `store/blobs/`、`meta.json`、ロックを書きます。
- ランタイムディレクトリ（既定ではストアと同じ場所）に、socket・状態ファイル・`events.jsonl`（クレート名とパスを含むビルドのイベント記録）を書きます。
- ログは `$XDG_CACHE_HOME/kache/kache.log` に常に書きます。`KACHE_CACHE_DIR` でストアを移しても変わりません。agent-sandbox の中では `~/.cache/agent-sandbox/kache/kache.log` に書かれました。
- `target/` には、復元した成果物と `.kache-launch`、`incremental.kache-auto/`、`CACHEDIR.TAG` を書きます。
- 常駐プロセスは、マシンが静止しているときに 1 時間に 1 回まで `target/` を片付けます。既定で有効なのは次の 3 つです。workspace が削除され 1 日使われていない `target/` の削除（`cache.auto_clean_orphaned_targets`、`crates/kache-config/src/config.rs:3740`）、30 日使われていないビルド単位の削除（`cache.auto_clean_unused_units_days = 30`、`:173`）、`Cargo.lock` に無い依存の単位の削除（`cache.auto_clean_outdated_units`、`:3914`）。空き容量が 10 GiB を下回るとキャッシュ項目を追放します（`:177`）。
- `kache init` は今回は使っていません。実行すると `~/.cargo/config.toml` の `[build] rustc-wrapper` と `rustdoc`、ホスト target のテスト用 `runner` を書き換えます（`src/cli.rs:10564-10606`）。シェルの起動ファイル（`.bashrc`・`.bash_profile`・`.profile`・`.zshrc`）に管理ブロックを追加し、`~/.local/lib/kache/shims` を PATH の先頭に置きます。shims は `cc`・`c++`・`gcc`・`g++`・`clang`・`clang++`・`cargo`・`rustdoc` という名前の Kache への symlink です（`crates/kache-shims/src/farm.rs:17`）。
- 設定ファイルの TOML が壊れていると、そのファイル全体を環境変数と既定値で置き換えてビルドを続けます。ビルドの出力には何も出ませんでした（hello world で確認）。cleanup を止めるつもりの設定が、警告なしで既定値（有効）へ戻る点は注意が必要です。

### 4.3 何を外部へ送るか

- 既定では通信しません。remote も planner も、設定がなければ `None` になります（`crates/kache-config/src/config.rs:2709`、`:4115`）。
- 通信するコードは、リモートキャッシュ（S3・GCS・共有ディレクトリ・OCI）、planner クライアント、CI の post-step での timeline 送信、`kache login` の 4 種で、どれも明示的な設定かコマンドが必要です。
- telemetry の送信はありません。OTLP 形式の指標は `kache telemetry write` のときにファイルへ書くだけです（`src/otel.rs:73`）。
- 試行中は、到達不能な proxy を環境変数で指定し、Kache のプロセスが持つ socket を 20 ms 間隔で採りました。Pelway のビルド 3 条件（いずれも常駐プロセスあり）と hello world で、IPv4・IPv6 の socket は 1 件も観測されませんでした（常駐プロセスの unix socket のみ）。

## 5. `RUSTC_WRAPPER` としての挙動（hello world での確認）

Pelway 本体の前に、依存クレートと proc-macro と build script を持つ小さな workspace（25 クレート）で挙動を確かめました。

- cargo は `kache <rustc> <args>` を呼びます。`-vV` などの問い合わせは素通りします。`KACHE_DISABLED=1` は rustc への引数を変えずに素通りさせます（`cargo build -v` の引数を比較して確認）。
- ext4 では reflink が使えません。`.rlib` と proc-macro の `.so` はストアへのハードリンクになりますが、対象は 1 つの `target/` だけです。それ以外の `target/` と実行ファイルはコピーになります（`crates/kache-store/src/link.rs:581`、`:643`）。ハードリンクは `target/` の中では読み取り専用になります。
- Kache はパスを置き換えてコンパイルします。workspace は `/proc/self/cwd`、Cargo home は `/kache/.cargo` にします（`src/path_normalizer.rs:1233`）。このため Kache で作った実行ファイルには `/kache/.cargo/registry/src/...` という文字列が入ります。平素のビルドでは `/home/hatai/.cargo/registry/src/...` です。
- 失敗時はビルドを止めませんでした。ストアに書き込めない場合はビルドが成功し、stderr に 1 回だけ案内が出ました。ビルド中に常駐プロセスを SIGKILL した 6 回はすべてビルドが成功し、常駐プロセスは自動で再起動しました。`kache-engine` を PATH から外してもビルドは成功しました。
- ストアを `/tmp` の直下に置いた場合は、常駐プロセスが起動を拒みました。ランタイムディレクトリを mode 700 の別ディレクトリにすると起動しました（`crates/kache-config/src/config/unix_ipc.rs:79`）。

## 6. 既存の mise・cargo 設定との競合

- Pelway は `mise.toml` で `rust = { version = "1.99.1", mr_boxington = true, … }` と `mr-boxington = "1.29.2"` を指定しています。mr-boxington（mbx）は mise の作者が作った Cargo の共有キャッシュで、Kache と同じ役割（rustc の差し込み口、ビルドスクリプトの共有、scheduler）を持ちます。T3 の sandbox と CI は `MISE_RUST_MR_BOXINGTON=0` を渡します。`.cargo/config.toml` はありません。
- `kache init` はこの構成とぶつかります。PATH 先頭の `cargo` の shim が mise の cargo と mbx を隠し、`~/.cargo/config.toml` を書き換えます。
- 最小の組み込みは、環境変数 `RUSTC_WRAPPER=kache` だけを渡すことです。今回は試行でその形だけを使いました。
- mbx と Kache を重ねることは、hello world では動きました（`mbx build` → cargo → kache → rustc）。深くは試していません。
- agent-sandbox は `/home` を読み取り専用にし、worktree・`~/.cache/agent-sandbox`・`/tmp` を別々に bind mount します。このため共有ストアと worktree の `target/` の間でハードリンクが作れません。Kache 自身がこの状態を認識して案内します。

```
Link layout  ✗   EXDEV: build tree is on mount `/tmp` but `<store>/staging` is on mount `/home/hatai/.cache/agent-sandbox` — Linux refuses link() across mounts, including two bind mounts of one filesystem. Put the cache and build tree on the SAME mount for zero-copy sharing
```

`mbx doctor` も同じ制約を報告します（`cannot clone or link; every restored byte is copied`）。

## 7. 計測（Pelway・worktree 5 本並行）

### 7.1 条件

- コミットは `9a50ed2` です。private な clone から同じコミットの worktree を作り、それぞれ独自の `target/` でビルドしました。
- 1 worktree あたり `cargo build --workspace --locked --offline -j4` と `cargo test --workspace --no-run --locked --offline -j4` をこの順に実行しました。5 本を同時に起動し、全ての終了までの時間を計りました。
- プロファイルは cargo の既定（デバッグ情報あり、incremental あり）です。CI が使う `CARGO_PROFILE_DEV_DEBUG=0` などは設定していません。
- Kache には `local_only = true` だけを基本の設定とし、表 1 の条件に応じて `shared_hardlink_restores` を加えました。cleanup 系の設定は既定のままです。計測対象はどれも作成から 1 時間以内に片付けたため、既定の規則（1 日以上・30 日以上使われていないものを削除）には当てはまらないと考えられますが、削除の有無はログで確認していません。
- ビルドのたびに `du` でバイト数を数えました。生のログは `/tmp/opencode/kache/exp/logs/` に残しています（一時領域のため、消える可能性があります）。

### 7.2 ディスク

表 1 のとおりです。内訳を補足します。

- キャッシュなしの `target/` 1 本（20.38 GB）の内訳は、実行ファイルとテストバイナリ 86 本が 57.2%、`.rlib` 730 本が 18.0%、incremental の状態が 10.9%、`.so` が 4.9%、`.rmeta` が 4.0% です。
- Kache でビルドした `target/` 1 本（17.95 GB）では、実行ファイルとテストバイナリが 64.0% を占めます。incremental の状態は `target/` にありません。
- 暖気済みストアに新規 worktree 5 本を足したときの増分は 85.02 GiB でした（ストアと、コピー元になる既存の `target/` 1 本を含む状態からの差です）。1 本あたり約 17 GiBで、キャッシュなしと変わりません。同じ worktree パスで `target/` を作り直した場合は、ストアが 29.86 GiB まで増えた時点で合計 108.71 GiB（+14.6%）でした。
- ストアは worktree を増えるたびに大きくなりました。20.48 GiB → 25.18 GiB → 29.87 GiB と、新規 5 本ごとに約 5 GiBずつ増えました。workspace 内のクレートはチェックアウトごとに別の項目として溜まるためです。
- Kache の報告する復元の内訳は次のとおりです。既定・暖気では「13.4 GiB を復元し、コピーなしは 1.9%」、`shared_hardlink_restores` では「コピーなしは 33.3%」、別 mount では「コピーなしは 0.0%」でした。

### 7.3 ビルド時間

表 2 は 5 本並行の経過時間と、1 worktree あたりの CPU 時間（cargo とその子プロセスの user と sys の合計）です。

| 条件 | 経過時間（5 本並行） | CPU 時間（1 本あたり） | 備考 |
|---|---:|---:|---|
| キャッシュなし（1 回目） | 920.9 s | 未計測 | 他スレッドの高負荷と重なった（load1 の最大 155.7） |
| キャッシュなし（2 回目） | 1014.4 s | 1612 s | 他スレッドの負荷（load1 22〜80） |
| Kache コールド（1 回目） | 1019.4 s | 未計測 | 常駐プロセスなしで動いた |
| Kache コールド（2 回目） | 744.0 s | 未計測 | 常駐プロセスなしで動いた |
| Kache 暖気・新規 5 本（既定） | 610.3 s | 223 s | |
| Kache 暖気・新規 5 本（`shared_hardlink_restores`） | 596.5 s | 193 s | |
| Kache 暖気・新規 5 本（別 mount） | 871.3 s | 186 s | scheduler 待ちが合計約 7 分 |
| Kache 暖気・同じ worktree パスで作り直し（既定） | 551.5 s | 88 s | ヒット率 100%（コンパイル 0 件）。他スレッドの負荷（load1 7〜40） |

表 2: worktree 5 本並行のビルド時間。単独 1 本のコールドビルドは、キャッシュなしで 342.4 s、Kache（別 mount）で 390.1 s（CPU 1080 s）でした。

読み取れることは次の 3 つです。

- CPU 時間では、暖気済みストアでのビルドはキャッシュなしの 7 分の 1 以下です。新規 worktree で 223 s、同じパスでの作り直しで 88 s、キャッシュなしで 1612 s でした。依存クレートのコンパイルが省けるためです。
- 経過時間は、Kache の暖気が 551〜610 s、キャッシュなしは 921〜1014 s でした。ただし他スレッドの負荷で大きく揺れています。同じ Kache コールドでも 2 回の計測で 37% 違いました。公平な比較には、負荷が揃った状態での再計測が必要です。再計測の結果は `retest-build-time.md` にあります。
- 別 mount では復元がすべてコピーになるため遅くなりました。Kache 自身の集計でも「ヒット 1 回あたりの overhead 1.4 秒、回避できたコンパイルの 0.6 倍しか見返りがない」と出ています。

計測上の留保です。キャッシュなしの 2 回目では、1 本の worktree（wt1）だけ前に Kache でビルドした `target/` が残っており、素の cargo がそれを再利用しました。この 1 本は除外し、残り 4 本（各 1009〜1014 s、CPU 1612 s）を代表値にしました。Kache コールドの 2 回は常駐プロセスなしで動いています（5 節の起動拒否のため）。暖気の条件は常駐プロセスありです。同じパスでの作り直し（551.5 s）は、そのパス向けのキャッシュ項目がすでにストアにあった場合で、新規 worktree より有利な条件です。

### 7.4 正しさ

- テスト: `cargo test --workspace --locked --offline --no-fail-fast` を、キャッシュなし・Kache コールド・Kache 暖気（別 worktree で復元した成果物）の 3 条件で実行しました。いずれも 782 件通過・0 件失敗・2 件無視で、テスト名と結果の一覧は 3 条件で同一でした。
- 成果物（バイト単位）: 同じ worktree パスで、キャッシュなしと Kache コールドの `target/` を比べました。パスが一致した 7,611 ファイルのうち 5,396 は一致し、2,215 は不一致でした。不一致は `.rlib` 747 本すべて、`.rmeta` 729 本すべて、`.so` 52 本すべて、実行ファイル 96 本、build script の出力 590 ファイルです。一致したのは fingerprint と dep-info などです。
- 差の原因はパスの置換です。例えば `libitoa` の `.rlib` には、キャッシュなしでは `/home/hatai/.cargo/registry/src/.../itoa-1.0.19/src/lib.rs` と入り、Kache では `/kache/.cargo/registry/src/.../itoa-1.0.19/src/lib.rs` と入ります。テストバイナリに入る worktree のパスも、Kache では `/proc/self/cwd` に置き換わります。実行時の出力（`CARGO_MANIFEST_DIR` など）は各チェックアウトの正しいパスでした。
- 比較の基準として、キャッシュなし同士でも別 worktree の `target/` は一致しません。外部クレートの `.rlib` は 747 本中 445 本が一致し、302 本が不一致でした。バイト単位の一致は、キャッシュの有無にかかわらず worktree 間では成り立たない性質です。
- Kache 自身の検証モードも試しました。`KACHE_VERIFY=1` を付けると、ヒットのたびに再コンパイルし、復元したファイルと比べます。新しい worktree 1 本で実行したところ、911 件のヒットのうち 891 件は「path-debug」（パスだけの差）でした。残りの 20 件は「content」（パスだけでは説明できない差）と分類されました。対象は build script を持つクレート（serde・serde_json・thiserror・glutin_egl_sys など）の `.rmeta` と `.rlib`、proc-macro の `.so` 1 本です。差の先頭はサイズやオフセットのフィールドで、パス文字列そのものではありません。原因は切り分けていません。想定は、Kache が空の `OUT_DIR` を共有ディレクトリのパスに置き換えるとき、そのパスの長さがキャッシュを作ったときと検査のときで違うため、ファイル内の配置がずれる、というものです。どちらの場合もビルドは成功し、復元したファイルがそのまま使われました。

## 8. 採用ラインに対する判定と推奨

Issue と spec が定めた採用ラインに照らすと、次のとおりです。

- ディスク（worktree 5 並行で半減以下）: 達成しませんでした。最良の条件で −2.9%です（表 1）。このマシンが ext4 である限り、実行ファイルとテストバイナリは共有できません。
- ビルド時間（暖気の明確な短縮）: CPU 時間では約 7 分の 1 に短縮しました（表 2）。経過時間では Kache の暖気が 551〜610 s、キャッシュなしは 921〜1014 s ですが、負荷条件が揃っていないため断定できません。負荷を揃えた再計測の結果は `retest-build-time.md` にあります。
- 正しさ（絶対条件）: テスト結果は一致しました。成果物はバイト単位で不一致のため、文言どおりには「不採用として記録する」に該当します。Kache 自身の検証モードでも、復元した成果物と再コンパイル結果の間にパスだけでは説明できない差が 20 件ありました。

推奨は、現環境のままでは採用しない、です。ディスク削減の目的は構造的に達成できず、ストアの分だけ増えます。時間短縮を目的に採用するかは、次の判断材料を踏まえて hatai に判断していただきます。

- 短縮が見込めるのは、ストアと worktree が同じ mount にある場合の暖気時だけです。T3 の agent-sandbox の中では別 mount になるため、短縮は小さく（表 2 の 871.3 s）、ディスクは +10.7% になります。
- 導入する場合は `kache init` を使わず、環境変数 `RUSTC_WRAPPER=kache` だけにしてください。設定では `local_only = true` とし、`auto_clean_orphaned_targets`・`auto_clean_unused_units_days`・`auto_clean_outdated_units` を無効にしてください。agent-sandbox でストアを worktree と同じ mount に置くには、sandbox の書き込み可パスの設計を見直す必要があります。この点は mbx の共有キャッシュを sandbox から外した経緯（`docs/dev-environment.md` の agent-sandbox の節）と同じ論点です。
- 成果物のパス置換を受け入れられるかも判断事項です。panic の表示や backtrace に `/kache/.cargo/...` と出ます。`KACHE_RUSTC_PATH_NORMALIZE=0` で置換を止められますが、その場合は worktree 間でキャッシュを共有できなくなります（公式ドキュメントの「Path normalization」）。この設定は試していません。

## 9. 未解決の問い

### 9.1 hatai の判断を必要とする点

- 「成果物の一致」をバイト単位まで要求するかどうか。テスト結果と実行時の出力は一致していますが、バイトは一致していません。Kache 自身の検証で「content」と分類された 20 件をどう扱うかも含みます。
- 時間短縮だけを目的に採用する価値があるかどうか。経過時間の負荷を揃えた再計測は `retest-build-time.md` にあります。採用するかどうかの判断は hatai です。

### 9.2 確認できなかったこと

- 静かな時間帯に限った経過時間の再計測。再計測（`retest-build-time.md`）では、5 本並行のキャッシュなしと別 mount の 4 回が外部ビルドと重なったままでした。ストアと worktree を同じ mount に置く方針を決めたときに、同じ mount と別 mount に絞って測り直す必要があります。
- 常駐プロセスありでの Kache コールドの 5 本並行。
- `KACHE_RUSTC_PATH_NORMALIZE=0` の場合のバイト一致と共有範囲。
- `KACHE_VERIFY=1` で「content」と分類された 20 件の原因（7.4 節）。意味のある差かどうかは確認していません。
- T3 の `target/` で incremental の状態が 0 バイトだった理由。この計測では cargo の既定どおり incremental ありでビルドしています。
- CI 相当の設定（`CARGO_PROFILE_DEV_DEBUG=0`、`CARGO_INCREMENTAL=0`）での計測。
- `main` の先端に入った修正（3 節）が試行結果に与える影響。
- Kache の全行の監査。検索で洗い出した経路と公式ドキュメントの照合までです。

### 9.3 観測した環境の事実

- T3 の worktree 群の現状です。`git worktree list` は 671 行あり、ディレクトリは 672 個でした。`target/` のエントリは 23 件（実ディレクトリ 21、`~/.cache/mbx/targets` への symlink 2）で、実ディレクトリの合計は 407 GiB でした。Issue 本文の「worktree 約280個、target 合計720GB超」とは数が違います。
- 調査中にディスクの空き容量が 32 GiB（12-10 23:30）から 299 GiB（23:58）へ変わりました。この調査では何も削除していません。
- このスレッドのシェルでは `command -v cargo` が mise の shim に解決し、cargo は mbx を通りませんでした。一方、`mise run verify` の内部では `target/check/` ができていました。cargo が mbx を通っていたと推定されますが、確認していません。
- 報告書を出す前の `mise run verify` は、ビルドの途中で `target/` のディレクトリが失われて失敗しました。ほぼ同時に、別エージェントの verify（起動元は Devin のスレッド）が走っていました。重なったことが原因と推定しますが、先方の worktree と成否は確認していません。Kache の計測には影響していません。

## 10. 使ったスキルと再現手順

- 使ったスキル: `investigate-bug`、`write-pull-request`、`ja-text-communication`。外部スキルと輸入スキルは使っていません。
- 証拠の置き場です。計測ログ（`times.txt`、`arms.txt`、`measure-*.txt`、`tests-*.log`、`hashes-*.txt`、`*.monitor.txt`、`mise-verify.log`）と計測スクリプト、成果物の見本（`samples/`）は `/tmp/opencode/kache/exp/` に残しています。監査に使ったソースは `/tmp/opencode/kache/v2.5.1/` と `/tmp/opencode/kache/main/` です。いずれも一時領域のため、消える可能性があります。計測に使った `target/` とストアは削除しました。
- 再現手順の要点です。
  1. リリース資産を展開し、`RUSTC_WRAPPER` にフルパスで指定します。
  2. `KACHE_CACHE_DIR` にストアを置きます。ストアとビルド対象の `target/` は同じ mount に置いてください。別 mount にすると復元がすべてコピーになります。
  3. `KACHE_RUNTIME_DIR` に、ストアと別の mode 700 のディレクトリを指定します。
  4. 空のストアに対して worktree 5 本を並行ビルドし、`du` で数えます。
  5. ストアを温めたまま、新しい worktree 5 本を並行ビルドし、`du` で数えます。
  6. 成果物を比べるときは、同じ worktree パスでキャッシュなしと Kache を交互にビルドし、`target/` 以下の sha256 を対応づけます。
  7. Kache 自身の検証は `KACHE_VERIFY=1` を付けてビルドし、ランタイムディレクトリの `events.jsonl` の `verify_compare` を数えます。
