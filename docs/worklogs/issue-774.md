# Issue #774 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `bun check` の出力から診断でない行を拾い、エラー件数を多くまたは少なく数える。
  確かめ方: `client/scripts/type-ratchet.test.ts` の診断行の解析のテスト。`bun test` で、stdout の tsc 形式の行だけを数え、同一行を重複除去し、形式外の stdout を失敗にすることを確かめる。
- 失敗の筋: 既存の基準値よりエラーが増えてもラチェットが成功する。
  確かめ方: `client/scripts/type-ratchet.test.ts` の増加時の失敗のテストと、受け入れ条件の確認で実際の client コードへ一時的に TS4111 を 1 件足して `mise run client:type-ratchet` が失敗することを確かめる。
- 失敗の筋: エラーが減ったときに自動で基準値が下がり、減少のレビューができない。
  確かめ方: `client/scripts/type-ratchet.test.ts` の未更新の減少で失敗するテスト。更新コマンドだけが基準値を書き換えることを確かめる。
- 失敗の筋: 更新コマンドが改善と悪化の両方を書き込み、悪化を自動で承認する。
  確かめ方: `client/scripts/type-ratchet.test.ts` の混合時の更新のテスト。改善分だけが書き込まれ、悪化が残る限り終了コードが失敗であることを確かめる。
- 失敗の筋: 将来のオプション追加で、現在エラー 0 件のオプションまで基準値に入り、tsconfig で直接有効化する運用と衝突する。
  確かめ方: `client/scripts/type-ratchet.test.ts` の `--add` のテスト。1 件以上では追加され、0 件では拒否されることを確かめる。
- 失敗の筋: mise の依存が順序どおりに配線されず、verify からラチェットが回らない、または bootstrap 前に実行される。
  確かめ方: `client/scripts/type-ratchet.test.ts` の mise の依存構造のテストと、`mise tasks deps verify-static` の出力、`mise run verify` の終了コード。
- 失敗の筋: `bun check` 自体の失敗や出力形式の変化をエラー 0 件と読み違え、ラチェットが黙って通る。
  確かめ方: `client/scripts/type-ratchet.test.ts` の形式外 stdout と検査器失敗のテスト。診断が無い非ゼロ終了と、診断行に見えない stdout を失敗にすることを確かめる。

## 失敗の筋（最終）

- 失敗の筋: `bun check` の stdout の形式が変わったとき、診断を読み落としてエラー 0 件と扱う。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「stderr の要約のような形式外の stdout は受け付けない」「検査器が診断を出さずに失敗したときは fail closed にする」に加え、終了コード 1 で stdout が空・GitHub Actions の注釈だけの組を検査と更新の両方で確かめる 4 件のテスト。分岐を一時的に無効化した mutation では 4 件が失敗し、元に戻すと 21 件すべてが成功することを確かめる。
- 失敗の筋: project references をたどった出力で同じ診断行が複数回出て、負債を実際より多く数える。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「stdout の診断行だけを数え、同一行は 1 件にする」。
- 失敗の筋: 増えたエラーを検出できず、ラチェットが成功する。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「検査で増えていたら失敗し、基準値を書かない」と、`apps/desktop/src/main/index.ts` に一時的な TS4111 を足して実行した `mise run client:type-ratchet` の終了コード 1。
- 失敗の筋: 減ったエラーを検査時に自動で承認し、レビューで減少が見えない。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「検査で減っていても更新するまでは失敗し、基準値を書かない」。
- 失敗の筋: 更新時に悪化分まで基準値へ書き込む。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「更新は悪化分を書かず、改善を書いても悪化が残れば失敗する」。
- 失敗の筋: verify の依存配線が外れ、ラチェットが検査経路から回らない。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「client:type-ratchet が bootstrap と client:verify の間に入り、verify-static から回る」と `mise tasks deps verify-static` の出力。
- 失敗の筋: GitHub Actions で `bun check` が同じ診断を workflow command としても出し、形式外行としてラチェットが止まる、または注釈行を別件として数える。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「GitHub Actions の注釈行は tsc 形式の重複として読み飛ばす」「GitHub Actions の注釈行だけでは診断件数にしない」と、`GITHUB_ACTIONS=true node scripts/type-ratchet.ts` の終了コード 0。
- 失敗の筋: 基準値の位置にシンボリックリンクがあり、更新・追加コマンドが作業ツリー外のファイルを上書きする。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「読み取りはシンボリックリンクを拒否し、リンク先を読まない」「書き込みはシンボリックリンクを拒否し、リンク先と一時ファイルを残さない」。リンク先の内容が変わらないことと、一時ファイルが残らないことを確かめる。

## 失敗の筋（round 5 の最終）

- 失敗の筋: 2 つの更新・追加が同じ基準値を読み、後の書き込みが先に確定した変更を消す。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「読み取り後に基準値が変わった書き込みは上書きせず、先の変更を残す」と「書き込みは既存のロックの解除を待ってから進む」。前者は先に確定した内容が残ることを、後者はロックのあるあいだ子プロセスが書き込まず、解除後に書き込むことを確かめる。
- 失敗の筋: lstat と open の間に基準値のパスが名前付きパイプへ差し替わり、読み取りが writers を待って止まる。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「通常ファイルの確認後に名前付きパイプへ変わっても待たずに拒否する」。`O_NONBLOCK` を外す mutation ではこの試験が timeout で失敗することを確かめる。

## 失敗の筋（round 6 の最終）

- 失敗の筋: 更新プロセスがロックファイルを作ったあと強制終了し、残ったファイルのため後続の更新と追加が毎回 timeout する。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「ロックファイルが残っていても flock されていなければ書き込める」。残ったファイルが flock されていなければ書き込めることを確かめる。
- 失敗の筋: 書き込みの最中ではないが別のプロセスが flock を持ち、後の書き込みが解除を待たずに進む。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「書き込みは flock の解除を待ってから進む」。flock を持つプロセスがいるあいだ子プロセスが書き込まず、解除後に書き込むことを確かめる。
- 失敗の筋: `O_NOFOLLOW` がない環境でフラグが 0 に落ち、基準値のシンボリックリンクをたどって読む。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「O_NOFOLLOW がない環境では読み取りを中止する」。子プロセスで `constants.O_NOFOLLOW` を消し、通常ファイルでも読み取りを中止することを確かめる。

## 失敗の筋（round 7 の最終）

- 失敗の筋: 通常ファイルであることを確認してから開くまでの間に、基準値のパスが名前付きパイプへ切り替わり、`O_NONBLOCK` が無いと読み取りが待ち続ける。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「通常ファイルの確認後に名前付きパイプへ変わっても待たずに拒否する」。開く直前の hook で通常ファイルを名前付きパイプへ切り替え、`O_NONBLOCK` を外す mutation ではこの試験が timeout で失敗することを確かめる。
- 失敗の筋: 基準値の照合から rename での置き換えまでの間に flock が外れ、同じ基準値を読んだ 2 つの更新が両方とも照合を通って後の書き込みが先の変更を消す。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「照合から置き換えまで flock を保持し、先に確定した変更を残す」。置き換え直前で止まっているあいだ外部から flock を取れないこと、その間に別の書き込みが進まないこと、解除後は先の変更が残ることを確かめる。照合前に flock を外す mutation ではこの試験が失敗することを確かめる。
- 失敗の筋: flock 保持の試験が途中で失敗し、後片付けが待機ループの子シェルを残す。
  確かめ方: `client/scripts/type-ratchet.test.ts` の flock 保持の試験で `flock -F` を使い、finally では解除ファイルを作ってから保持プロセスの終了を待って一時ディレクトリを消す。

## 失敗の筋（round 8 の最終）

- 失敗の筋: エージェントの環境変数（AGENT・CLAUDECODE・REPL_ID）があると `bun check` が `<error ...>` タグ付きの出力に切り替わり、ラチェットが tsc 形式として読めず verify で失敗する。
  確かめ方: `client/scripts/type-ratchet.test.ts` の「エージェント環境でも --no-pretty を付けて tsc 形式を使う」。3 つの環境変数それぞれで、偽の `bun` が `--no-pretty` のない呼び出しにタグ付き出力を返しても、実際のコマンドが `--no-pretty` を付けることを確かめる。

## 実装者メモ（round 1）
対象 head: 56f613e978b0cea74027af3dbe1c01805a64fd23
1. 詰まった箇所: 手順 4 / `client/scripts/type-ratchet.ts`: tsc の複数行診断の字下げ行を形式外として扱いすぎ、初回の実機確認が fail closed で止まった。頭の行だけを数え、字下げの続き行は件数に入れない形にした。
2. 曖昧だった文: 「`mise run verify` から回る → `mise tasks deps verify`」（Issue #774 の「受け入れ条件」）
3. 仮定と解釈: verify の構造は変えず、hatai の決定どおり `verify-static` の依存と `mise run verify` の成功を証拠にした。`bun check` の診断は client/ からの相対パスで出る前提にし、診断の続き行は字下げ行として読み飛ばし、頭の行だけを数える解釈にした。
4. 足りなかった情報・検証手段: 複数行診断を安定して出す実機入力は既存コードに無かったため、`TS2322` の実出力で字下げ行の形を確かめた。
5. 改善案: `docs/superpowers/specs/agent-team.md` の「実装担当」に「テストを先に書くときは、検査対象の出力が複数行になる既存例を実機で先に確かめる」と足す。
6. 詰まった箇所: CI の static ジョブ / `client:type-ratchet`: GitHub Actions では `bun check` が同じ診断を workflow command（`::error file=...`）としても出し、最初の実装が形式外行として fail closed で止まった。tsc 形式の行だけを件数にし、注釈行は重複として読み飛ばす形にした。注釈行だけでは件数にしない。
使ったスキル: implement-issue、write-pull-request、brainstorming、grilling
## 実装者メモ（round 2）
対象 head: b40c085eaf51ef1179065607465d802ceac0ab8f
1. 詰まった箇所: 手順 9 / claude の must-fix: 終了コード 1 で診断 0 件を fail closed にする分岐に対応する試験が無く、既存の終了コード 2 の試験は別の分岐だけを通っていた。stdout が空の場合と GitHub Actions の注釈だけの場合を、検査と更新の両方で試験に足した。
2. 曖昧だった文: claude のレビューの nit の `[文書のずれ]`（PR #867 のレビュー本文）
3. 仮定と解釈: 実装の分岐自体は正しく、欠けていたのは退行を検出する試験だと解釈した。production code は変えず、分岐を一時的に無効化した mutation で新しい 4 件の試験が失敗することを確かめた。`[文書のずれ]` は request-changes のレビューと approve のレビューの両方にまたがるため、ADR 0014 と `docs/client-ui-testing.md` の両方を直した。
4. 足りなかった情報・検証手段: 終了コード 1 で診断 0 件の失敗は実機では再現しにくいため、検査器の結果を差し替える単体試験と mutation で確かめた。
5. 改善案: 安全 gate の分岐を足すときは、実装と同じ PR でその分岐だけを無効化した mutation が落ちることを確かめる手順を `implement-issue` に足す。
6. 詰まった箇所: 手順 6 / `mise run verify`: 新しい RustSec advisory（RUSTSEC-2026-0620、`curve25519-dalek`）で `deny-check` が失敗した。`scripts/red-check origin/main -- mise run deny-check` でも同じ失敗が再現したため、この round の変更とは無関係と判断し、`deny.toml` の security policy はこの PR で変えずに進める。
使ったスキル: implement-issue、write-pull-request、receiving-code-review
## 実装者メモ（round 3）
対象 head: bc36616cc382e135903b2530002328b5bde98ed2
1. 詰まった箇所: 手順 9 / codex の security must-fix: 基準値の読み取りと書き込みがシンボリックリンクをたどり、作業ツリー外のファイルを上書きできた。読み取りは通常ファイルに限定し、書き込みは同じディレクトリの一時ファイルから rename で置き換える形にした。
2. 曖昧だった文: codex の nit の `[文書のずれ]`（PR #867 のレビュー本文）
3. 仮定と解釈: 攻撃者はリポジトリや作業ツリーにリンクを持ち込めるが、開発者のコマンド実行を待つだけと解釈した。rename はリンク先ではなくリンク自体を置き換えるため、既存リンクの拒否と atomic な置き換えを併用する。`pin-project-lite` の yank は Issue #993 の対象であり、この PR では直さない。
4. 足りなかった情報・検証手段: 実際のクライアント検査では symlink を入れられないため、一時ディレクトリに client/ の外を指すリンクを作る単体試験で、読み取り拒否・書き込み拒否・リンク先の不変・一時ファイルの除去を確かめた。
5. 改善案: ファイルを読み書きする開発者向けコマンドのレビュー観点に、「固定パスでも symlink と置き換え方法を確かめる」を足す。
6. 詰まった箇所: 手順 6 / `mise run verify`: main を取り込むと RUSTSEC-2026-0620 は解消したが、新たに `pin-project-lite` 0.2.17 の yank で `deny-check` が失敗した。`scripts/red-check origin/main -- mise run deny-check` でも再現し、Issue #993 に切り分けられているため、この PR では `Cargo.lock` を変えない。
使ったスキル: implement-issue、write-pull-request、receiving-code-review
## 実装者メモ（round 4）
対象 head: 48b2c9c334a54bd8d65b59eaf630f875a2ca1ec5
1. 詰まった箇所: 手順 6 / `mise run verify`: main 取り込み後の最初の 2 回は、無関係に見える `pelway-llm::gateway` の 2 件と `script-test` の SIGTERM で止まった。10 分待って負荷が下がってからの 1 回は skip なしで通った。
2. 曖昧だった文: 「`mise run verify` が失敗したらコミットしない。直してからやり直す。」（`.agents/skills/implement-issue/SKILL.md` の手順 6）
3. 仮定と解釈: 並行するほかの verify による負荷で落ちた可能性はあるが確定ではないと解釈し、開発リードの指示どおり再実行は 1 回だけに限った。merge コミットは署名付け替えできないため、署名なしのまま push する。
4. 足りなかった情報・検証手段: SIGTERM の送信元を示す記録が無く、負荷由来かどうかを確かめる計測は取れなかった。
5. 改善案: `docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」に「再実行を許す回数と、SIGTERM 時に残すログ」を足す。
使ったスキル: implement-issue、write-pull-request、diagnosing-bugs
## 実装者メモ（round 5）
対象 head: このメモを含む commit
1. 詰まった箇所: 手順 9 / codex の security must-fix: 別々の更新が同じ基準値を読むと後の書き込みが先の変更を消し、lstat と open の間に名前付きパイプへ差し替えると読み取りが待ち続けた。書き込みの直前にロックの内側で原文を照合し、開くときは O_NONBLOCK を付けた。
2. 曖昧だった文: 「追加と更新を共通の方法で直列化するか、読み取り後に基準値が変わった場合は上書きせず再実行を求めてください。」（PR #867 の codex レビュー本文）
3. 仮定と解釈: 計測の間までロックを持つ必要はなく、悪意ある同じユーザーより開発者の操作が重なった場合を主な対象にすると解釈した。書き込みの短い区間だけをロックし、先に確定した変更があるときは後の実行を失敗にして再実行を求める方式にした。
4. 足りなかった情報・検証手段: Node には flock の同期 API が無く、実際の 2 プロセス競合を決定的に作りにくかった。ロックを事前に置いて子プロセスが待つこと・解除後に書き込むことを確かめた。O_NONBLOCK を外す mutation で名前付きパイプの試験が timeout になると記録したが、後の round 7 で、その試験は lstat で先に拒否するため flag を確かめていないと分かった。
5. 改善案: `docs/agents/implement-issue-details.md` のファイルを書き換える開発者向けコマンドの観点に、「開くときは種別の差し替えで待たないか、書き込みの直前に読み取り後の変更を確かめるか」を足す。
使ったスキル: implement-issue、write-pull-request
## 実装者メモ（round 6）
対象 head: このメモを含む commit
1. 詰まった箇所: 手順 9 / codex の security must-fix: 排他作成のロックファイルは強制終了で残り、後続が毎回 timeout した。`O_NOFOLLOW` が無い環境では 0 に落ち、symlink をたどって読めた。flock を fd に掛け、O_NOFOLLOW が無いときは読み書きを止める形にした。
2. 曖昧だった文: 「プロセスの終了時に解放されるロックを使うか、稼働中の処理と競合せずに復旧できる手順を用意してください。」（開発リード経由の codex run 7372689264）
3. 仮定と解釈: このリポジトリの開発環境では util-linux の `flock` を使えると解釈した。ロックファイルは残してよい状態ファイルではなく、flock が付く対象の永続ファイルとし、git には載せない。
4. 足りなかった情報・検証手段: Node には flock の同期 API が無い。`flock <fd>` が子プロセスの終了後も親の持つ同じ open file description にロックを残すことを小さな probe で確かめ、flock 保持中は待ち、残ったロックファイルだけでは待たない試験にした。`O_NOFOLLOW` の無い環境は子プロセスで constants を書き換えて再現した。
5. 改善案: ファイルを書き換える開発者向けコマンドのレビュー観点に、「ロックの持ち主が死んだときに回復するか」「プラットフォーム依存フラグが無いときに fail closed か」を足す。
使ったスキル: implement-issue、write-pull-request、receiving-code-review
## 実装者メモ（round 7）
対象 head: このメモを含む commit
1. 詰まった箇所: 手順 9 / codex の must-fix: 名前付きパイプの試験は lstat で先に拒否するため O_NONBLOCK を確かめず、ロックの試験は照合から置き換えまでの保持を確かめなかった。試験の後片付けも待機ループを残しうる形だった。開く直前と置き換え直前に試験用 hook を足し、競合を決定的に作った。
2. 曖昧だった文: 「照合から置き換えまでロックが保持され、先に確定した変更が残ることを試験で確かめてください。」（開発リード経由の codex run 7373766346）
3. 仮定と解釈: 外部から見える振る舞いだけではミリ秒の critical section を決定的に挟めないため、本番では省略される同期 hook を境界にだけ足すのは妥当と解釈した。hook を使わない通常の呼び出しでは挙動を変えない。
4. 足りなかった情報・検証手段: `O_NONBLOCK` を外す mutation では新しい race 試験だけが失敗した（30 pass / 1 fail、子プロセスの timeout）。照合前に `flock -u` でロックを外す mutation では「照合から置き換えまで flock を保持し、先に確定した変更を残す」だけが失敗した（30 pass / 1 fail）。`flock -F` を使うと保持プロセス自体が待機ループになるため、終了を待ってから一時ディレクトリを消せることを確かめた。
5. 改善案: 並行処理の試験を書くときは、sleep だけでなく critical section の境界を固定できる小さな hook か probe を入れ、退行 mutation が落ちることを確かめる。
使ったスキル: implement-issue、write-pull-request、receiving-code-review
## 実装者メモ（round 8）
対象 head: このメモを含む commit
1. 詰まった箇所: QA / 受け入れ条件 5: `bun check` は AGENT・CLAUDECODE・REPL_ID のある環境で `<error ...>` タグ付き出力に変わり、ラチェットが読めずエージェント環境の verify で失敗した。`--no-pretty` を付けて出力形を固定した。
2. 曖昧だった文: 「出力の形が環境変数に左右されないことを固定するテストを足す」（開発リードの QA 不合格対応）
3. 仮定と解釈: QA が AGENT=1 で確認した `--no-pretty` の効果を採用し、3 つの環境変数は同じ切り替えの入り口と解釈した。偽の `bun` はフラグが無いときだけタグ付き出力を返し、テストがフラグの有無を直接確かめる形にした。
4. 足りなかった情報・検証手段: 実機の `bun` で 3 つの環境変数すべてを再現する前に、テストが先に失敗することを偽の `bun` で確かめた（31 pass / 1 fail）。修正後は 32 pass / 0 fail、`AGENT=1 node scripts/type-ratchet.ts` は exit 0 で `type-ratchet: 基準値どおりです` だった。テスト追加時に `process.env.PATH` の TS4111 を足したため、ラチェットどおり `process.env["PATH"]` に直した。
5. 改善案: 外部コマンドの出力を構文解析するときは、環境で変わる装飾を切るフラグを最初に調べ、出力形を固定する統合試験を足す。
使ったスキル: implement-issue、write-pull-request、receiving-code-review
