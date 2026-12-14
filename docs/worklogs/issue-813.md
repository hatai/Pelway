# Issue #813 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 例外分岐の本文を移すときに段落や箇条書きを落とし、`review-exceptions.md` が移動前の文章と一致しなくなる
  確かめ方: 移動前の文章に対応表の書き換えだけを施した本文と `.agents/skills/implement-issue/review-exceptions.md` の冒頭 2 行を除く本文を `diff` で比較し、差分が空であることを PR 本文に貼る
- 失敗の筋: 「末尾行」の定義を新しいファイルに移し、通常の照合で必要な定義が SKILL.md の手順 9 から消える
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 9 に残った「末尾行」の段落を PR 本文に引用する
- 失敗の筋: SKILL.md・command-team・runbook の言及が新しいファイルを指さず、読むべき条件の読者が例外分岐へ到達できない
  確かめ方: `git grep -n -E '投稿後の .設定の不備:. の記録|結び付かない投稿の取り消し' ...` の出力を PR 本文に貼り、各行の指し先を確認する
- 失敗の筋: wording pin が移動前の SKILL.md だけを見続け、例外分岐の欠落を検出できない
  確かめ方: `scripts/tests/review-delegation-docs.test.sh` を更新して `bash scripts/tests/review-delegation-docs.test.sh` と `mise run script-test` を実行する

## 失敗の筋（最終）

- 失敗の筋: 例外分岐の本文を移すときに段落や箇条書きを落とし、`review-exceptions.md` が移動前の文章と一致しなくなる
  確かめ方: 対応表の書き換えと「末尾行」段落を SKILL.md に残すことだけを移動前の文章に施した本文と、`.agents/skills/implement-issue/review-exceptions.md` の案内 2 行と区切り空行を除く本文を `diff` で比較し、差分が空であることを PR 本文に貼る
- 失敗の筋: 「末尾行」の定義を新しいファイルに移し、通常の照合で必要な定義が SKILL.md の手順 9 から消える
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 9 に残った「末尾行」の段落を PR 本文に引用する
- 失敗の筋: SKILL.md・command-team・runbook の言及が新しいファイルを指さず、読むべき条件の読者が例外分岐へ到達できない
  確かめ方: `git grep -n -E '投稿後の .設定の不備:. の記録|結び付かない投稿の取り消し' ...` の出力を PR 本文に貼り、各行の指し先を確認する
- 失敗の筋: wording pin が移動前の SKILL.md だけを見続け、例外分岐の欠落を検出できない
  確かめ方: `scripts/tests/review-delegation-docs.test.sh` を更新して `bash scripts/tests/review-delegation-docs.test.sh` と `mise run script-test` を実行する
- 失敗の筋: 対応表が移動元に残す段落や比較本文の作り方を書かず、`diff_exit=0` の根拠を再現できない
  確かめ方: PR 本文の対応表に「末尾行」段落を SKILL.md に残す行を足し、比較した 2 つの本文を作ったコマンドと `diff_exit=0` の出力を貼る

外した筋: なし（実装前の 4 筋はすべて最終差分に関係する）

## 実装者メモ（round 1）

対象 head: 17021237fd71c622129cffa0ac263a287d72b3a9

1. 詰まった箇所: 手順 6: sandbox の `/tmp` と `/home` の所有者が root ではなく、`verify-pelway` のテストが一時ディレクトリの親チェーンを拒否した。`TMPDIR=/dev/shm` を export して再実行した
2. 曖昧だった文: 「対応表に書いた書き換え（場所を指す言及と、段落の先頭の名前の見出し化）だけを移動前の文章に施したものが、`review-exceptions.md` の本文（冒頭の 2 行を除く）と一致する」（Issue #813「受け入れ条件」）
3. 仮定と解釈: 場所を指す言及はリポジトリのルートからの `.agents/skills/implement-issue/SKILL.md` にそろえ、同じファイル内は「この節」、別の節は「このファイルの…」と読み替えた。`SKILL.md` だけの短い表記は選ばなかった
4. 足りなかった情報・検証手段: 移動元の行範囲と書き換えの網羅性は `git show HEAD:.agents/skills/implement-issue/SKILL.md` と一時ファイルへの `diff -u` で確かめ、sandbox の所有者制約は `verify-run.test.sh` の単独実行と `stat` で切り分けた
5. 改善案: `docs/dev-environment.md` の「専用 home での確認」に「sandbox で `verify-pelway` の親チェーン検査が `/tmp`・`/home` の所有者で失敗するときは `TMPDIR=/dev/shm` を export して `mise run script-test` / `mise run verify` を実行する」を足す

使ったスキル: implement-issue、write-pull-request

## 実装者メモ（round 2）

対象 head: 34b93848cc26ea74f47248a0cda2caa95e893eb0

1. 詰まった箇所: 手順 6: `mise run verify` が依存を変えていない `curve25519-dalek` の advisory `RUSTSEC-2026-0620` で exit 1 になり、変更を退避した同じツリーでも `mise run deny-check` が同じ exit 1 になることを確認して無関係な失敗と切り分けた
2. 曖昧だった文: 「対応表に書いた書き換え（場所を指す言及と、段落の先頭の名前の見出し化）だけを移動前の文章に施したものが、`review-exceptions.md` の本文（冒頭の 2 行を除く）と一致する」（Issue #813「受け入れ条件」）
3. 仮定と解釈: 「冒頭の 2 行を除く」は案内 2 行と直後の区切り空行を除く意味と解釈した。「末尾行」の段落は新ファイルに移さず SKILL.md に残す例外として対応表に足した
4. 足りなかった情報・検証手段: 比較本文を作ったコマンドが round 1 の PR 本文になく、Python の再現コマンドを作り直して `diff_exit=0` を確認した
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の手順 7 に「Draft PR を作る前に `## 失敗の筋（最終）` が作業ログにあることを確認する」を足す

使ったスキル: implement-issue、write-pull-request、diagnosing-bugs

## 実装者メモ（round 3）

対象 head: e2fce1747d65813e7f7f3f62e6bfa9f96a5089e7

1. 詰まった箇所: 手順 6: `mise run pr-size` は +136 / -74 で通ったが、ローカルブランチの古い `gh-merge-base` が push 先ブランチを指していたため pre-push ゲートが main 取り込み分を数えて止まった。detached HEAD で同じ head を `HEAD:agent/813-split-implement-issue` に push し、既定の base=origin/main で測らせた
2. 曖昧だった文: 「`mise run pr-size` はコミット済みの差分だけを数える。必ずコミットの後、push の前に実行する」（`.agents/skills/implement-issue/SKILL.md` 手順 6）
3. 仮定と解釈: 手元の `gh-merge-base` は積み上げ PR の名残で、現在の baseRefName=main には合わないと解釈した。git config を書き換えず、push 元を detached HEAD にする回避を選び、force push・rebase・素の `git push` は選ばなかった
4. 足りなかった情報・検証手段: main 側で増えた例外手順の差分は stage1/2/3 と `git diff origin/main` で照合し、`bash scripts/tests/review-delegation-docs.test.sh`、`TMPDIR=/dev/shm mise run verify`（exit 0、Finished in 631.60s）、`mise run pr-size`（+136 / -74）で確かめた
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 6 の詳細」に「main を merge で取り込んだ PR で、ローカルの `gh-merge-base` が push 先ブランチを指していると pre-push ゲートが main 取り込み分を数える。baseRefName が main なら detached HEAD から同じ head を `HEAD:<PRブランチ>` に push するか、指揮役に `gh-merge-base` の修正を求める」を足す

使ったスキル: implement-issue、fix-merge-conflicts、diagnosing-bugs

## 実装者メモ（round 4）

対象 head: 5bc7315b2d71c9b523b7d6662c16f2da3eb0b19f

1. 詰まった箇所: 手順 6: 現在の main の移動元 2 節には round 1 の対応表に無い場所言及が 3 件増えていたため、そのままでは比較本文と `review-exceptions.md` が一致しなかった。3 件を対応表に足して `diff_exit=0` を確かめた
2. 曖昧だった文: 「対応表に書いた書き換え（場所を指す言及と、段落の先頭の名前の見出し化）だけを移動前の文章に施したものが、`review-exceptions.md` の本文（冒頭の 2 行を除く）と一致する」（Issue #813「受け入れ条件」）
3. 仮定と解釈: main 取り込み後の一致は、現在の main の移動元 2 節を使って再構成する意味と解釈した。手順 8・9 の主担当継続・reviewer-version・sampling の記述は移動対象外なので SKILL.md に残し、例外本文だけを移す解釈を選んだ
4. 足りなかった情報・検証手段: 移動元 2 節が取り込み前の main と現在の main で同じことを節の抽出比較で確かめ、不足していた言及は `/tmp/rebuilt-exceptions-current.md` と `/tmp/new-exceptions-body-current.md` の `diff -u` で特定した
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 6 の詳細」に「例外節を移した PR で main を取り込んだときは、main の移動元の節から比較本文を作り直し、増えた場所言及を対応表に足して `diff_exit=0` を確かめる」を足す

使ったスキル: implement-issue、fix-merge-conflicts、diagnosing-bugs
