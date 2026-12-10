# Issue #1114 の作業ログ

## 失敗の筋（実装前）
- 失敗の筋: 3 点の作法のどれかが agent-team / command-team の手順に入らず、レビュー運用の正本を読む担当に伝わらない。確かめ方: PR 本文で `docs/superpowers/specs/agent-team.md` と `.agents/skills/command-team/SKILL.md` の該当文を引用し、3 点ごとの対応を確認する
- 失敗の筋: 同じ作法を複数の文書に独立した定義として書き、後の改訂で食い違う。確かめ方: PR 本文で、定義の正本と参照だけを置く箇所の対応関係を確認する
- 失敗の筋: nit の扱いをこの Issue の文書に再定義し、再設計 v3 の nit 規則（nit はマージを止めない・nit だけの push を禁止）と二重定義になる。確かめ方: PR 本文で nit 規則の正本を参照する文を引用し、こちらに判定基準を新設していないことを確認する
- 失敗の筋: 「後続ラウンドは新規変更だけを見る」を、差分外の正しさ・安全性の欠陥まで黙認する意味に書き、レビューの fail-closed 性を弱める。確かめ方: PR 本文で、解決済みを蒸し返さない範囲と差分外の欠陥の扱いの文を引用して確認する

## 失敗の筋（最終）
- 失敗の筋: 3 点の作法のどれかが agent-team / command-team の手順に入らず、レビュー運用の正本を読む担当に伝わらない。確かめ方: PR 本文で `docs/superpowers/specs/agent-team.md` と `.agents/skills/command-team/SKILL.md` の該当文を引用し、3 点ごとの対応を確認する
- 失敗の筋: 同じ作法を複数の文書に独立した定義として書き、後の改訂で食い違う。確かめ方: PR 本文で、agent-team を定義の正本、command-team を適用場面への参照として置いたことを確認する
- 失敗の筋: nit の扱いをこの Issue の文書に再定義し、再設計 v3 の nit 規則（nit はマージを止めない・nit だけの push を禁止）と二重定義になる。確かめ方: PR 本文で、nit の分類と処理を定義しないこと、段構成と nit 規則の正本化を Issue #1031 の範囲とすることを示す文を引用して確認する
- 失敗の筋: 「後続ラウンドは新規変更だけを見る」を、差分外の正しさ・安全性の欠陥まで黙認する意味に書き、レビューの fail-closed 性を弱める。確かめ方: PR 本文で、未解消の指摘の解消確認と、PR の変更で起きた欠陥は差分外の場所でも黙認しないことを示す文を引用して確認する

## 実装者メモ（round 1）

対象 head: 1f1d1615aba5caf1b40ce6fb85fe875b5a03969f

1. 詰まった箇所: 手順 1: `api /installation/repositories` は最初 GitHub App の rate limit で失敗し、再試行で `hatai/Pelway` が返った。手順 6: worktree 内の verify ログは hk が lint し、`/dev/shm` のディレクトリは実行間で残らなかった。ブランチ改名では `git branch -m` が config 書き込みで一度失敗したが、branch ref は改名済みだった。
2. 曖昧だった文: 「再設計 v3 の nit 規則との関係が明記される（二重定義にしない）。」（Issue #1114「受け入れ条件」）
3. 仮定と解釈: 段構成の運用上の細目と nit 規則は Issue #1031 が運用手順へ入れる範囲と解釈し、この Issue では正本の所在と置き換えない関係だけを書く。選ばなかった解釈: `review-pr` と `implement-issue` の nit 処理まで同時に変える（#1031 と重なり、`review-pr` の変更はレビュー委託を止める条件に当たる）。
4. 足りなかった情報・検証手段: 作法の意味を確かめる自動判定が無いため、PR 本文に該当文の引用と条件ごとの対応を書く確認手順にした。
5. 改善案: `.agents/skills/write-issue/SKILL.md`の「受け入れ条件の書き方」に「正本の所在だけを導入する文書 Issue では、どの文書を定義としどの文書を参照にするかを受け入れ条件に書く」を足す。

使ったスキル: implement-issue、write-pull-request、writing-for-agents、ja-text-communication、stop-ai-slop-jp、pr
