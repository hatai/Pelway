# Issue #1160 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `--shard` の選択が `--list` の順序と食い違い、シャードの和が全ファイルにならないか、シャード間でテストが重なり、テストの一部が走らないまたは 2 回走る
  確かめ方: `scripts/tests/script-test.test.sh` のシャードのケース（`n` が 1、2、3、5 のそれぞれで、全シャードの `--list --shard` の出力が選択規則どおりであること、和が `--list` と等しく、重なりがないこと）
- 失敗の筋: `--shard` を付けない実行の対象・順序・失敗の集計が変わり、ローカルの `mise run verify` と `nightly.yml` の `test` ジョブに影響する
  確かめ方: 同テストの `list_exact`、`run_all_pass`、`run_with_failure` のケース
- 失敗の筋: `--shard` の範囲外・形式違いの引数が受け入れられ、0 件の実行で成功したり、`m` が `n` より大きい指定で黙って全体を実行したりする
  確かめ方: 同テストの形式エラーのケース（終了コード 2 で、テストを 1 つも実行しないこと）
- 失敗の筋: 集約ジョブ `mise run verify` が `script-test` の 3 ジョブの結果を読まず、1 つが失敗・打ち切りになっても必須チェックが成功になる
  確かめ方: `scripts/tests/verify-trigger.test.sh` で `Check results` の `run` を結果の組合せで実際に実行し、`success` と `skipped` 以外が 1 つでもあれば終了コード 1 になること
- 失敗の筋: `script-test` の 3 ジョブの起動条件が `test` ジョブと食い違い、ドラフトの PR や Dynamic CI の skip の判定でも走る、または走らずに検査が抜ける
  確かめ方: 同テストで 3 ジョブの `needs` と `if` が `test` ジョブと同じであること
- 失敗の筋: `script-test` の 3 ジョブのステップに `if`・`continue-on-error`・`shell`・`working-directory` が付き、特定のシャードだけ検査が無効化される。3 ジョブが同じシャード番号を指し、一部のテストが誰も実行しない
  確かめ方: 同テストで 3 ジョブの `steps` が固定の形（5 ステップ）と厳密に一致し、`--shard <m>/3` の `<m>` がジョブごとに 1、2、3 であること
- 失敗の筋: `test` ジョブの検査ステップが `verify-test` を呼び続けて `script-test` が 2 回走る、または `mise run test` を呼ばずに cargo のテストが抜ける。docs 系だけの PR で cargo の検査が走る
  確かめ方: 同テストで `test` ジョブの検査ステップの `run` が `mise run test`、`if` が docs 系の判定であること、`mise run verify-test` と `mise run script-test` を呼ぶステップが `test` ジョブに無いこと。`scripts/tests/mise-pin.test.sh` の検査呼び出しの pin。`scripts/tests/trunk-nextest-upload.test.sh` で Trunk upload が検査ステップの後にあること
- 失敗の筋: 割り方・3 ジョブ・キャッシュなしの規則が `docs/dev-environment.md` に書かれず、次の変更で matrix やキャッシュ付きの形に戻される
  確かめ方: 確認の手順の条件として、実装後に `docs/dev-environment.md` の「規約：CI とローカルで同じ検査を行う」と「ジョブ構成」を PR 本文に引用してレビューする（文言を grep で探すテストには置き換えない）

## 失敗の筋（round 1 の最終）

実装前の筋から変わった点: `test` ジョブの検査ステップは、env で docs 系の判定を受け取って分岐する形から、ステップの `if` で省く形になった（ほかの cargo 系ステップと同じ条件）。`script-test` の 3 ジョブは docs 系だけの PR 向けの分岐を持たず、ジョブが起動したら常に走る。集約ジョブは `Check results` の `run` を結果の組合せで実際に実行して確かめる。

- 失敗の筋: `--shard` の選択が `--list` の順序と食い違い、シャードの和が全ファイルにならないか、シャード間でテストが重なる
  確かめ方: `scripts/tests/script-test.test.sh` のシャードのケース（`n` が 1、2、3、5 の全シャード）。選択規則を 1 つずらすと 21 件が失敗することを確認した
- 失敗の筋: `--shard` を付けない実行の対象・順序・失敗の集計が変わる
  確かめ方: 同テストの `list_exact`、`run_all_pass`、`run_with_failure` のケース
- 失敗の筋: `--shard` の範囲外・形式違いの引数が受け入れられる
  確かめ方: 同テストの形式エラーのケース 9 件。引数の検証を外すと 10 件が失敗することを確認した
- 失敗の筋: 集約ジョブが `script-test` の 3 ジョブの結果を読まず、1 つが失敗・打ち切り・結果なしでも必須チェックが成功になる
  確かめ方: `scripts/tests/verify-trigger.test.sh` の `aggregate_*` のケース（`Check results` の `run` を workflow から取り出して実行する）。`run` から 3 ジョブを抜くと失敗することを確認した
- 失敗の筋: `script-test` の 3 ジョブの `needs` と `if` が `test` ジョブと食い違い、ドラフトの PR や Dynamic CI の skip の判定でも走る、または走らずに検査が抜ける
  確かめ方: 同テストの `verify-script-test-N-if` と `verify-script-test-N-needs`。`if` を 1 つ消すと失敗することを確認した
- 失敗の筋: `script-test` の 3 ジョブのステップに `if`・`continue-on-error` が付く、`actions/cache` が復元される、3 ジョブが同じシャード番号を指す
  確かめ方: 同テストの `verify-script-test-N-steps-exact` と `verify-script-test-steps-same`（キーを並べ替えた JSON での厳密一致）。`continue-on-error` の付加・`if` の付加・`actions/cache` の追加・シャード番号の重複をすると失敗することを確認した
- 失敗の筋: `test` ジョブの検査ステップが `verify-test` を呼び続けて `script-test` が 2 回走る、または `mise run test` を呼ばない。`mise` の導入と版の確認が 3 ジョブで抜ける
  確かめ方: `scripts/tests/verify-trigger.test.sh` の `verify-test-verify-*` と `verify-test-no-verify-test-call`、`scripts/tests/mise-pin.test.sh` の検査呼び出しの pin と Setup 必須一覧（`verify.yml:static lint test script-test-1 script-test-2 script-test-3 coverage`）、`scripts/tests/trunk-nextest-upload.test.sh`。`run` を `mise run verify-test` に戻すと 2 本が失敗することを確認した
- 失敗の筋: 集約ジョブの `needs` から `script-test` のジョブが外れる
  確かめ方: `scripts/tests/verify-trigger.test.sh` の `verify-aggregate-needs` と `verify-needs`。`script-test-3` を外すと失敗することを確認した
- 失敗の筋: 割り方・3 ジョブ・キャッシュなしの規則が `docs/dev-environment.md` に書かれない
  確かめ方: PR 本文の「確認方法/検証」に「規約：CI とローカルで同じ検査を行う」と「ジョブ構成」の該当箇所を引用する

## 実装者メモ（round 1）

対象 head: d0513ae5942479e2162f787dd9dc6e1041bfd411

1. 詰まった箇所: `scripts/tests/mise-pin.test.sh`: 検査呼び出しの pin（VTSK）の条件を新しい形に置き換えたとき、閉じ括弧が 1 つ多く、yq が `bad expression, could not find matching ]` で落ちた。このファイルの yq 式は 1 行が 3,000〜60,000 文字で目視では括弧の対応を数えられず、文字列として開き括弧と閉じ括弧を数えて直した。`mise run verify`: この環境では `.agents/skills/verify-pelway/verify-run.test.sh` の 6 項目が失敗する（Issue #692。`/tmp` と `/home` の所有者が uid 65534 に見える）。変更を退避した木でも同じ 6 項目が失敗することを確かめ、`docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」のとおり PR 本文に内訳を書いて `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「`script-test` の 3 ジョブの `steps` は、表示名と `mise run script-test -- --shard <m>/3` の `<m>` の値（1、2、3）だけが違い、ほかは同じである」（Issue #1160 の受け入れ条件）。ジョブの表示名は `steps` の外にあるため、ステップ名は 3 ジョブで同じ `Verify (mise run script-test)` にし、`steps` の違いは `run` の `<m>` だけとした。
3. 仮定と解釈: 3 とおり置いた。(1) 新しい 3 ジョブの Checkout は `test` ジョブと同じ `fetch-depth: 0` にした。`script-test` が git の履歴を必要とするかは確認していないが、検査の中身を変えないために条件を合わせた。浅い clone にすれば数秒縮む可能性があるが、この round では見送った。(2) `--shard` の `<m>/<n>` は、先頭に 0 を持たない 1 以上の整数で `m ≤ n` だけを受理し、それ以外は終了コード 2 にした（`01/03` も誤り）。選ぶファイルが無いシャード（ファイル数より `n` が大きい）は 0 件で成功にした。(3) `mise.toml` は変えないことにした。`mise.toml` のコメント 1 行でもビルドキャッシュのキー（`hashFiles('Cargo.lock', 'mise.toml')`）が変わり、cargo のキャッシュが全部作り直しになるため。Issue に `ready-for-agent` が無いまま着手したのは、hatai がこのスレッドで「実際の並行化まで行って」と直接指示したことを、この Issue の round 1 に限る指示と解釈したため。調査文書（PR #1159）は未マージだが、Issue の関連情報に「main に無いあいだは PR #1159 の差分から読む」とあるとおりに読んで進めた。
4. 足りなかった情報・検証手段: 3 ジョブのファイル数の和と集約ジョブの開始時刻は CI でしか測れない。ローカルでは `mise run script-test -- --shard <m>/3` を 3 つ同時に実行して、34・34・33 ファイル（和 101、`--list` の 101 行と一致）を 228 秒で確認した（失敗は Issue #692 の 1 ファイルのみ）。
5. 改善案: `docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」に、Issue #692 の失敗を 5 秒で切り分けるコマンド（`bash .agents/skills/verify-pelway/verify-run.test.sh` 単体）を書く。`scripts/tests/mise-pin.test.sh` の yq 式は 1 行が長すぎて編集ミスが起きやすいので、式を複数行の変数に分ける。

使ったスキル: implement-issue, write-issue（起票時）, write-pull-request, `.agents/skills/diagnosing-bugs`（Phase 2: verify の失敗の切り分け）, ja-text-communication
