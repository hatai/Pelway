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

## 実装者メモ（round 1・[文書のずれ] の nit のみ）

対象 head: e8b1200929c96c9ae1605951679601ac92197fea

1. 詰まった箇所: 手順 9「Approve のとき」: round 1 の 2 件の approve に残った `[文書のずれ]` nit だけを直す対応で、レビューのラウンド数には数えない。手順 6: sandbox の `/tmp` の所有者が root ではなく `verify-run.test.sh` の `make_run_dir` 検査が失敗し、同じ worktree に残った前の verify 実行がロックを待ち合わせていた。古い実行を止め、`TMPDIR` を `/dev/shm` 側に作って最後の実行を通した。
2. 曖昧だった文: 「既存問題は別 Issue または PR 外の所見に回す規則と、`review-pr` 手順 3 が範囲外の非セキュリティ所見を nit に併記できる規則の関係が曖昧です。」（PR #1124 の codex round 1 レビュー）
3. 仮定と解釈: `command-team` の「PR の指摘」は must-fix を指すと解釈し、nit の対象を定めないことを正本に明記した。パターン単位に束ねる規則は、個別の手順が実例ごとの判定を求めるとき、その判定を束ねた指摘の中へ列挙する規則と解釈した。範囲外の非セキュリティ所見は、現行の `review-pr` の規則で nit に併記できると解釈した。選ばなかった解釈: nit の分類そのものをこの節に移す（Issue #1031 と重なる）。
4. 足りなかった情報・検証手段: 最終確認は `TMPDIR=/dev/shm/pelway-1114-verify-tmp mise run verify` → 終了コード 0（`script-test: 99 tests ok`、444.46 秒）。実装コミット後の `mise run pr-size` → `pr-size: +35 / -0`。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` または詳細文書の verify の項に、sandbox では `TMPDIR` を所有者が自分か root の場所へ向け、同じ worktree の古い verify 実行が残っていないかを先に確かめることを足す。

使ったスキル: implement-issue、write-pull-request、writing-for-agents、ja-text-communication、stop-ai-slop-jp、pr

## 実装者メモ（round 1・[文書のずれ] の nit のみ・2 回目）

対象 head: a4ad531370ce7c5ae1f9a8fcc2ec4b556eb27ddd

1. 詰まった箇所: 手順 9「Approve のとき」: c0d0842 への approve に新たな `[文書のずれ]` nit が残ったため、レビューのラウンド数に数えない同じ round 1 のまま 2 回目の nit 修正を行った。PR の監視通知が codex の子タスク完了通知より先に届いたため、run 付きレビュー投稿を GitHub で照合してから処理した。
2. 曖昧だった文: 「2 箇条めの例外は「PR の変更で起きた正しさ・安全性の欠陥」しか挙げていない。」（PR #1124 の claude round 1 再レビュー）
3. 仮定と解釈: 「受け入れ条件・必須チェック・作成者の確認」は round 2 以降の再確認規則の一覧をこの節へ複写する意味ではなく、skill `review-pr` の手順 2 への参照として書くと解釈した。履歴が分岐したときの全体確認も同じ参照に含めた。選ばなかった解釈: verify・pr-size・作成者の食い違いの判定を個別にこの節へ再定義する（`review-pr` との二重定義になる）。
4. 足りなかった情報・検証手段: 最終確認は `TMPDIR=/dev/shm/pelway-1114-verify-tmp-r1nit2 mise run verify` → 終了コード 0（`script-test: 99 tests ok`、412.56 秒）。実装コミット後の `mise run pr-size` → `pr-size: +47 / -0`。
5. 改善案: `.agents/skills/write-issue/SKILL.md`の「受け入れ条件の書き方」に「後続ラウンドの範囲を書く文書 Issue では、毎ラウンド繰り返す確認と新規変更だけに絞る対象を分けて書く」を足す。

使ったスキル: implement-issue、write-pull-request、writing-for-agents、ja-text-communication、stop-ai-slop-jp、pr
