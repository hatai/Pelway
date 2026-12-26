# 起動と環境チェック

skill `verify-pelway` の 1 章・2 章で、run を始める前、起動か環境チェックで止まったとき、二重起動の拒否を確かめるときに読む。「N 章」「前提 N」「守ること」は `references/verify-run.md` の節を指す。各章の「失敗」の条件の正本は `references/verify-run.md` である。

## 1. 起動

- 依存の取得: `mise run fetch`（初回だけ。`verify-run` は `--offline --locked` でビルドする）。
- 二重起動の確認（ビルドの前、run の最初）: ロックの階層 `<共有 git dir>/pelway/locks` は、証拠の置き場と同じ規則（実在のディレクトリで、自分か root だけが書き替えられる階層）で確かめてから使う。持ち主の PID の表示は、pid ファイルがリンクでない通常ファイルで中身が数字だけのときだけ（読めない・数字以外なら「不明」）。まず `<共有 git dir>/pelway/locks/<作業ツリーの実体のパスの sha256 の先頭 12 桁>` を `mkdir` で原子的に取り、取れなければ（同じ作業ツリーの別の run が実行中）FAIL で止まる。ロックの場所と鍵は `--evidence-root` やビルド（mbx が `target` をリンクにする）で変わらない。続けて、ビルド先の中に 2 つめのロック（`<ビルド先の実体>/.verify-pelway.lock`）を取る。ビルド先は、ビルドと同じ `mise exec` の下で `cargo metadata --no-deps --offline` が報告する出力先の実体（`CARGO_TARGET_DIR`・`CARGO_BUILD_TARGET_DIR`・`.cargo/config.toml` の `build.target-dir`・mise の `[env]` など、cargo が認めるどの経路で変えても同じ場所になる）。ロックはビルド先の中に置く: 共有 git dir は clone ごとに別なので、別の clone が同じ出力先を共有しても同じロックを取るには、共有するビルド先そのものを置き場にする必要がある。ビルド先の階層は、検査の前に書き込まない手順（既存の段を先に確かめ、足りない段をリンクでないと確かめながら一段ずつ作り、作った後にもう一度確かめる）で用意し、ビルド先自身が自分の持ち物でグループ・ほかが書けないことも要求する（ビルド先を書き替えられるほかの利用者は、実行ファイルと証拠の対応を崩せる）。ビルドの前から run の終わりまで持ち、同じビルド先を共有する別の作業ツリー・別の clone の run が、検証中の run の実行ファイルをビルドで置き換えるのを防ぐ（置き換わると、動かしたバイナリと証拠に残すコミットの対応が崩れる）。続けて、同じ target の下の `demo-serve` が動いていれば（手で起動したものなど）、触らずに FAIL で止まる（止めるかは人が決める）。ビルドの後にも、同じ実行ファイルの `demo-serve` が動いていないかをもう一度見る（新しい worktree の最初の run では、ビルドの前に `target` の実体が決まっていないため）。動いているほうの exe はビルドし直すと ` (deleted)` が付くので、外して比べる。ロックは後片付けで外す。
- ビルドと起動: `verify-run` が `RUSTC=<mise.toml の rust のツールチェーンの rustc> mise exec -- cargo build --offline --locked -p pelway-http --example demo-serve --message-format=json-render-diagnostics` を実行し（rustc は `mise current rust` と `rustup which --toolchain` で決める。`mise exec` の PATH では、ほかの mise 呼び出しと重なると rustc が `/usr/bin` の別の版に解決されることがあるため）、cargo が報告した実行ファイル（mr_boxington のときは `~/.cache/mbx/targets/...` の下）を `env -i PATH=/usr/bin:/bin HOME=$HOME` の子として起動する（`env -i` は環境変数だけを清めるので、呼び出し元から引き継いだ標準入出力以外の fd は起動の直前に閉じる。端末の `/dev/ptmx` などが残ると、4 章の開いているファイルの検査（`proc-fd.txt`）で許可外になる）。子の標準入力は run が持つパイプで、run が終われば（SIGKILL でも）閉じる。起動口 `crates/pelway-http/examples/demo-serve.rs` は標準入力の EOF で終わる。`127.0.0.1:0` で待ち受け（mise の `PELWAY_BIND_ADDR` は読まない）、LLM の設定を「どの変数も無い」写像で組み立てる（環境変数を参照しない）ので、台本モード（`ScriptGateway`）になる。
- 空のデータから使える状態まで: `demo-serve` は保存先を付けない（保存はメモリだけ）ので、マイグレーションは要らない。テスト用データは起動時のデモ seed（ワークスペース `ws-demo-01`、チャンネル `ch-demo-anken-b`「案件B」、田中 `m-tanaka`・山本 `m-yamamoto`・佐藤 `m-sato`・ハル `m-hal`（bot）、過去の発言 3 件）。
- 使える合図: 実際に待ち受けたポートを書いた標準出力（証拠の `server.stdout`）が 1 行だけで `demo-serve ready addr=127.0.0.1:<1〜65535> pid=<pid> llm=script` の形（`pid` が起動した子の PID と一致すること）、2 章の環境チェック（PID・バイナリ・待ち受けの照合）を通ったこと、そのあと seed を HTTP で読めること（`GET /v1/workspaces/ws-demo-01/channels?actor=m-tanaka` がチャンネル 1 件でメンバーの ID が `m-hal,m-sato,m-tanaka,m-yamamoto`、`GET /v1/channels/ch-demo-anken-b/messages?actor=m-tanaka&after_seq=0` が 3 件）。ポートが開いただけでは合図にしない。

- クライアント: 失敗（依存機能が未完成）。Electron の開発版は `mise run client:dev` でサーバーと一緒に起動するが、判断待ちカードの画面（#821）と Electron E2E（#762）が未完成で、利用者の道筋は通せない。GUI がある環境で人が開発版の起動だけを確かめる手順は `features/client-ui.md`（run の合否には入れない）。

二重起動を拒むことの確かめ方（QA）:

- 同時に始めた run: `verify-run --label <N> & sleep 3; verify-run --label <N>; wait`。2 つめが `FAIL 起動: 二重起動の確認（別の run がロックを持っている…）` で止まり、1 つめは最後まで通る。
- 先に起動しておいたインスタンス: 一度 run を通してバイナリを作ったあと、`(sleep 120 | target/debug/examples/demo-serve > /dev/null) &` で 1 つ起動してから `verify-run --label <N>`。`FAIL 起動: 二重起動の確認（同じ target の demo-serve が動いている pid=…）` で止まり、先のインスタンスは触られずに動き続ける（`sleep` が終わると標準入力が閉じて自分で終わる）。

## 2. 環境チェック

`verify-run` の `env_check` が、読み取りだけで「このインスタンスを動かしてよいか」に答え、`env-check.txt` に残す。

- プロセス: `/proc/<pid>/exe` がこの run でビルドした `demo-serve` で、その sha256 が起動前に測った値と同じ。使った道具の版は `tools.txt`（`mise`・ツールチェーンの `rustc`・`cargo`・`ss`・`pgrep` など）。
- ビルドと sha: `git rev-parse HEAD` が run の開始時と同じ。作業ツリーに未コミットの変更があれば起動前に FAIL（`--allow-dirty` は手元の試しだけに使い、その run は証拠にしない）。 git の確認（`git status --porcelain`）に失敗したら止まる（終了コード 2）。子を起動する直前にも作業ツリーと HEAD を見直す。git の確認に失敗したか、HEAD が開始の後に変わっていれば FAIL。作業ツリーの変化も FAIL（開始の後に編集してからビルドした変更を、元のコミットの証拠にしない）。ただし `--allow-dirty` のときは作業ツリーの変化を許し、その代わり `summary.txt` に `allow_dirty=1` が残る（その run は証拠にしない）。
- ポート: `ss -tlnp` で、この PID の TCP の待ち受けが ready 行の `addr` だけ。`ss -uanp`（未接続も接続済みも含む全状態）で、この PID の UDP のソケットが 0 個（`udp_sockets=0`）。この照合を通るまで HTTP は送らない。
- 環境: 子の環境の変数の名前の数（`env_name_count`）と、`verify-run` の `FORBIDDEN_ENV` にある変数（fnox の秘密、LLM の接続先、本物のメール送信）が無いこと（`forbidden_env=none`）。名前の有無だけを見て、値は残さない。証拠には変数名も書かずラベルだけ書く（変数名は leak-phrases の禁止語）。
- 台本モード: 根拠は、`demo-serve` が LLM の設定を「どの変数も無い」写像で組み立てる（`crates/pelway-http/examples/demo-serve.rs`。キーが無いので必ず `ScriptGateway`）ことと、`network.txt` に外への接続が無いこと。標準エラーの接続先の行 `pelway-runner: LLM endpoint: ...` と ready 行の `llm=script` は記録として残すが、どちらもモードを区別しない（接続先の行はキーの有無を見る前に必ず出る。`llm=script` は固定の文字列）。台本の 2 案は実提供元の失敗時のフォールバックにも使われるので、3 章の段 5 で、ハルの投稿にフォールバックの進捗行（「台本の応答で進めます」）が無いことも確かめる。
- 認証: デモは認証なし。操作者は合成ヘッダー `x-pelway-member-id`・`x-pelway-member-kind` で名乗る。
- 二重起動・共有インスタンス: 起動前に、同じ target の下の `demo-serve` が動いていれば FAIL にして止まり、そのプロセスには触らない（1 章）。接続先は自分の ready 行の `addr` だけで、ほかのポートのインスタンスには要求を送らない。
