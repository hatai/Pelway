# Issue #1275 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 比較表が Issue に記録されない、または現行構成の停滞検出・押し直し outcome の根拠が省略される
  確かめ方: Issue #1275 に `<!-- foundation-evaluation-result -->` を含む `pelway-dev[bot]` のコメントがあることを API で確認し、その表に watch.log 集計と PR #1197 の根拠が書かれていることを読む
- 失敗の筋: 試用・権限承認をしていない Linear / Devin のセルを実測済みのように書く
  確かめ方: コメントの表中で外部候補の outcome と障害時挙動が「未測定」と明記され、公開資料と二次資料が区別されていることを読む
- 失敗の筋: 評価の範囲を越えて購入・契約・権限承認、または Devin Automations の見送り決定の変更を行う
  確かめ方: コメントに購入・契約・権限承認を行っていないことと Automations の決定を覆さないことが明記されていることを読む

実装前の red 確認: 2026-12-20 に `repos/hatai/Pelway/issues/1275/comments` を読んだ時点では、`foundation-evaluation-result` を含むコメントは無かった（既存コメントは pullfrog の評価と取得コメントだけ）。

## 評価の記録と確認

- 記録先: https://github.com/hatai/Pelway/issues/1275#issuecomment-7887258650
- green 確認: `scripts/agent-gh dev api repos/hatai/Pelway/issues/comments/7887258650 --jq ...` が `user=pelway-dev[bot]`、`has_marker=true`、`has_table=true`、`has_recommendations=true`、`states_no_approval=true` を返した。
- 現行構成の集計範囲: ホスト上の `/home/hatai/.local/state/pelway/conductor-watch/watch.log`。`STALL` は 31 行・12 件の Issue・スレッド組で、11 件は後に同じスレッドが `running` に戻った。`WATCHER thread-list-failed` は 60 エピソード、`thread-list-recovered` は 54 件で、回復時間の中央値は 95 秒、最大は 4,974 秒だった。
- 障害例: `pending-sends-recovered after=477408s`、PR #1197 はレビュー再開と QA を経て `MERGED|...|mise run verify=SUCCESS,pr-size=SUCCESS` になった。
- 外部候補の資料: Linear Agents は Linear 公式 GitHub サンプル（`linear/linear-agent-demo`、`linear/claude-managed-agents-demo`）を確認した。Workbench / Linear Code の製品内容と課金、Devin Cloud の MCP / ACU は、GitHub 上で確認できる公開写しと利用側コードを二次資料として使い、未測定のセルを実測済みとは書かなかった。
- 制約確認: 購入、契約、Linear Code の権限承認、Devin Automations の設定変更は行っていない。

## 失敗の筋（最終）

- 失敗の筋: 比較表が Issue に記録されない、または現行構成の停滞検出・押し直し outcome の根拠が省略される
  確かめ方: Issue #1275 のコメント https://github.com/hatai/Pelway/issues/1275#issuecomment-7887258650 に `<!-- foundation-evaluation-result -->`・比較表・watch.log 集計・PR #1197 の根拠があることを読む
- 失敗の筋: 試用・権限承認をしていない Linear / Devin のセルを実測済みのように書く
  確かめ方: 同じコメントの表中で外部候補の outcome と障害時挙動が「未測定」と明記され、公開資料と二次資料が区別されていることを読む
- 失敗の筋: 評価の範囲を越えて購入・契約・権限承認、または Devin Automations の見送り決定の変更を行う
  確かめ方: 同じコメント末尾に購入・契約・権限承認・Automations の設定変更を行っていないことが明記されていることを読む

実装中に verify のログを worktree 内に置いて hk がログ自身を lint する失敗があったが、最終差分の内容に関係しないため筋には残さない。scratchpad を worktree の外に置いて回避した。

## 実装者メモ（round 1）

対象 head: e63e6c9290af429c2470dc6a19b1a66a16b6ff7b

1. 詰まった箇所: 手順 4: Issue コメントを成果物にする条件では red/green の対象をリポジトリ内テストに置けず、marker 付き投稿の有無を red/green 確認に使った。手順 6: verify のログを worktree 内の `.verify-scratch` に置き、hk がログ自体を lint して失敗したため、scratchpad を `/tmp/pelway-1275-devin` に移した。
2. 曖昧だった文: 「現行構成（Grok Bot 指揮役＋T3 上の見張りジョブ群）と、Linear（Workbench / Linear Code）、Devin Cloud を、outcome ベースで比較評価し、結果をこの Issue に記録する。」（Issue #1275「進め方」）
3. 仮定と解釈: outcome は機能一覧ではなく、停滞検出から押し直し・マージまで進んだ観測結果と解釈した。外部候補は試用しない制約なので、未測定のセルを残す解釈を選び、機能の有無を推測で埋めなかった。
4. 足りなかった情報・検証手段: Linear と Devin Cloud の一次資料上の正確な料金、障害時挙動、Linear Code の実権限、Devin Cloud で短命 installation token を更新し続ける配布経路。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「受け入れ条件ごとにテストを先に書く」に「Issue コメントが成果物の調査型では、marker 付き投稿の有無を red/green 確認に使ってよい」と足し、手順 6 に「`<scratchpad>` は worktree の外に置く」と足す。

使ったスキル: implement-issue、ja-text-communication、stop-ai-slop-jp
