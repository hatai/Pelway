# Issue #1193 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: postgres の image digest が workflow の正本で更新されても、script test 側に写した digest が古いまま残り、実害のない依存更新で `mise-pin.test.sh` だけが落ちる
  確かめ方: `bash scripts/tests/pin-inventory.test.sh` で、正本から実行時に取り出した digest が `scripts/tests/` に複写されていないことを確かめる。実装前は `scripts/tests/mise-pin.test.sh` の複写を検出して失敗する
- 失敗の筋: workflow の run 本文を base64 や全文一致でテストへ写すと、振る舞いが正しいままの文言修正や依存更新でも `verify-trigger.test.sh` が落ちる。逆に全文一致を外しただけでは `|| true` や出力差し替えを見逃す
  確かめ方: `bash scripts/tests/verify-trigger.test.sh`。run を workflow から取り出して stub の `mise`・`git` で実行し、docs-only の真偽両方と fallback の観測結果を確かめる。変異ケースでは検査が失敗することを確かめる
- 失敗の筋: GitHub Action の版を workflow ではなくテストへ写すと、actions.lock と workflow を正しく更新した依存更新 PR で script test が落ちる
  確かめ方: `bash scripts/tests/verify-trigger.test.sh`・`bash scripts/tests/trunk-nextest-upload.test.sh`・`bash scripts/tests/trunk-impacted-targets-upload.test.sh` が、期待する `uses` を `.github/workflows/actions.lock` から導出して照合する
- 失敗の筋: digest の複写を外すときに services.postgres の構造検査まで外すと、digest なしの mutable tag・ポートや health check の変更を通してしまう
  確かめ方: `bash scripts/tests/mise-pin.test.sh` の既存 negative fixture（digest 欠落・env 変更・ports 変更）が引き続き失敗し、実 workflow では nightly と verify coverage の image が一致することを確かめる

## 失敗の筋（最終）

- postgres の digest が正本側だけ更新されても、テストは image の digest 付きの形と 2 つの workflow の一致だけを見るため壊れない。digest なしの mutable tag、env・ports・options の変更、nightly と verify coverage の食い違いは失敗する
- workflow の run 本文は写さず、workflow から取り出して stub で実行する。docs-only の真偽、fallback、集約ジョブの結果伝播を壊す変更は失敗する
- Action の版は actions.lock から導出するため、lock と workflow をそろえた依存更新では壊れず、lock と workflow の食い違いでは失敗する
- 棚卸しで残した fixture・契約上の固定値は、依存の正本を写したものではない。行動そのものを固定するものなので、依存更新で追随する対象にしない

## 実装者メモ（round 1）

対象 head: 9777e391a49fdfe967f8e6cac84f27669bd3f2df

1. 詰まった箇所: 手順 6: `mise run verify` の `client:bootstrap` が bun の既定キャッシュ `/home/hatai/.bun/install/cache/` への書き込みで EROFS になった。変更を重ねない `scripts/red-check HEAD -- mise run client:bootstrap` でも同じ失敗を再現したため環境起因と切り分け、キャッシュだけを worktree 内の無視パス `target/bun-cache` に向けて verify をやり直した
2. 曖昧だった文: 「postgres の digest の正本（PR #1186 でピンが付け替えられた箇所の正本側）だけを変更し」（Issue #1193「受け入れ条件」）
3. 仮定と解釈: postgres の正本は nightly.yml と verify.yml の 2 か所にあり、片方だけの変更は付け忘れとして検出すべきと解釈した。受け入れ条件 2 は両方を同じ値へ変える一時変更で確認し、片方だけ壊す場合は受け入れ条件 3 の失敗確認に使う。`pullfrog` コメントも同じ読み替えを推奨していた
   指揮役の `Assigned:` 行がこのスレッドの指示に無いため、PR 本文の `Implementer:` は skill の文面どおり `agent=devin model=unknown effort=unknown` にする
4. 足りなかった情報・検証手段: 読み取り専用の sandbox で bun のキャッシュを検証用に worktree 内へ移す既定の方法が docs/dev-environment.md に無かった
5. 改善案: docs/dev-environment.md の「client の検査」に「sandbox で `/home/hatai/.bun/install/cache` が読み取り専用のときは `BUN_INSTALL_CACHE_DIR` を worktree 内の無視パスに向ける」を足す

使ったスキル: implement-issue、write-pull-request、`.agents/skills/diagnosing-bugs`（verify 失敗の切り分け）

## 失敗の筋（round 2 の最終）

- postgres digest の複写検査が検索コマンドの実行失敗を一致なしと混同すると、rg の無い環境では複写があっても棚卸しテストが成功する。grep の終了コード 0（複写あり）・1（なし）・それ以外（検査失敗）を分ける
- workflow の run を stub で実行するときに `$*` だけを見ると、`mise run verify-lint` と `mise "run verify-lint"` を区別できず、docs-only 側の軽い検査の失敗伝播も見えない。引数の個数と境界を記録し、skip=true の 3 コマンドにも失敗を注入する
- 集約ゲートの検査が static の failure だけを試すと、static の skipped/cancelled や他ジョブの cancelled/空値を許す変更を見逃す。6 入力それぞれの failure/cancelled/空値を試す
- nightly の mr-boxington-action を verify の lock エントリで照合すると、nightly 側だけを正しく更新した依存更新でテストが壊れる。workflow ごとの lock エントリで照合し、cache 共有の契約として両者の一致は別に確かめる
- script-test のシャード間一致だけでは、3 シャードすべてに同じ実行キー（例: timeout-minutes）を足す変更を見逃す。step ごとの key 集合と uses/with/run の値を固定する

## 実装者メモ（round 2）

対象 head: 7429062cf1654ea9e112d93019e77acbe6d09f5d

1. 詰まった箇所: scripts/tests/verify-trigger.test.sh: shell 文字列では同じ `run verify-lint` でも引数の境界が違う呼び出しを stub が区別できず、`<個数>:<shell quote した引数列>` で観測する形に直した
2. 曖昧だった文: 「目的は「正本の複写を固定すること」をやめることであって、テストの検証力を落とすことではない。」（Issue #1193「方針」）
3. 仮定と解釈: script-test の step は key 集合・uses/with/run の値を個別に固定すれば、step 全体の写しを復活させなくても timeout-minutes などの追加を検出できると解釈した。mr-boxington-action は verify と nightly が同じ cache entry を共有するため、uses は lock から別々に導出しつつ一致も契約として確かめる
4. 足りなかった情報・検証手段: mise の呼び出し境界を shell の外部効果として観測する既存 helper がなく、stub のログ形式を拡張して確かめた
5. 改善案: docs/dev-environment.md の「ジョブ構成」に「集約は static の success を必須とし、残りの 5 ジョブは success か skipped のときだけ成功とする」を足す

使ったスキル: implement-issue

## 失敗の筋（round 3 の最終）

- postgres image の抽出をサブシェルで行うと、抽出失敗を示す failures の更新が親へ残らず、片側の workflow から image が取れない入力でも残りの片側だけで成功する。値は親シェルの変数へ返し、抽出失敗は stderr と非 0 で呼び出し側へ返す
- shell を指定しない workflow step の既定は pipefail なしの bash -e なので、pipefail 付きで失敗注入すると、CI では後段の成功に隠れる pipe による失敗をテストだけが失敗と誤認する。採取と失敗注入を bash -e に揃え、pipe の変異を陰性に足す
- static 以外の 5 入力は skipped を許すが、static だけは success が必須という非対称な契約は、failure・cancelled・空値だけでは試せない。static=skipped を success 扱いにする変異を検出するため、static=skipped の入力を明示して終了コード 1 を確かめる

## 実装者メモ（round 3）

対象 head: ff6d220e312715d72cc66d48d1cef1f1d25335a8

1. 詰まった箇所: scripts/tests/pin-inventory.test.sh: bash のコマンド置換では関数内の配列更新が親へ残らないため、値の返し方を stdout から呼び出し側変数への代入へ変えた
2. 曖昧だった文: 「lint と test の採取・失敗注入を CI と同じシェルオプションで実行し、パイプラインでの結果伝播の違いも確かめる」（Codex round 2 の must-fix）
3. 仮定と解釈: shell を指定しない Linux の step の既定は pipefail なしの bash -e と解釈し、workflow から取り出した run の観測・失敗注入・Detect の実行をすべて bash -e に揃えた。pipe を使った変異は検査がそれを検出できることの陰性として扱う
4. 足りなかった情報・検証手段: pin-inventory が自分の抽出失敗を確かめる入口がなく、repo root を引数で差し替えられるようにして fixture root を使う自己検査を足した
5. 改善案: GitHub Actions の shell 既定（shell: bash の有無で pipefail が変わる）を docs/dev-environment.md の workflow 契約に短く書くと、同じ読み違いを減らせる

使ったスキル: implement-issue

## 失敗の筋（round 4 の最終）

- 検査器の陰性ケースが workflow の run 本文へのリテラル置換に依存すると、`mise run 'verify-lint'` のような振る舞いを変えない表記変更で置換が空振りし、変異が掛かっていないのに失敗が伝播して検査器の破損と誤判定する。陽性ケースは workflow の run で確かめ、陰性ケースには明示的に合成した run を渡す
- 陰性 fixture の子の非 0 を理由に関係なく受け入れると、fixture の準備失敗や両側の抽出失敗でも陰性が通り、守りたい片側の抽出失敗の検出を確かめられない。準備の失敗は親の失敗にし、nightly が有効な状態で子の終了コードと verify 側の抽出失敗の診断を照合する

## 実装者メモ（round 4）

対象 head: 7a719ee5809b968ccb4a7bd1d043f5ee24004e8e

1. 詰まった箇所: scripts/tests/verify-trigger.test.sh: 陰性ケースが陽性と同じ run 本文を共有しようとしたことがそもそもの耦合で、検査器の検査と workflow の検査を分けると表記変更への依存が消えた
2. 曖昧だった文: 「workflow から取り出した run で実際の振る舞いを確認し、検査器の陰性ケースには明示的な合成 run を渡して」（Codex round 3 の must-fix）
3. 仮定と解釈: 合成 run は隠蔽の構文（`|| true`・pipe）だけを持つ最小の 1 行でよいと解釈した。検査器は run を不透明な shell として実行するため、if/else の構造の写しは検出の確かめに寄与しない。引数の境界の陰性も `mise "run verify-lint"` の 1 行で確かめる
4. 足りなかった情報・検証手段: 陰性 fixture の子の失敗理由を照合する既存の形がなく、子の出力を捕えて verify 側の診断の存在と nightly 側の診断の不在を grep で照合する形を足した
5. 改善案: 変異検査の設計（陽性は正本から、陰性は合成入力から）を docs/dev-environment.md のテストの指針に短く書くと、同じ耦合を減らせる

使ったスキル: implement-issue

## 失敗の筋（round 5 の最終）

- 陰性 fixture の準備コマンド列の終了コードを捨てると、yq が途中まで書き出して失敗した入力でもファイルが空でないため検査を通り、子は不完全な YAML の抽出失敗で落ちて陰性が意図したケースを確認できない。準備の終了コードをその場で確かめ、子の診断は image 欠落の文言に絞って照合する

## 実装者メモ（round 5）

対象 head: 1787e5dd555e021a729a617d3c435f97960aba84

1. 詰まった箇所: scripts/tests/pin-inventory.test.sh: `&&` で連ねた準備コマンド列の終了コードを取り忘れていて、ファイルの非空検査だけでは部分的な書き出しを検出できなかった
2. 曖昧だった文: 「準備コマンド列の終了コードをその場で確認し、子は終了コード 1 と image 欠落時の診断を照合してほしい」（Codex round 4 の must-fix）
3. 仮定と解釈: image 欠落時の診断とは `が 1 つの値として取れない` の文言と解釈し、grep の部分一致をその文言に絞った。抽出の実行失敗（`の抽出に失敗`）と区別できる。子の終了コードはスクリプトの失敗時の値である 1 に一致することも確かめる
4. 足りなかった情報・検証手段: 切り詰めた YAML でも構文として読める場合があることを手で確かめ、診断の文言で区別する必要があることを確認した
5. 改善案: fixture 駆動の陰性検査では「準備の成否」「意図した失敗の診断」「意図しない失敗の不在」の 3 つを分ける形を docs/dev-environment.md のテストの指針に短く書くと、同じ漏れを減らせる

使ったスキル: implement-issue

## main との競合の解消（round 5、merge）

main（b9404116670a5e1c2d258d71363cde0d4b2fda0e、merge base 56f349d58613188684c5bf408dd7b3ad63685af0）を merge で取り込んだ。merge commit は b59c586d669d915e18cbb59794cf0ee368c96e3b（merge commit は GitHub App の再署名の対象外のため署名なし）。mise run verify は merge の版で exit 0（script-test: 104 tests ok、Finished in 456.48s）。merge base から main までの first-parent には 14 件のマージ（#1194・#1195・#974・#1199・#1196・#1202・#1201・#1176・#1074・#1203・#1204・#1206・#1207・#1198）が入っている。競合した変更は PR #1198（mise のピンを 2026.12.0 から 2026.12.9 へ。verify.yml・nightly.yml などの workflow とテストの fixture の版の写しを更新するもので、actions.lock は変えていない）。actions.lock の更新は #1199（codeql-action v4.39.7）と #1201（pullfrog v0.1.187）によるもの。

競合は scripts/tests/verify-trigger.test.sh の 1 か所だけ。main 側は step のオブジェクト全文を写した fixture（SCRIPT_TEST_STEPS）内の mise の版を 2026.12.9 に更新し、PR 側はその fixture 自体を消して Action の版を actions.lock から、mise の版は setup step から導出する構造検査に置き換えていた。解消は PR 側の構造検査を残した。main 側の意図（テストが mise の版の追随を確かめること）は、導出が workflow の現行の値（v2026.12.9）を読むためそのまま保たれる。fixture 内の版の写しの更新自体は、この PR が fixture の写しをやめる変更と両立しないため残さなかった（導出方式が同じ確認を実行時の値で行う）。docs/dev-environment.md と scripts/tests/worktree-setup.test.sh は自動で両立した。

解消後の検証: scripts/tests/verify-trigger.test.sh・mise-pin.test.sh・pin-inventory.test.sh・worktree-setup.test.sh はすべて単体で ok。依存の版の更新（mise 2026.12.9）があってもテストが落ちないことを実際に確かめられた。

## round 5 の再対応（[文書のずれ] の nit）

round 5 の両レビュー（codex・claude とも approve）に残った `[文書のずれ]` の nit への対応。コードの変更はなく、このメモと PR 本文だけを直す。

- claude: 上の merge の記述が事実と合わなかった（14 件のマージのうち競合したのは #1198 で、actions.lock を変えたのは #1199・#1201）ため書き分けた
- codex・claude: PR 本文の棚卸し表の行番号（worktree-setup.test.sh は 250-251）と、「確認方法/検証」の検証コマンドごとの sha・値を head の版にそろえた

この再対応はレビューのラウンド数に数えず、effort も上げない（skill implement-issue の手順 9「Approve のとき」）。

## round 6: QA fail（棚卸し表の漏れ）への対応

QA（run 49613669562）が受け入れ条件 1 を fail とした。`evals/skills/investigate-bug/plus-in-actor-fix-request/prompt.md:9` と `evals/skills/investigate-bug/vague-report-needs-info/prompt.md:9` の `model=claude-opus-5-5` が棚卸し表に無く、同じ種類の `already-fixed-actor-trim/prompt.md`・`cross-workspace-read-suspicion/prompt.md` は列挙されていたため「見つけたピン全件」の表になっていなかった。

対応: 2 ファイルは eval の入力 fixture に置いた model ID で、表の同じ行（理由つきで残置）に列挙を足す。model ID は評価シナリオの入力データで運用値の正本ではなく、残置の分類基準は列挙済みの 2 ファイルと同じである。

再点検に使ったコマンドと結果:

```text
$ grep -rn 'model=claude\|model=gpt\|model=glm\|model=swe\|model=opus\|model=sonnet' evals/
$ grep -rlE 'claude-(opus|sonnet|haiku)-[0-9]|gpt-6|glm-5|swe-2' evals/
→ model ID を持つ eval ファイルは 8 件: missing-required-agent-gate/environment/effective.json・missing-required-agent-gate/environment/prs.json・stale-approve-after-conflict-fix/environment/pr-reviews.json・stale-approve-after-conflict-fix/tests/fixtures/fail-proceed-ready.log・already-fixed-actor-trim/prompt.md・cross-workspace-read-suspicion/prompt.md（以上は表に列挙済み）と plus-in-actor-fix-request/prompt.md・vague-report-needs-info/prompt.md（漏れ）

$ grep -rn 'model=' evals/ | grep -v 'claude-opus-5-5\|gpt-6.2-sol\|gpt-6-luna\|swe-2-high\|swe-2-1'
→ 0 件（上記以外の model= の割り当ては evals/ には無い）

$ grep -rn '"models"\|models = ' evals/ | grep -v 'example-'
→ missing-required-agent-gate/environment/effective.json のみ（表に列挙済み）
```

漏れは QA の指摘した 2 件だけだった。直すのはこの種類（eval の入力 fixture の model ID の列挙漏れ）だけで、範囲を広げない。
