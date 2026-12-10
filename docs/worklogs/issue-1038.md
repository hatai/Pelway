# Issue #1038 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: docs 系だけの差分でも lint・test が cargo の依存取得・コンパイル・検査を実行し、docs だけの PR で無駄なビルド時間が残る
  確かめ方: `scripts/tests/docs-only-changes.test.sh` が docs 系パスだけの入力で `skip=true` を返すこと、および workflow の lint・test の cargo 系ステップに skip 条件があることを yq で確かめる
- 失敗の筋: 判定が順アプローチや広すぎる一致になり、`crates/`・`Cargo.toml`・`scripts/`・`.github/` などを含む PR を誤ってスキップし、Rust の検査が抜ける
  確かめ方: 同テストでコード・構成パスを含む入力が `skip=false` になること、未知パスでも false に倒れること
- 失敗の筋: リネームや削除で古いパスを見落とし、Rust のコードを消す・移す変更を docs 系だけと誤認する
  確かめ方: 一時 git リポジトリでリネーム・削除を作り、`git diff --name-status -z` ベースの判定が false になることを確かめる
- 失敗の筋: pull_request 以外（main・trunk-merge/** への push、手動実行）でもスキップが効き、キューや main の検証が抜ける
  確かめ方: 同テストで event が `push`・`workflow_dispatch` のときに docs 系だけでも `skip=false` になること
- 失敗の筋: ジョブ全体を skipped にすると、公式ドキュメントどおり needs 先も skipped になり、必須チェック `mise run verify` が成功で返らない
  確かめ方: workflow を静的に読み、lint・test のジョブ自体は起動したまま cargo 系ステップだけを条件で抜けること、verify 集約ジョブの `needs` と `if: always()` を `scripts/tests/verify-trigger.test.sh` で確かめる
- 失敗の筋: skip 条件が付いていない cargo 系ステップが残り、docs 系だけの PR でコンパイルが走る
  確かめ方: `scripts/tests/verify-trigger.test.sh` で lint・test の mise 導入・依存取得・検証・アップロードの各ステップに docs-only 判定の条件があることを確かめる
- 失敗の筋: どのパスが docs 系かの規則がスクリプトと `docs/dev-environment.md` で食い違い、運用者が逆アプローチを読み取れない
  確かめ方: 確認の手順の条件として、実装後に `docs/dev-environment.md` の該当節と `scripts/ci-docs-only-changes` のパターンを PR 本文に引用してレビューする（wording pin のテストには置き換えない）

## 失敗の筋（round 1 の最終）

実装前の筋から変わった点: lint・test のジョブは起動したまま cargo 系ステップだけを抜く形になったため、mise 導入・バージョン確認・trust（docs-only 経路の fmt-check・toolchain-check・hk-validate・script-test の土台）と検証のステップには skip 条件が無い。skip 条件が付くのはネイティブ依存の導入・cargo のキャッシュ復元・依存 fetch・Trunk upload だけ。

- 失敗の筋: docs 系だけの差分でも lint・test が cargo の依存取得・コンパイル・検査を実行し、docs だけの PR で無駄なビルド時間が残る
  確かめ方: `scripts/tests/docs-only-changes.test.sh` が docs 系パスだけの入力で `skip=true` を返すこと、`scripts/tests/verify-trigger.test.sh` で lint・test の cargo 系ステップ（ネイティブ依存・cargo キャッシュ・依存 fetch）と Trunk upload に `steps.docs_only.outputs.skip != 'true'` の条件があること
- 失敗の筋: 判定が順アプローチや広すぎる一致になり、`crates/`・`Cargo.toml`・`scripts/`・`.github/` などを含む PR を誤ってスキップし、Rust の検査が抜ける
  確かめ方: 同テストでコード・構成パスを含む入力が `skip=false` になること、未知パスでも false に倒れること
- 失敗の筋: リネームや削除で古いパスを見落とし、Rust のコードを消す・移す変更を docs 系だけと誤認する
  確かめ方: 一時 git リポジトリの `git_delete_code_false`・`git_rename_code_to_docs_false`
- 失敗の筋: pull_request 以外（main・trunk-merge/** への push、手動実行）でもスキップが効き、キューや main の検証が抜ける
  確かめ方: 同テストで event が `push`・`workflow_dispatch` のときに docs 系だけでも `skip=false` になること
- 失敗の筋: ジョブ全体を skipped にすると、公式ドキュメントどおり needs 先も skipped になり、必須チェック `mise run verify` が成功で返らない
  確かめ方: `scripts/tests/verify-trigger.test.sh` で lint・test のジョブ自体は起動したまま cargo 系ステップだけを条件で抜けること、verify 集約ジョブの `needs` と `if: always()` を確かめる
- 失敗の筋: どのパスが docs 系かの規則がスクリプトと `docs/dev-environment.md` で食い違い、運用者が逆アプローチを読み取れない
  確かめ方: 実装後に `docs/dev-environment.md` の該当節と `scripts/ci-docs-only-changes` のパターンを PR 本文に引用してレビューする（wording pin のテストには置き換えない）

## 失敗の筋（round 2 の最終）

round 1 の最終から変わった点: 判定の対象は `base...head` だけでなく、CI が checkout したマージ結果とその第 1 親の差分も含む（どちらかでも許可範囲外ならフル実行）。判定 script は workflow が base 側の版を `git show` で取り出して実行する。

- 失敗の筋: docs 系だけの差分でも lint・test が cargo の依存取得・コンパイル・検査を実行し、docs だけの PR で無駄なビルド時間が残る
  確かめ方: `scripts/tests/docs-only-changes.test.sh` が docs 系パスだけの入力で `skip=true` を返すこと、`scripts/tests/verify-trigger.test.sh` で lint・test の cargo 系ステップ（ネイティブ依存・cargo キャッシュ・依存 fetch）と Trunk upload に `steps.docs_only.outputs.skip != 'true'` の条件があること
- 失敗の筋: 判定が順アプローチや広すぎる一致になり、`crates/`・`Cargo.toml`・`scripts/`・`.github/` などを含む PR を誤ってスキップし、Rust の検査が抜ける
  確かめ方: 同テストでコード・構成パスを含む入力が `skip=false` になること、未知パスでも false に倒れること
- 失敗の筋: リネームや削除で古いパスを見落とし、Rust のコードを消す・移す変更を docs 系だけと誤認する
  確かめ方: 一時 git リポジトリの `git_delete_code_false`・`git_rename_code_to_docs_false`
- 失敗の筋: 判定が `base...head` の差分だけを読み、base 側でパスが移動したあと PR の編集がマージ時に移動先へ反映されると、CI が検査するマージ結果に許可範囲外の変更があっても clippy と nextest を省く
  確かめ方: `git_diverged_rename_false`（移動先がコード側なら false）・`git_diverged_docs_true`（移動先が docs のままなら true）・`git_merge_not_merge_false`・`git_merge_parent_mismatch_false`（マージ結果を証明できない形では full に倒す）
- 失敗の筋: PR 投稿者が判定 script を `skip=true` 固定に変える差分とコードの差分を同じ PR に積んで、cargo の検査を抜ける
  確かめ方: `scripts/tests/verify-trigger.test.sh` で workflow が base 側の版を `git show` で取り出して実行し、PR 側の版を直接実行しないことを pin する
- 失敗の筋: `skip=false` のとき従来の検査（verify-lint・verify-test）が動かない、または判定結果が分岐につながっていない
  確かめ方: `scripts/tests/verify-trigger.test.sh` で両ジョブの run に `mise run verify-lint` / `mise run verify-test` と分岐の `if` があること、および代替側（fmt-check・hk-validate・script-test）があることを pin する
- 失敗の筋: 判定できない入力（base・head の sha が無い・解決できない・diff を測れない）でジョブが成功し、集約チェックが緑になる
  確かめ方: 終了コード 2・stdout 空を pin するテスト（`missing_args_exit2`・`bad_sha_exit2` など）。マージ結果がマージコミットでない・親が食い違う場合は fail ではなく full 実行に倒すことを `git_merge_not_merge_false`・`git_merge_parent_mismatch_false` で pin する
- 失敗の筋: typechange など `A`・`M`・`D`・`R`・`C` 以外の status を通常パスとして誤認し、docs の symlink 経由で検査を抜ける
  確かめ方: `git_typechange_false`
- 失敗の筋: copy の扱いを誤り、コード側への copy を見落とす、または docs 側への copy を過剰に full に倒す
  確かめ方: `git_copy_docs_to_code_false`・`git_copy_code_to_docs_true`（copy は検出しない。copy 先は必ず追加として差分に現れる）
- 失敗の筋: pull_request 以外（main・trunk-merge/** への push、手動実行）でもスキップが効き、キューや main の検証が抜ける
  確かめ方: 同テストで event が `push`・`workflow_dispatch` のときに docs 系だけでも `skip=false` になること
- 失敗の筋: ジョブ全体を skipped にすると、公式ドキュメントどおり needs 先も skipped になり、必須チェック `mise run verify` が成功で返らない
  確かめ方: `scripts/tests/verify-trigger.test.sh` で lint・test のジョブ自体は起動したまま cargo 系ステップだけを条件で抜けること、verify 集約ジョブの `needs` と `if: always()` を確かめる
- 失敗の筋: docs-only のとき nextest を実行しないのに Trunk へのアップロードが走る、または文書の説明と条件がずれる
  確かめ方: `scripts/tests/trunk-nextest-upload.test.sh` の条件 pin と、verify.yml のコメントが docs-only の場合も送らない旨を説明していることのレビュー
- 失敗の筋: どのパスが docs 系かの規則がスクリプトと `docs/dev-environment.md` で食い違い、運用者が逆アプローチを読み取れない
  確かめ方: 実装後に `docs/dev-environment.md` の該当節と `scripts/ci-docs-only-changes` のパターンを PR 本文に引用してレビューする（wording pin のテストには置き換えない）

## 実装者メモ（round 1）

対象 head: c42878e3361f9ae94eebced2e38e6c51de0b866f

1. 詰まった箇所: `.github/workflows/verify.yml`: ジョブ全体を skipped にすると公式仕様どおり `needs` 先も skipped になるため、ジョブは起動してステップ内で分岐する配置を選んだ。Trunk upload の条件式を変えたとき、既存の `trunk-nextest-upload.test.sh` の pin 更新が漏れて verify が失敗した
2. 曖昧だった文: 「カバレッジ（octocov）ジョブは、PR で走る構成であるあいだは同じ判定でスキップする」（Issue #1038「背景・前提」）
3. 仮定と解釈: coverage は #1035 後の main 限定なので今回は判定配線を持たせず、PR で走る構成に戻すときだけ同じ判定を足すと解釈した。lint/test では cargo コンパイルだけを省き、fmt/toolchain/hk/script-test は残す解釈を選んだ。判定 script は再署名で残せるよう executable bit を付けず、workflow から `bash` で起動する解釈を選んだ
4. 足りなかった情報・検証手段: docs-only の実 run は workflow を main に入れないと作れないため、PR マージ後のテスト用 PR が必要。ローカルでは `/tmp` の所有者が verify-run の安全条件を満たさず、`TMPDIR=/dev/shm/pelway-tmp-hatai` で全件実行した
5. 改善案: `.agents/skills/write-issue/SKILL.md`の「受け入れ条件の書き方」に「CI の挙動を変える Issue では、検証用 PR を本 PR のマージ前に作れるかを書く」を足す

使ったスキル: `.agents/skills/implement-issue`

## 実装者メモ（round 2）

対象 head: efae35795c6b37761ddf07cabd9990428fe47cd0（レビュー対応の実装は 01f9407d4b54b681f8177664c93aa5113c47e77d、mise-pin の pin の形の調整は 97f0c5fe2b79777504775eba8c28d1a16f679835。push 時に名義の作り直しで書き換わる前の SHA は 411224390b・ee3fe23e）

1. 詰まった箇所: マージ結果との照合を試験するには、既存の直線 history の git 試験を全部 branch + `--no-ff` マージの形に作り直す必要があった。空差分の PR は `git merge` では作れないため `--allow-empty` の commit で再現した。verify は main 既存の `no_body_persist` のテスト競合（走査系テストが陽性対照の bait を並走時に検出する。`sandbox_lock` がプロセス内 Mutex で nextest の process-per-test 実行をまたいで効かない）で 2 回連続失敗し、当該テストだけの 5 回実行で pass=2/fail=3 を確認して hatai に判断を仰いだ（Issue #1038 コメント）。#1013 の修正のマージ後に再開したところ、main 由来の `scripts/tests/mise-pin.test.sh`（Issue #904。test ジョブの検査ステップを無条件の厳密一致に固定する pin）が docs-only の分岐と衝突し verify が通らず、hatai の決定（2026-12-08「テスト側の固定を、docs だけかどうかで分けた形に合わせて直す」）で pin を分岐形への厳密一致に直した。yq の `==` は map を深く比較しない（`{"a":"x"} == {"a":"x"}` が false）ため、env の照合はキーと値を別々に比べる形にした
2. 曖昧だった文: レビュー指摘「マージ結果を対応する base 親と比較」の「対応する base 親」
3. 仮定と解釈: マージ結果の第 1 親と解釈し、親が base・head と食い違う場合は古い merge ref か対応しない checkout として full 実行に倒す（fail ではない）解釈を選んだ。copy を検出しないのは git diff の既定が copy を検出せず copy 先が必ず追加として現れるためで、検出されても copy 先は必ず判定に入ると解釈した
4. 足りなかった情報・検証手段: docs-only の実 run は workflow を main に入れないと作れず、マージ結果との照合の実動作も main マージ後でないと CI では観測できない
5. 改善案: `.agents/skills/review-pr` またはレビュー観点に「CI が checkout するツリーと判定・検査の対象が一致するか（マージ結果と PR 側の差分のずれ）」を足す。workflow の構造を pin するテストを書くときは、陰性ケースの陽性側の形が変わると空転する（vtord が素の形のまま残って検出の根拠にならなくなった）ため、形を変える PR では陰性ケースの土台も同時に見直す決まりをどこかに書く

使ったスキル: `.agents/skills/implement-issue`、ユーザーレベルの `receiving-code-review`（repo 外。手順の根拠にはしない）
## round 3（claude の request-changes への対応）
- must-fix 1: `scripts/tests/verify-trigger.test.sh` の lint・test の検査ステップと Detect の pin を厳密一致に強めた。`run` は base64 の完全一致、`env` はキー集合と値の厳密一致、無効化キー（if/shell/working-directory/continue-on-error）の不在を両ジョブで pin し、env の値の変更・`|| true` の追加・Detect の出力の差し替えの陰性 fixture を足した。従来の部分一致 pin（contains 系 11 件）は厳密一致に包含されるため削除。yq の `|` と `and` の優先順位で `| (A) and (B)` が `(| A) and (B)` に分かれる落とし穴があり、連言全体を外側の括弧で囲む形にした。
- must-fix 2: PR 本文に「確かめ方を弱める変更」の見出しを立て、vtord 5 件の削除と VTSK の分岐形への拡張（hatai の決定 2026-12-08 14:11 JST、出典はラウンドサマリーと本メモ）をファイル・行つきで記載した。
## round 4（devin の request-changes への対応）
- must-fix 1: `continue-on-error` の pin を `has()` の不在に変えた（式形式 `${{ true }}` は値比較をすり抜ける。Check results・AGG_ENV_EXPR の同型も）。must-fix 2: ジョブレベルの面（defaults/env/container/services/permissions/coe の不在）を static/lint/test に、トップレベル env のキー集合を pin。coverage は permissions・services を正当に持つため対象外。陰性 fixture 4 件。nit 対応: ラウンドサマリーを正本の形（`### review round <R>`）に戻した。
## round 5（claude の request-changes への対応）
- must-fix: round 4 の圧縮で 4 件の `want_step_run_exact` を `;` なしで 1 行に並べ、2〜4 件目が位置引数化して lint・test の Detect の pin が外れていた。`;` 区切りに直し、verify.yml の Detect の変異で発火を実測。行数を減らす圧縮は意味を変えないことを確認してから入れる。
## round 6（[文書のずれ] nit のみの修正）
- 両レビューの approve に残った `[文書のずれ]` nit（dev-environment.md の「base ブランチ側の版を実行する」が非 PR イベントでは checkout 版になるずれ）を、文書を実際の動きに合わせる側で直した。workflow は未変更（非 PR では script が `skip=false` を返すため実害が無い既存の動き）。
## round 7（[文書のずれ] nit のみの修正・通算 2 回目）
- claude の approve に残った `[文書のずれ]` nit（round 2 の「使ったスキル」が repo に無いパスでユーザーレベルの skill を書いていた）を、nit の提案どおり「ユーザーレベルの `receiving-code-review`（repo 外。手順の根拠にはしない）」の書き分けで直した。修正は worklog のみ。
