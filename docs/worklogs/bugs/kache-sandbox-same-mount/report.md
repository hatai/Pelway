# 調査報告: T3 agent-sandbox で Kache の共有ストアとビルドツリーを同一 mount に置く設計 (Issue #1151)

調査日: 2026-12-11 22:30 頃から 2026-12-12 02:10 頃まで (JST)
調査者: GLM (glm-5.4) 調査スレッド (agent-sandbox 内。`origin/main` の `e29a0222175d87a6313ab00418a892b8363d13c3` から作った worktree)
依頼: Issue #1151「調査：Kache 採用判断の前提として sandbox 同一 mount 化の設計を詰める」(親 Issue #1085、元 Issue #1120)

この報告は設計の調査です。Kache の採用・導入、sandbox の設定変更、実装はしていません。採用するかどうかは hatai が決めます。

## 1. 結論

**Kache 採用判断の材料はそろいました。** ただし「worktree と共有ストアを同一 mount に置く」ことは、共有を保ったままではできません。成立するのは、ビルドツリー (cargo が出力を書く `target/`) のほうをストアと同じ mount に移す方法です。その方法は 4 つあり、どれも bwrap の引数をほとんど変えずに済みます。一方で、4 つとも「全スレッドのビルド成果物が、どのスレッドからも書ける 1 つの領域に置かれる」という隔離の変化を伴います。

ここでの言葉づかいです。

- **mount** (マウント): Linux がファイルシステムをつなぐ単位です。別々の mount にあるファイルは、ハードリンクで共有できません。
- **ハードリンク**: 同じファイルの実体に別の名前を付ける仕組みです。実体は 1 つなので、容量は増えません。
- **ストア**: Kache がコンパイル結果を溜めるディレクトリです。
- **ビルドツリー**: cargo が出力を書くディレクトリです。通常は worktree の `target/` です。
- **bwrap** (bubblewrap): mount の名前空間でプロセスを隔離するツールです。`scripts/agent-sandbox/sandbox-shell` が使っています。

6 つの調査項目ごとの要約は次のとおりです。「実測」はこの調査で確かめたこと、「推定」は確かめずに導いたことです。

| 調査項目 | 結論 | 根拠の種別 |
|---|---|---|
| 1. 現行の mount 構成と、同一 mount にする候補 | ストア (`~/.cache/agent-sandbox`) と worktree は同じ ext4 上の別々の mount です。ストアとビルドツリーを同じ 1 つの bind に置けばハードリンクが成立します | 実測 (現行の sandbox 内、および同じ構成をネストした bwrap で再現) |
| 2. 変更の範囲と波及先 | 候補の中で最も変更が小さいのは、ビルドツリーを既に書き込み可の `~/.cache/agent-sandbox` の下に置く方法です。bwrap の引数は変えずに済みます。sandbox-shell 本体は数十行ですが、試験・文書・canary 走査・worktree の片付け・Kache の導入手段が波及先になります | コードの読み取りと、行数は見積り |
| 3. 隔離・fail-closed への影響 | レビュー環境 (Issue #1089) の fail-closed には影響しません。実装担当の sandbox の中では、他スレッドのビルド成果物と共有ストアが書き換え可能になります。Kache の常駐プロセスは sandbox の終了後も残ります | 一部は実測、一部は文書とコードからの判断 |
| 4. content 差 20 件の切り分け | 19 件は、ビルドスクリプトが生成したファイルのパスが Kache の検証モードの再コンパイルで別の綴りになることで説明できます。残る 1 件はハッシュ値 2 か所の差です。復元した成果物は、通常のコンパイル結果とバイト単位で一致しました | 同じ版のクレートで小さな workspace 上で再現して実測。Pelway 本体での再現はしていません |
| 5. ディスク増の許容 | ストアの既定の上限はこのディスクで約 50 GiB です。調査中の空きは 51〜62 GiB だったので、既定のままだと空きの大半をストアが占めえます。Kache は ext4 では実行ファイルを共有できないため、worktree あたりの削減は 19.01 GiB が 16.72 GiB になる程度です | 実測 (設定の既定値は Kache のソースから、空き容量は `df`) |
| 6. Cargo fork (target 共有 + GC) との比較 | ディスクを減らす目的なら共有ビルドディレクトリの方式が上です。時間を減らす目的なら、同一 mount にした Kache が並行性で上です。Cargo fork は Rust の更新のたびに作り直す必要があります | 第三者の計測 (DocSpring の記事) と Cargo の Issue 状態。Pelway での計測はしていません |

**前提について 1 つ付け加えます。** 前回の再計測の比較の基線は「キャッシュなし」でした。しかし実働では、`mise run verify` の中の cargo はすでに mbx を通っています。この調査スレッドで `mise run verify-test` を実行したとき、mbx は 744 回ヒットし、32 回ミスしました (ログの `mbx[cache]` の行)。つまり Kache を sandbox に導入するときの実質の基線は「mbx あり」で、Kache が上回るかどうかは、mbx ありの状態と比べないと分かりません。この比較はしていません。

## 2. 報告の読み取り (investigate-bug の様式)

不具合の報告ではないため、該当しない項目は「該当なし」とします。

- 期待: Issue #1151 の 6 つの調査項目について、一次情報に基づく設計レポートが残っていること。推測と実測が区別されていること。
- 実際: 6 項目について調査しました。Item 4 だけは Pelway 本体での再現ができていません (6 節)。
- 対象: T3 の opencode 実装スレッドが使う agent-sandbox (`scripts/agent-sandbox/sandbox-shell`) と、Kache v2.5.1。
- 場所: minisforum-1 の WSL2。Linux 6.18.58.1、ext4、論理 CPU 24、メモリ 38 GiB、ディスク 1007 GiB。
- 版: リポジトリは `origin/main` の `e29a0222175d87a6313ab00418a892b8363d13c3`。Kache は v2.5.1 (リリース資産の sha256 は `af8c4f205bde66cf650efd35d9d912f9d631e3a19cbe410850600186cb9d00f1`。前回の調査で使ったものと同じかをこの調査でも確かめました)。ツールチェーンは rustc 1.99.1 と cargo 1.99.1。
- 時刻: 該当なし (不具合ではありません)。
- 頻度: 該当なし。
- 回帰か: 該当なし。
- 最後に動いた版: 該当なし。
- 重さ: 該当なし。

## 3. 現行の sandbox の mount 構成と書き込み可パス (調査項目 1 の前半)

### 3.1 実測した方法

この調査スレッド自身が agent-sandbox の中で動いているので、`/proc/self/mountinfo` と、自分の親プロセスの bwrap のコマンドラインをそのまま読みました。集計の時刻は 2026-12-11 22:40 頃です。

### 3.2 構成

bwrap は `--die-with-parent --new-session` を付けて起動され、PID の名前空間とネットワークは分けていません。mount は 59 行ありました。書き込み可のものは次のとおりです。

| パス | bwrap の引数 | 役割 |
|---|---|---|
| `/tmp` | `--bind /tmp /tmp` | ホストの `/tmp` と同じ |
| `<worktree>` | `--bind <worktree> <worktree>` | セッションの worktree (`~/.t3/worktrees/Pelway/t3-c8f0a248-…`) |
| `/home/hatai/repos/hatai/Pelway/.git` | `--bind` | 共有 git dir。`config`・`config.worktree`・`hooks` は読み取り専用を重ねている |
| `~/.cargo`、`~/.rustup` | `--bind` | ツールチェーンと依存のソース |
| `~/.local/share/mise`、`~/.local/state/mise`、`~/.cache/mise`、`~/.npm` | `--bind` | mise と npm のキャッシュ |
| `~/.cache/agent-sandbox` | `--bind` | sandbox 専用のキャッシュ。`XDG_CACHE_HOME` の向き先 |

読み取り専用は `/usr`・`/etc`・`/home`・`/opt`・`/var`・`/run`・`/srv`・`/boot` と、worktree 内の `opencode.json`・`opencode.jsonc`・`.opencode`・`.devin` です。`~/.ssh`・`~/.gnupg`・`~/.docker`・`~/.config/gh`・`~/.config/opencode`・`~/.config/devin`・`~/.config/pelway-agent-notify`・`~/.local/share/devin`・`~/.t3/userdata` は tmpfs で隠されています。

上の書き込み可のパスは、すべて同じファイルシステム (`/dev/sdd`、デバイス番号 8:48、`stat` の `st_dev` は 2096) にあります。ただし、`--bind` を 1 回実行するごとに別々の mount になります。

文書との差が 1 つあります。`docs/dev-environment.md` の「bwrap が作る名前空間の要点」は書き込み可のツールキャッシュとして `~/.cache/{mise,pkl,fnox}`・`~/.pkl` も挙げていますが、この環境では pkl と fnox のディレクトリが存在しないためか、`~/.cache/mise` だけが mount されていました。コードの条件 (ディレクトリが存在し、symlink でないときだけ bind する) どおりの動きです。

### 3.3 ハードリンクの成否 (現行の sandbox 内で実測)

使い捨てのファイルを使って、`ln` でハードリンクを作れるかを確かめました。

| 向き | 結果 |
|---|---|
| `/tmp` から worktree へ | 失敗 (`Invalid cross-device link`) |
| `~/.cache/agent-sandbox` から worktree へ | 失敗 (同じ) |
| `/tmp` と `~/.cache/agent-sandbox` の間 | 失敗 (同じ) |
| worktree と共有 git dir の間 | 失敗 (同じ) |
| worktree と `~/.cargo` の間 | 失敗 (同じ) |
| 同じ mount の中 (worktree の中、`/tmp` の中、`~/.cache/agent-sandbox` の中) | 成功 |

Kache のストアは既定で `$XDG_CACHE_HOME/kache`、つまり `~/.cache/agent-sandbox/kache` に置かれます。ビルドツリーは worktree の中です。この 2 つは別々の mount なので、前回の調査で報告されたとおりハードリンクが作れず、復元はすべてコピーになります (前回の再計測の条件 (c))。

reflink (コピーオンライトのクローン) は ext4 では使えません。`FICLONE` の ioctl を実行すると `ENOTSUP` が返りました (ネストした bwrap の中で実測)。

### 3.4 導入済みの sandbox-shell が main より古い

ホストに導入済みの `~/.local/share/pelway-sandbox/sandbox-shell` は 2026-11-26 版で、リポジトリの `scripts/agent-sandbox/sandbox-shell` には 2026-12-03 に入った mise trust の自動解決 (Issue #996) がありません。このセッションでも `MISE_TRUSTED_CONFIG_PATHS` は環境変数に渡されていませんでした (bwrap の引数を `/proc` から読んで確認)。sandbox-shell を変える変更は、リポジトリを更新するだけでは効きません。`scripts/setup/agent-sandbox.sh` をホストで実行し直して T3 を再起動する作業が要ります。この作業は sandbox の中からはできません。

## 4. 同一 mount にする候補と、それぞれの成立条件 (調査項目 1 の後半と項目 2)

### 4.1 前提となる事実

ハードリンクを作るには、ストアとビルドツリーの間に別の mount が挟まっていないことが要ります。同じファイルシステムでも、bind が別なら作れません。Kache にはボリュームごとにストアを分ける `[cache.volumes]` という設定があります (`crates/kache-config/src/config.rs:127-139`) が、worktree ごとの mount にそれぞれストアを置く形になるため、worktree 間の共有にはなりません。

### 4.2 候補の一覧

ネストした bwrap の中で、使い捨てのディレクトリを使って各候補の成否を確かめました。カーネルは 6.18.58.1、bwrap は 0.13.1 です。

| 候補 | やり方 | ハードリンク | bwrap の引数 | 成立条件と問題 |
|---|---|---|---|---|
| 0. 現状のまま | ストアは `~/.cache/agent-sandbox/kache`、ビルドツリーは worktree の中 | 不可 (実測) | 変更なし | 変更は不要です。復元はコピーになります |
| 1. ビルドツリーを sandbox キャッシュの mount に移す | `CARGO_TARGET_DIR` を `~/.cache/agent-sandbox/target/<worktree>` に向ける。ストアは既定の場所 | 可 (実測) | 変更なし | 4.3 節の条件 a〜e |
| 2. ビルドツリーとストアを `/tmp` に置く | 両方を `/tmp` の下に置く | 可 (同じ 1 つの bind に置いた場合と同じ原理) | 変更なし | `/tmp` はホストの全プロセスからも書けます。Issue #692 で報告されている `/tmp` の所有者の見え方 (`nobody`) が、パスの所有者を確認する道具で問題になる可能性があります (未確認) |
| 3. 専用のディレクトリを 1 つの bind にする | 例えば `~/.cache/pelway-build` を新しく `--bind` する | 可 (実測) | 1 行増える | 他のツールのキャッシュと分けられます。候補 1 との機能の差は小さいです |
| 4. 共有 git dir の mount に置く | `<共有 git dir>/pelway/` の下に置く | 可 (実測) | 変更なし | 数百 GiB のビルド成果物が `.git` の中に入ります |
| 5. ストアを worktree の中に置く | worktree ごとに `<worktree>/target/kache-store` | 可 | 変更なし | ストアを worktree 間で共有できません。新規 worktree は毎回コールドビルドになるため、キャッシュの意味がほぼ失われます |
| 6. 共有ストアを worktree 内のパスに bind して見せる | `--bind <ストア> <worktree>/.kache-store` | **不可** (実測で `Invalid cross-device link`) | 1 行増える | bind をすると別の mount ができるため、見た目が worktree 内でも、同じ mount にはなりません |
| 7. worktree の親ディレクトリを 1 つの mount にする | `~/.t3/worktrees/Pelway` ごと `--bind` し、その中にストアも置く | 可 (実測) | 1 行増える | 他のすべての worktree のソースも書き換え可能になります。「worktree の外への書き込みは禁止」という約束に反するため採れません |
| 8. reflink を使う | ファイルシステムを reflink に対応したもの (XFS、Btrfs など) に変える | reflink なら可 | ― | ext4 では `ENOTSUP` (実測)。ファイルシステムの変更はこの調査の範囲外です |

候補 2 の「可」は実測ではありません。候補 1・3・4 と同じく 1 つの bind の中に置く形なので、同じ結果になると推定したものです。

候補 1・3・4、および 2 は、いずれも「全スレッドのビルドツリーが同じ書き込み可の mount に置かれる」点で同じ性質を持ちます。以降ではこのグループを「ビルドツリーを移す方法」と呼びます。

### 4.3 ビルドツリーを移す方法の成立条件

- a. ストアとビルドツリーが同じ 1 つの bind の中にあること。間に別の mount を挟まないこと。
- b. Kache のランタイムディレクトリ (ソケットの置き場) は、mode 700 の自分が所有するディレクトリであること。前回の調査で、ストアを `/tmp` の直下に置いたときは常駐プロセスが起動を拒みました (`crates/kache-config/src/config/unix_ipc.rs:79` は「他のユーザーが変えられる祖先がある場合は `KACHE_RUNTIME_DIR` を私的なディレクトリにせよ」という検査です)。
- c. ビルドツリーが worktree の外に出ることに合わせて、`target/` が worktree にあると決め打ちした道具を直すこと (4.4 節)。
- d. worktree を消したときに、移したビルドツリーも消すこと。
- e. 導入はホスト側の作業 (3.4 節) になること。

Kache の公式文書は worktree ごとに `CARGO_TARGET_DIR` を変える使い方を認めています (`docs/getting-started/worktrees.mdx` の "Keep a target directory per worktree": "Leave Cargo's default `target/` in each worktree, or set a different `CARGO_TARGET_DIR` for each concurrent build")。

### 4.4 変更の大きさと波及先 (候補 1 を例に)

行数は見積りです。実装をして確かめたものではありません。

| 波及先 | 変わること | 見積り |
|---|---|---|
| `scripts/agent-sandbox/sandbox-shell` | (1) `target` の symlink を実ディレクトリに戻す処理 (79〜82 行) を、`$sbx_cache/target/<worktree>` へ向ける処理に変える。(2) `KACHE_*` と `RUSTC_WRAPPER` の環境変数を渡す。(3) ランタイムディレクトリを mode 700 で作る | 10〜20 行 |
| `scripts/tests/agent-sandbox.test.sh` | 「mbx の target シンボリックリンクは実ディレクトリに置き換わる」(134 行〜) と「xdg cache writable」(105 行〜) の期待を変える。ストアとビルドツリーの間でハードリンクが作れることの検査を足す | 40〜80 行 |
| `scripts/setup/agent-sandbox.sh` | Kache のバイナリの導入と checksum の確認 | 10〜30 行 |
| `scripts/demo-check/canary.sh`、`lib.sh` | ビルド成果物の走査場所が `${DC_ROOT}/target` の決め打ち (canary.sh の 31 行、lib.sh の 69・74 行) なので、ビルドツリーの実際の場所を読むように変える | 10〜20 行 |
| `scripts/agent-worktree-prune` | worktree を消したときに移したビルドツリーも消す | 10〜20 行 |
| `docs/dev-environment.md`、`docs/superpowers/specs/agent-team.md` | 書き込み可パスの説明 (「実装担当の sandbox」と「実装担当の権限」) を変える | ― |
| `scripts/agent-sandbox/opencode-plugin/index.js` | 変更なし (ファイルツールの書き込み先は worktree 内に限ったまま) | ― |

canary 走査を変えなかった場合に走査がどうなるか (何も見つからず通るのか、異常で止まるのか) は確認していません。

候補 1 は bwrap の引数を変えないため、隔離の境界そのものは今のままです。変わるのは「その境界の中に何を置くか」です。

## 5. 隔離と fail-closed への影響 (調査項目 3)

### 5.1 現行の約束

`docs/agents/invariants.md`「権限の境界」は、実装スレッドは sandbox の中で動き、「worktree の外への書き込み・秘匿パスの読み取り・昇格・sandbox 自身の無効化ができない」と定めています。`docs/superpowers/specs/agent-team.md`「実装担当の権限」は、書き込み先をセッションの worktree・共有 git dir・`/tmp`・ツールキャッシュに限ると書いています。

スレッド間の分離について、「他のスレッドのビルド成果物を読み書きできない」という約束は文書の中に見つかりませんでした。現状では `/home` が読み取り専用なので、他の worktree の `target/` は結果として読み取り専用に見えます。

### 5.2 現行でも共有されている書き込み可の領域

3.2 節のとおり、`~/.cargo`・`~/.rustup`・`~/.local/share/mise`・`~/.cache/agent-sandbox`・`/tmp`・共有 git dir は、すべてのスレッドで同じホストのディレクトリが書き込み可で見えています。

`~/.cache/agent-sandbox/mbx` は mbx (mr-boxington、Pelway が採用している Cargo の共有キャッシュ) の sandbox 用のキャッシュで、2026-12-12 01:30 頃の時点で 60,320 MiB (約 58.9 GiB) でした (`du -m`。`actions/cas` が 59,129 MiB)。mbx も sandbox の中ではストアとビルドツリーが別々の mount になるため、コピーで復元しています (前回の調査 §6 の `mbx doctor` の出力)。

コピーでもキャッシュは効いています。この調査スレッドで `mise run verify-test` を実行したログには、次の行がありました。

```text
mbx[cache]: 744 hits, 32 misses, 2 not looked up, 1 bypassed; 0 B downloaded, 0 B uploaded, 7.6 GiB stored locally
```

これは `cargo nextest run --workspace` の 1 回分です。前回の調査 9.3 節で「`mise run verify` の内部で cargo が mbx を通っていると推定される」と書かれていたことを、この行が裏付けます。同じログには、mbx がビルドツリーを自分の管理下 (`~/.cache/agent-sandbox/mbx/targets/v1/…`) に移そうとして失敗したことを示す行も 3 回ありました (`could not replace the managed target directory … Directory not empty …; the build continues in the existing target directory`)。`cargo metadata --no-deps` の `target_directory` は worktree の `target` でした。つまり sandbox-shell が `target` を実ディレクトリに戻すため、mbx は worktree 内のビルドツリーでビルドを続けています。

つまり、コンパイラ本体・依存のソース・mbx のキャッシュは、すでに全スレッドで共有された書き込み可の領域にあります。ビルドツリーを移す方法は、この共有領域にビルド成果物を加える変化です。mbx のキャッシュの中身を実際に書き換えられるかどうかは試していません (mount が書き込み可であることだけを実測しました)。

### 5.3 ビルドツリーを移す方法が新たに可能にすること

- **他スレッドのビルド成果物への書き込み。** 全スレッドのビルドツリーが同じ書き込み可の mount に置かれるため、どのスレッドからも書けます。影響は、別スレッドのローカルの `mise run verify` の結果 (テストバイナリの差し替え) です。マージの要件である CI の検査は別の環境で動くため、この経路では変わりません。
- **共有ストアへの書き込み。** ストアの索引 (`index.db`) と実体 (`store/blobs/`) に、どのスレッドも書けます。別スレッドが復元する成果物を入れ替えられるという経路ができます。Kache が復元時に実体のハッシュを検証するかどうかは、既定の設定では確認できていません (`verify_restores_mode` という検証のモードがあることだけをソースの注釈で確認しました)。
- **ハードリンク経由の書き換え。** ストアの実体とビルドツリーのファイルが同じ inode を共有します (既定では 1 つのビルドツリーだけ。`shared_hardlink_restores = true` ならすべて)。ビルドツリー側のファイルをその場で書き換えると、ストアの実体も変わります。`docs/dev-environment.md` 1044 行は、この経路を理由にホストの `~/.cache/mbx` を sandbox に入れていません。ビルドツリーを移す方法は、sandbox 専用のストアに対して同じ経路を作ります (ホストのキャッシュは関わりません)。
- **ビルドスクリプトの起動器の差し替え。** Kache はビルドスクリプトの実行ファイルを自分の起動器に差し替え、`target/<profile>/.kache-build-script-shims/` に `kache-engine` の写しを置きます (前回の監査 §4.1)。ビルドツリーがどのスレッドからも書ける場所に置かれると、この写しを別スレッドが差し替えられ、次のビルドでそのコードが動くことになります。これは前回の監査の記述からの推論で、実測していません。
- **常駐プロセスが sandbox を超えて残ること。** 実測しました (5.4 節)。

### 5.4 Kache の常駐プロセスの実測

Kache はキャッシュ対象の最初のコンパイルで `kache-engine daemon run` を起動します。既定では止まりません (`cache.daemon_idle_timeout_secs = 0`)。

現行の sandbox-shell と同じ `--die-with-parent --new-session` を付けたネストした bwrap の中で Kache のビルドを 1 回行い、bwrap が終わったあとの状態を見ました。その結果、`kache-engine daemon run` は 1 本残っていました。親プロセスは init で、mount の名前空間は起動した bwrap のものでした (そのプロセスの `mnt:[4026532307]` に対し、この調査スレッドは `mnt:[4026532305]`)。試験のあと、そのプロセスは止めました。

ストアとランタイムディレクトリのパスはすべての sandbox で同じです。そのため、最初のセッションが残した常駐プロセスに、あとから起動したセッションも接続すると推定します (ソケットのパスが同じため。実測していません)。その場合、常駐プロセスは最初のセッションの mount 名前空間で動き続けます。そこでは最初のセッションの worktree が書き込み可に見えます。

閉じ方の候補は次のとおりです。

1. ランタイムディレクトリをセッションごとに分ける (セッションごとに別の常駐プロセスが立つ)。
2. `daemon_idle_timeout_secs` に 0 より大きい値を設定する (小さな workspace での試験では 30 秒で止まることを確認しました)。
3. bwrap に `--unshare-pid` を加える (sandbox の終了時に中のプロセスがすべて終わる。影響範囲が大きい別の変更です)。

### 5.5 レビュー環境の fail-closed (Issue #1089) への影響

影響しません。根拠は次のとおりです。

- レビュー担当は `agent-team.toml` の `instance.review` (`codex_review`・`devin_review`・`claude_review`) の専用インスタンスで動き、`scripts/agent-sandbox/sandbox-shell` を通りません。設定はリポジトリの外にあります (`docs/dev-environment.md`「レビュー担当の…」の各節)。
- Issue #1089 の fail-closed は、レビュー担当が開始時に受け取ったツール名の一覧を確認する検査です (`docs/agents/grokbot-runbook.md` 352 行)。バイナリや `PATH` の話ではありません。実装担当の sandbox の変更はこの一覧を変えません。
- レビュー担当は PR のコードを実行しません (`.agents/skills/review-pr/SKILL.md` 13 行)。`rustc` を差し替える仕組みは、レビュー担当では動きません。

実機で確認したわけではなく、文書からの判断です。

悪化する経路が 1 つあります。Kache を `kache init` でホスト全体に導入すると、`~/.cargo/config.toml`・シェルの起動ファイル・`PATH` が変わり、レビュー担当・QA・ホストの cargo にも効きます (前回の監査 §4.2)。sandbox-shell が渡す環境変数 (`RUSTC_WRAPPER` と `KACHE_*`) だけに限れば、この経路は避けられます。

QA 担当 (`pelway-qa`) は実装担当のインスタンスで動くため (`docs/dev-environment.md` 278 行)、QA のビルドもキャッシュを使います。キャッシュの正しさが QA の判定に効きます。

### 5.6 秘密と資格情報

ビルドツリーを移す方法は、秘匿パスを隠す tmpfs の mask を変えません (3.2 節)。ストアには、ビルドスクリプトの出力とイベント記録 (`events.jsonl`。クレート名とパスを含む) が入り、全スレッドから読めます。Pelway のビルドスクリプトが秘密を読むかどうかは確認していません。

### 5.7 悪化した場合の閉じ方 (設計の選択肢)

実装はしていません。選択肢だけを挙げます。

- Kache の設定ファイルを、`opencode.json` と同じように sandbox から読み取り専用で見せる。前回の監査では、設定ファイルの TOML が壊れていると警告なしで既定値に戻るという挙動が報告されています (`local_only` や cleanup の設定が外れる)。読み取り専用にすれば、sandbox の中からは壊せません。
- `local_only = true` を必須にする (リモートキャッシュへの送信を防ぐ)。
- `kache init` を使わない (5.5 節)。
- 常駐プロセスの扱いを 5.4 節の候補から選ぶ。
- スレッド間でビルド成果物を共有することを、sandbox の約束として明記する (invariants と spec の文言の変更。hatai の判断)。

## 6. content 差 20 件の切り分け (調査項目 4)

### 6.1 前回の調査で分かっていたこと

前回の調査 (Issue #1120) は、Pelway を worktree 1 本で `KACHE_VERIFY=1` でビルドし、911 件のヒットのうち 891 件を「path-debug」(パス文字列だけの差)、20 件を「content」(パスだけでは説明できない差) と分類しました。Kache の分類は、差が埋め込まれたパス文字列の範囲だけに収まるかどうかで決まります (`src/verify_compare.rs:329-356`)。長さやオフセットを持つ整数フィールドが変わると「content」になります。

前回のイベント記録 (`/tmp/opencode/kache/exp/run-store/events.jsonl`) は残っていました。20 件の内訳を読み直すと、次のとおりでした。

- 16 のクレート (serde・serde_core・serde_json・thiserror はそれぞれ 2 回) です。
- 19 件は `.rmeta` と `.rlib` が「content」で、`.rmeta` の先頭から 8 バイト目にある長さの値が、復元したものでは再コンパイル結果より 18 件でちょうど 66 バイト短く、1 件 (glutin_glx_sys) で 132 バイト短い。`.rlib` の差は、`.rmeta` が伸びた分だけ後ろのメンバーの位置がずれたものです。
- 残る 1 件は rustversion の `.so` (proc-macro) で、696 バイト目から差があります。

### 6.2 再現の方法

Pelway 本体での再現はしませんでした (ディスクの空きが 70 GiB しかなかったためです)。代わりに、同じ版のクレートに依存する小さな workspace を作り、同じ手順で再現しました。

- workspace は 5 クレート (lib、bin、build script、proc-macro を含む) で、依存は Pelway の `Cargo.lock` と同じ版に固定しました (serde 1.0.230、serde_core 1.0.230、serde_json 1.0.157、thiserror 1.0.69 と 2.0.21、rustversion 1.0.23 など)。
- git worktree を 2 本 (`wtA`・`wtB`) 作り、`wtA` を Kache でビルドしてストアを暖めました。
- `wtB` を `KACHE_VERIFY=1` でビルドしました。このとき `TMPDIR` を専用のディレクトリに向けて、Kache が比較後に消す「再コンパイル結果」をハードリンクで写し取りました。
- 設定は前回と同じく `local_only = true` だけを基本にしました。

### 6.3 再現結果

`wtB` のビルドでは 33 件のヒットがあり、27 件が「path-debug」、6 件が「content」でした。「content」の 6 件は serde、serde_core、serde_json、thiserror、rustversion、および workspace 内の app です。Pelway 本体の 20 件と同じ種類のクレートで、同じ分類が再現されました。

### 6.4 差の内訳 (実測)

復元したファイルと再コンパイル結果を、バイト単位で比べました。

**serde・serde_core・serde_json・thiserror の 4 クレート (`.rmeta` と `.rlib`)**

- 差は、ビルドスクリプトが生成したソースファイルのパスが 2 か所で違っていることと、その長さの分だけずれる整数フィールドだけです。説明できない差の塊は 0 個でした。
- 例えば serde_json の `.rmeta` では、復元したものは `/kache/profile/build/serde_json-af3aa3e7833636bb/out/private.rs` (63 文字)、再コンパイル結果は `/kache/target/wtB/target/debug/build/serde_json-af3aa3e7833636bb/out/private.rs` (79 文字) でした。1 か所 16 バイト長く、2 か所で 32 バイトです。ファイルの大きさは 1,458,010 バイトに対し 1,458,042 バイトで、差は 32 バイトでした。
- `.rlib` の中のオブジェクトファイルのメンバー (`*.rcgu.o`) は、すべてバイト単位で一致しました。

**rustversion の `.so`**

- 大きさは同じ 6,084,816 バイトで、差は 2 か所だけでした。1 つは GNU の build-id (.note.gnu.build-id の 20 バイト。696 バイト目から)。もう 1 つは `.rustc` セクションの中の 16 バイト (クレート名の直前) です。この 16 バイトは、クレートを識別するためのハッシュ値の組だと見られますが、正体は確認していません。

**Pelway 本体の 66 バイトの説明 (推定)**

再コンパイル結果のパスの綴りは `TMPDIR` によって変わりました。`TMPDIR=/tmp` で再現し直すと、パスは `/kache/tmp/opencode/issue1151/kx/wtB/target/debug/build/…/out/private.rs` になり、1 か所の差は 35 バイト (2 か所で 70 バイト) になりました。つまり、再コンパイルでは `<TMPDIR>` の接頭辞が `/kache/tmp` に置き換わります。

前回の Pelway の調査は `TMPDIR` が既定の `/tmp` で、worktree は `/tmp/opencode/kache/exp/wt22` でした。同じ規則を当てはめると、再コンパイル結果の接頭辞は `/kache/tmp/opencode/kache/exp/wt22/target/debug/build` (53 文字)、復元したものは `/kache/profile/build` (20 文字) です。差は 33 文字で、2 か所で 66 バイトです。観測された 66 バイトと一致します。

復元した側の綴りは、前回の調査が残した見本でも確かめられます。`/tmp/opencode/kache/exp/samples/kache-cold-wt1/` の serde_json の `.rlib` には、`/kache/profile/build/serde_json-117cc5303b0edba7/out/private.rs` が 2 か所入っていました (この調査で読み直しました)。

glutin_glx_sys が 132 バイトだったことも説明がつきます。このクレートのソースは、`OUT_DIR` のファイルを 2 つ (`glx_bindings.rs` と `glx_extra_bindings.rs`) を `include!` しています。2 ファイル × 2 か所 × 33 バイト = 132 バイトです。

**ソースの確認**

Pelway の 20 件に出てくる 16 クレートのソースを `~/.cargo/registry` で確認しました。16 クレートすべてにビルドスクリプトがあります。14 クレートで、`OUT_DIR` が生成したファイルを `include!` している箇所を見つけました (mime_guess は `cargo:rustc-env` で渡したパスを使います)。tiny-xlib は `env!("OUT_DIR")` の参照が 1 か所ありましたが、ファイルは特定できませんでした。i-slint-compiler は `src` 配下で見つけられませんでした。

### 6.5 復元した成果物と通常のコンパイル結果の比較 (実測)

「content」は、復元した成果物と通常のコンパイル結果の間の差ではありません。KACHE_VERIFY の再コンパイルだけが、通常のコンパイルと違うパスの綴りを使います。これを確かめるために、別の空のストアに対して `wtA` を Kache で通常どおりビルド (KACHE_VERIFY なし) し、その結果と `wtB` に復元されたファイルを比べました。

- serde・serde_core・serde_json・thiserror の `.rmeta` と `.rlib`、rustversion の `.so`: **バイト単位で一致** (2 回の独立したコンパイルと 1 回の復元で、3 つとも同じ)。
- path-debug と分類された単位の `.rmeta`・`.rlib`・`.so` (itoa、proc_macro2、syn、serde_derive、thiserror 1.0.69) も一致しました。
- workspace 内の crate `app` だけは一致しませんでした。app はビルドスクリプトが生成したファイルを `include!` し、その内容が worktree のパスに依存します。差はクレートを識別するハッシュ値らしき 16 バイトが 2 か所 (自分と依存の lib1) だけで、大きさは同じでした。

### 6.6 判定材料

- 20 件のうち 19 件は、パスの置換で説明できます。ビルドスクリプトが生成したファイルのパスが、KACHE_VERIFY の再コンパイルでは別の綴りになるためです。コードや意味の差は見つかりませんでした。
- 残る 1 件 (rustversion の `.so`) は、build-id と 16 バイトのハッシュ値らしき差です。復元したものは通常のコンパイル結果と一致します。
- したがって、この 20 件は「キャッシュの内容が誤っている証拠」ではありません。KACHE_VERIFY の再コンパイルが、`OUT_DIR` のファイルを含むクレートでは通常のコンパイルと同じ条件にならないことを示しています。
- Issue #1120 の受け入れ条件「食い違いが1件でもあれば不採用として記録する」をバイト単位の一致に適用すると、パスの置換 (Kache がパスを `/kache/…` に書き換えること) を含めて「食い違い」になります。パスの置換とハッシュ値の差を除いて評価するかどうかは、hatai が決める点です (前回の報告 9.1 節と同じ論点です)。

### 6.7 確認できなかったこと

- Pelway 本体での再現。66 バイトの内訳は、同じ版のクレートでの実測とイベント記録の数値の整合による推定です。
- rustversion の `.so` の 16 バイトの正体。
- i-slint-compiler が `OUT_DIR` のファイルをどう使っているか。
- Pelway の 20 件のうち thiserror の 2 件が、どちらも 2.0.21 なのか (1.0.69 は `OUT_DIR` を使わず、小さな workspace では path-debug でした)。
- 復元した成果物と Kache を使わないビルドの差。前回の調査では、この差は 2,215 ファイル (パスの置換による) でした。

## 7. ディスク増の許容 (調査項目 5)

### 7.1 現状のディスク

2026-12-12 01:30 頃の時点で、ディスクは 1007 GiB 中 53 GiB が空きでした (`df`)。T3 の worktree は 772 ディレクトリあり、その中の `target` は 31 件 (symlink 2、実ディレクトリ 29) で、実ディレクトリの合計は 574,882 MiB (約 561 GiB) でした (`du -sm`)。前回の調査時 (2026-12-11) は 21 ディレクトリで 407 GiB でした。

### 7.2 ストアの容量

前回の 2 つの調査の実測値です。

- 暖気直後 (worktree 1 本): 17.65 GiB。
- worktree 5 本を追加したあと: 21.39〜21.41 GiB。別の測定では、新規 5 本ごとに約 5 GiB 増えました (20.48 → 25.18 → 29.87 GiB)。workspace 内のクレートはチェックアウトごとに別の項目として溜まるためです。

### 7.3 cleanup 系の既定 (Kache v2.5.1 のソースから)

| 設定 | 既定値 | 意味 |
|---|---|---|
| `local_max_size` (または `KACHE_MAX_SIZE`) | ボリュームの 5% (下限 5 GiB、上限 100 GiB) | ストアの予算。このディスクでは約 50 GiB です |
| `auto_gc` | オン | ストアが予算を超えると、バックグラウンドで `kache gc` を起動する |
| `auto_recover_min_free_bytes` | 10 GiB | ボリュームの空きがこれを下回ると、ビルドがストアの項目を追放する |
| `auto_recover_targets` | オフ | 空き容量の回復でビルド成果物も消すか。オンにすると worktree のビルド出力を消す |
| `auto_clean_unused_units_days` | 30 | 30 日使われていないビルド単位を、使われている `target/` から消す |
| `auto_clean_orphaned_targets` | オン | workspace が削除された `target/` を、静かなときに 1 時間に 1 回まで消す |
| `auto_clean_outdated_units` | オン | `Cargo.lock` に無い依存の単位を消す |
| `auto_share_target_files` | オン | 静かなときに、ストアの実体の完全なコピーをクローンに置き換える |
| `auto_clean_idle_targets_days` | 0 (無効) | 使われていない `target/` を消す日数 |
| `daemon_idle_timeout_secs` | 0 (止まらない) | 常駐プロセスのアイドル時間の上限 |
| `shared_hardlink_restores` | オフ | すべての `target/` でストアの実体をハードリンクで共有するか。オンにすると復元時の時刻戳が別のツリーの成果物を古く見せることがある (#794) |
| `build_script_out_dir_max_size` | 5 GiB | キャッシュするビルドスクリプト出力の上限 |

出典は `crates/kache-config/src/config.rs` の 73〜185 行と 540〜714 行です。

前回の監査で報告されたとおり、設定ファイルの TOML が壊れていると、そのファイル全体が環境変数と既定値で置き換えられ、ビルドの出力には何も出ません。cleanup を止めるつもりの設定が、警告なしで既定値 (有効) に戻る点は注意が必要です。

### 7.4 増分をどこまで抑えられるか

- **worktree あたりのビルドツリー。** Kache を使うと 19.01 GiB が 16.72 GiB になります (前回の再計測。12% 減)。実行ファイルとテストバイナリはコピーで復元されるため、この部分は shared になりません (Kache のビルドツリーの 64.0% を占めます)。ext4 である限り、ここは変わりません。
- **ストア。** 既定の予算は約 50 GiB です。現在の空き 53 GiB に対して、ストアだけで空きのほぼ全部を占めえます。`local_max_size` で明示的に上限を決める必要があります。
- **損益分岐。** ビルドツリー 1 本あたり 2.29 GiB の節約に対して、ストアが 17.65 GiB (以降、worktree 1 本ごとに約 0.94 GiB 増) かかります。単純に計算すると、同時に残すビルドツリーが 12〜13 本を超えるまでは、キャッシュなしよりディスクを多く使います (測定値からの計算。外挿を含みます)。
- **5 本並行の合計。** 約 105 GiB (Kache) 対 95 GiB (キャッシュなし) です (前回の再計測)。

Kache はディスクを減らす手段にはなりません。時間を減らす手段として評価する必要があります。ディスクを減らすには、ビルドツリーそのものを共有する方式 (8 節) のほうが効きます。

### 7.5 mbx との共存

mbx のキャッシュも同じディスクにあります。この調査スレッドの `mise run verify-test` のログには、mbx の回収 (GC) が動いた記録がありました。

```text
mbx[gc]: 49.6 GiB free on the disk holding /home/hatai/.cache/agent-sandbox/mbx, under the 50.0 GiB minimum; collecting private state and managed targets past their budgets, then shared cache objects if the cache disk is short
```

`mbx settings ls` で見た既定では、キャッシュの上限はディスクの 5% (5〜500 GiB)、空きの下限は各ディスクの 10% (5〜50 GiB) です。つまり現在の空き (51〜62 GiB) は、mbx が回収を始める水準に近く、Kache のストアを足すと 2 つのキャッシュが同じ空きを取り合います。Kache と mbx を重ねた場合の挙動は、前回の調査で hello world で動いたことだけが分かっています。

## 8. Cargo fork (target 共有 + GC) との比較 (調査項目 6)

fork 自体の導入判断はしていません。観点表だけを作りました。

### 8.1 比較対象

- **Kache (同一 mount):** ビルドツリーを移す方法 (4 節) で Kache を使う場合。
- **Kache (別 mount):** 現状の sandbox で Kache を使う場合 (復元はコピー)。
- **Cargo fork (target 共有 + GC):** すべての worktree が 1 つのビルドディレクトリを共有する方式。Cargo は path 依存のハッシュを workspace のルートからの相対パスで計算するため (rust-lang/cargo#12516、2023-08-16 から未解決)、そのままだと別の worktree の自分のクレートのビルドを再利用して、別のブランチのコードが動きます。これを防ぐには、絶対パスでハッシュする fork か、worktree ごとに `rustflags` を変える方法が要ります。

一次情報は DocSpring のブログ記事 2 本です (2026-11-13 と 2026-11-14、Nathan Broadbent)。彼らは共有ビルドディレクトリの方式を試し、翌日に Kache へ移行しました。計測環境は macOS (APFS) と Cargo 1.99.1 で、Pelway とは環境が違います。

### 8.2 観点表

| 観点 | Kache (同一 mount) | Kache (別 mount、現状) | Cargo fork (target 共有 + GC) |
|---|---|---|---|
| 効果・ディスク | worktree あたり 19.01 → 16.72 GiB。ストアが 21〜30 GiB 加わる (Pelway での実測) | 同じ (同一 mount でもコピーになる) | DocSpring の計測では worktree あたり 8.2 GB → 2.7 GB (共有ビルドディレクトリ)。Pelway では未計測 |
| 効果・時間 (1 本) | 46.6 秒 (キャッシュなし 142.4 秒) | 52.4 秒 | DocSpring の計測では 22 秒 (キャッシュなし 99 秒)。Pelway では未計測 |
| 効果・時間 (5 本並行) | 192.5 秒 (キャッシュなし 907.4 秒)。外部ビルドと重なった回を含む注記つき | 580.9 秒 | ビルドディレクトリのロックで直列化されるため、並行による短縮は見込みにくい (DocSpring の記事による) |
| 正しさ | 復元した成果物は通常のコンパイル結果と一致 (6 節)。パスは `/kache/…` に置き換わる | 同じ | ハッシュの衝突 (#12516) は、直さないと別のブランチのコードが黙って動く。fork か不安定な機能が要る。パスの置き換えはない |
| 監査コスト | Kache v2.5.1 の監査は済み (src 約 35.7 万行、crates 約 10.8 万行を経路で検索。全行は未読) | 同じ | Cargo 本体の差分 (path のハッシュの変更と GC) の監査。配布するバイナリの供給元の確認 |
| 保守リスク | Kache は 2026 年 2 月に公開され、2.0 は 2026 年 11 月 (DocSpring の記事による)。更新が速い | 同じ | Rust の更新のたびに fork を作り直す (DocSpring が fork を避けた理由)。Cargo の GC は開発中 (rust-lang/cargo#17889 が未解決) |
| sandbox との適合 | ストアとビルドツリーを同じ mount に置く設計が要る (4 節) | 設計の変更は不要 | 共有ビルドディレクトリは 1 つの書き込み可の mount になる。ストアも常駐プロセスもハードリンクも不要 |
| 隔離への影響 | 他スレッドのビルド成果物とストアが書き換え可能になる (5 節) | ストアは書き換え可能。ビルドツリーは worktree 内のまま | 共有ビルドディレクトリを通じて、別スレッドの中間成果物が書き換え可能になる |
| 撤回のしやすさ | 環境変数を外せばキャッシュなしに戻る。ビルドツリーは worktree に戻せる | 同じ | fork を配る仕組みを止め、共有ディレクトリを消せば戻る |

### 8.3 読み取れること

- ディスクを減らすことが目的なら、Kache は ext4 では機能しません (7 節)。ビルドディレクトリを共有する方式のほうが効きますが、Cargo の未解決の問題 (#12516・#17508) を fork か不安定な機能で回避することになります。
- 時間を減らすことが目的なら、同一 mount にした Kache が 5 本並行で最も速い数字を出しています (注記つき)。ただし隔離の変化と常駐プロセスの扱いを伴います。
- mbx も sandbox の中では同じ制約を受けます (5.2 節)。mbx を sandbox 内で同一 mount にする方式は、今回の依頼の比較対象ではありませんでしたが、同じ痛点への別解として存在します。

## 9. Kache 採用判断の材料 (まとめ)

「同一 mount 化の設計コストと隔離への影響を踏まえ、Kache 採用判断の材料がそろったか」に対する答えは、そろった、です。残る未確認は 10 節のとおりです。

hatai が決める点と、それぞれで変わることは次のとおりです。

1. **同一 mount 化を進めるか。** 進める場合、候補 1 (ビルドツリーを `~/.cache/agent-sandbox` の下に置く) が変更が最も小さいです。得られるのは、5 本並行で経過時間が 580.9 秒から 192.5 秒になることです (1 本では 52.4 秒から 46.6 秒)。失われるのは、他のスレッドのビルド成果物が読み取り専用で見えることです。
2. **隔離の変化を受け入れるか。** 「全スレッドが同じ書き込み可の領域でビルドする」ことを、sandbox の約束に加えるかどうかです。invariants と spec の文言の変更が要ります。
3. **content 差 20 件の扱い。** パスの置換とハッシュ値の差を除いて評価するか、バイト単位の一致を要求するかです。
4. **ストアの上限。** 既定 (約 50 GiB) のままか、明示的に決めるか。調査中の空きは 51〜62 GiB で、mbx の回収が始まる水準 (50.0 GiB) に近かったです。
5. **比較対象を広げるか。** Cargo fork や mbx を検討するか。
6. **mbx との両立。** Kache を sandbox に導入するなら、mbx の上に重ねるか、sandbox では mbx を止めるかを決める必要があります。前回の再計測の数字 (907.4 秒から 192.5 秒) はキャッシュなしとの比較で、mbx ありとの比較はありません。

## 10. 未解決の問い

- Pelway 本体での `KACHE_VERIFY` の再現 (6.7 節)。
- Kache が復元時にストアの実体のハッシュを検証するか (既定値)。
- canary 走査 (`scripts/demo-check/canary.sh`) が、ビルドツリーを worktree の外に置いた場合にどうなるか。
- 常駐プロセスが、実際の sandbox の終了後も残るか。ネストした bwrap でのみ実測しています。
- 他のセッションが残した常駐プロセスに、あとからのセッションが接続するか。
- `TMPDIR` を `/tmp` から変えたときに、`/tmp` の所有者が `nobody` に見えること (Issue #692) が影響するか。
- DocSpring の記事で指摘されている、カバレッジ計測のフラグ (`-C instrument-coverage`) がキャッシュの鍵にパスを入れること。Pelway のローカルの verify がこのフラグを使うかは確認していません。
- 前回の調査 9.2 節の未確認事項 (静かな時間帯での再計測、CI 相当の設定での計測など) は、この調査では進んでいません。
- mbx ありの状態を基線にした、Kache の時間とディスクの比較。5.2 節のとおり、実働の基線は mbx ありです。
- Kache と mbx を重ねた場合の、Pelway 並みの規模での挙動。
- 同一 mount 化 (候補 1) を mbx に適用した場合の効果。mbx も同じ制約を受けているため、Kache を足さなくても同じ設計変更の対象になりえます (この調査では比較していません)。

## 11. 申告

- **Kache v2.5.1 を隔離試験で実行しました。** 前回の調査が残した配布バイナリ (`/tmp/opencode/kache/bin/`) を使い、sha256 がリリースの `.sha256` と一致することを確かめてから使いました。`kache init` と `kache daemon install` は使っていません。試験で立った常駐プロセスはすべて止めました。
- **ネストした bwrap を 2 回使いました。** mount の候補の試験と、常駐プロセスの試験です。対象はすべて `/tmp/opencode/issue1151/` 配下の使い捨てディレクトリです。現行の sandbox もホストの設定も変えていません。
- **一時データを `/tmp/opencode/issue1151/` に置きました。** 証拠の記録は `/tmp/opencode/issue1151/evidence/` に残しています (一時領域のため消える可能性があります)。ストアとビルドツリー (合計約 1 GiB) は削除しました。
- **`rm -rf` を使いました。** 自分が作った `/tmp/opencode/issue1151/` 配下だけです。
- **スクリプトは worktree 内の一時ディレクトリに置きました。** ファイルツールは worktree の外への書き込みを拒否するためです。報告 PR には含めません。1 本だけシェルのヒアドキュメントで `/tmp` に置いたものがあります (常駐プロセスの試験)。
- **`mbx settings ls` を 1 回実行しました。** 読み取りだけです。
- **他のセッションのプロセスのコマンドラインが 1 回表示されました。** 自分の sandbox の bwrap の引数を探したときに、`pgrep` のパターンが他のセッションにも一致しました。表示されたのは PR 本文の一時ファイルを写す `cp` コマンドの文面で、中身は読んでいません。
- **GitHub への書き込みは、この報告の PR と Issue #1151 へのコメントだけです。**
- **`mise run verify` と個別の検査をこの worktree で実行しました。** その結果、この worktree に `target/` (約 19 GiB) ができました。消していません (worktree の片付けで消えます)。

## 12. 使ったスキルと再現手順

- 使ったスキル: `investigate-bug`、`ja-text-communication`、`write-pull-request`。外部スキルと輸入スキルは使っていません。
- mount の候補の試験: `mount-test.sh` (ネストした bwrap で候補 A〜G を順に試る。`case-*.sh` が各候補)。
- content 差の再現: `setup.sh` (小さな workspace と worktree を作る) → `run.sh` (ストアを暖める) → `verify.sh` (`KACHE_VERIFY=1` でビルドし、`capture.py` で再コンパイル結果を写し取る) → `fresh.sh` (空のストアで通常ビルドする) → `analyze.py` (復元したファイルと再コンパイル結果を比べる)。
- どちらのスクリプトも、証拠のディレクトリ `/tmp/opencode/issue1151/evidence/` に置いておきます (一時領域のため消える可能性があります)。
