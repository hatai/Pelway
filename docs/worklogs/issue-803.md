# Issue #803 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 現行文書に無修飾の `OpenBot` / `openbot` が残り、読み手が CopilotKit の OpenBot と `nightly-labs/openbot` のどちらかを判断できない
  確かめ方: 変更後の `git grep -n -i openbot -- docs` の出力を PR 本文の表で 1 行ずつ分類する
- 失敗の筋: 外部資料の正式名称や URL を Pelway 側の呼称へ書き換えすぎて、引用が不正確になる
  確かめ方: PR 本文の表で、外部資料の正式名称・URL・GitHub の `owner/name` 表記・Markdown のリンク参照識別子を製品を指さない構文または外部名称として分類する
- 失敗の筋: 歴史資料を現行表記へ書き換え、原本コピーや過去の作業記録が失われる
  確かめ方: `git diff origin/main --name-only -- docs/worklogs | grep -v '^docs/worklogs/issue-803.md$'` と `git diff origin/main -- docs/technical/v0.7/sources docs/technical/v0.7/reviews` が何も出さないことを確かめる
- 失敗の筋: 「同定が一意ではない」という既存の留保を消し、過去の市場調査の不確実さまで解消したように読める
  確かめ方: `docs/competitors.md`、`docs/planning/input-market.md`、`docs/planning/long-term-milestones.md` の留保文を PR 本文に引用する

## 失敗の筋（最終）

- 失敗の筋: 現行文書に無修飾の `OpenBot` / `openbot` が残り、読み手が CopilotKit の OpenBot と `nightly-labs/openbot` のどちらかを判断できない
  確かめ方: 変更後の `git grep -n -i openbot -- docs` の出力を PR 本文の表で 1 行ずつ分類する
- 失敗の筋: 外部資料の正式名称や URL を Pelway 側の呼称へ書き換えすぎて、引用が不正確になる
  確かめ方: PR 本文の表で、外部資料の正式名称・URL・GitHub の `owner/name` 表記・Markdown のリンク参照識別子を製品を指さない構文または外部名称として分類する
- 失敗の筋: 歴史資料を現行表記へ書き換え、原本コピーや過去の作業記録が失われる
  確かめ方: `git diff origin/main --name-only -- docs/worklogs | grep -v '^docs/worklogs/issue-803.md$'` と `git diff origin/main -- docs/technical/v0.7/sources docs/technical/v0.7/reviews` が何も出さないことを確かめる
- 失敗の筋: 「同定が一意ではない」という既存の留保を消し、過去の市場調査の不確実さまで解消したように読める
  確かめ方: `docs/competitors.md`、`docs/planning/input-market.md`、`docs/planning/long-term-milestones.md` の留保文を PR 本文に引用する
- 失敗の筋: `docs/competitors.md:13` のように無修飾表記と既存の確認日が同じ行にあると、表記修正の diff が日付の追加に見える
  確かめ方: Issue #803 の更新後の受け入れ条件どおり、`git diff origin/main -- docs` を読み、新しく書いた文に日付や経緯がないことをレビューで確認する

## 実装者メモ（round 1）

対象 head: ccca2113b5f4e73d78c39f5e9a7e964a5a38e15f

1. 詰まった箇所: 手順 4/6: `docs/competitors.md:13` の無修飾表記を直すと、同じ行に既存の確認日があり、旧受け入れ条件の grep が日付追加と区別できないことが分かった。`mise run verify` は `.agents/skills/verify-pelway/verify-run.test.sh` の `make_run_dir` / `locks_dir_ready` だけで失敗し、変更を退避した base でも同じ失敗を再現した。sandbox 内の `/tmp` の所有者が `nobody`（uid 65534）で、テストが前提とする root または実行者と違う環境起因と判断した
2. 曖昧だった文: 「日付や経緯の文を足していない → `git diff origin/main -- docs | grep -E '^\+.*20[0-9]{2}-[0-9]{2}'` が何も出さない」（Issue #803 受け入れ条件）
3. 仮定と解釈: 既存の確認日を含む行の表記修正は日付の追加ではないと解釈した。hatai の選択で Issue 本文の確かめ方を diff のレビューに更新し、表記統一を優先した。選ばなかった解釈: 13 行目だけを例外として残し、近接注記で判別する案（現行文書では無修飾を残さない決定と衝突するため）
4. 足りなかった情報・検証手段: どちらの製品かを grep だけで意味判定する方法はないため、新しい script test は足さず、変更後の `git grep -n -i openbot -- docs` の各行を PR 本文の表で分類する。外部名称と URL、Markdown の参照識別子、ファイルパスは製品を指さない構文または正確に残す外部表記として分類した
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に「既存行の修正で diff に既存の日付が再出現しうる条件は、日付の grep だけでなく diff の意味確認にする」を足す

使ったスキル: implement-issue、write-pull-request
