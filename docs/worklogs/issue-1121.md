# Issue #1121 の作業ログ

調査の記録は `docs/worklogs/2026-12-11-rust-analyzer-mcp-audit.md`（PR #1129）に置く。このファイルは Issue #1121 の実装者メモと失敗の筋の記録で、PR #1129 が持つ。`mise.toml` の変更（PR #1132）の分は `docs/worklogs/2026-12-11-mise-rust-components-memo.md`（PR #1132）に置く。

## 失敗の筋（実装前）

- 失敗の筋: worklog に秘密（トークン・鍵）や攻撃に使える詳細が紛れる。
  確かめ方: `git diff origin/main...HEAD -- docs/worklogs/` を読み、トークンらしき文字列が無いこと。
- 失敗の筋: worklog の数値が、消えた証拠と照合できなくなる。
  確かめ方: worklog の 3.1 に手順、3.2 に数値、11 節に証拠の場所を書き、手順どおりに再計測できること。

この節は round 2 で遡って書いた。round 1 の時点では PR 本文の「失敗の筋」にだけ書いていた。

## 失敗の筋（最終）

- 上の 2 つ。内容と確かめ方は同じ。
- 失敗の筋: worklog に開発機のホスト名など、外に出す必要のない環境情報が残る（レビュー round 1 で見つかった）。
  確かめ方: `git diff origin/main...HEAD -- docs/worklogs/` に開発機のホスト名が無いこと。

## 実装者メモ（round 1）

対象 head: 38d0f907e5b9954e14df200255e3021fa93a85fc

1. 詰まった箇所: 手順 6 の `mise run verify`: この sandbox では `.agents/skills/verify-pelway/verify-run.test.sh` が変更なしでも失敗するため、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「保存したら、`mise run verify` を成功させて印を残してから」（`docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」）。この sandbox では成功させられないため、skip の条件を満たす確認の仕方を迷った。
3. 仮定と解釈: 保存先を `docs/worklogs/bugs/<slug>/report.md` から日付付きの worklog に変えてよいと解釈した（不具合の調査ではないため）。選ばなかった解釈は、既定どおり `bugs/` の下に置くこと。
4. 足りなかった情報・検証手段: 「報告や再現のための変更が無い状態でも同じ失敗が起きること」の確認は、失敗した試験を変更を退避した木で単独に実行する形で行った。verify 全体を変更なしの木で再実行はしていない（20 分以上かかるため）。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に、verify を成功させられない sandbox での確認の形（失敗した試験の単独実行）を書く。

使ったスキル: `investigate-bug`、`write-pull-request`、`ja-text-communication`

## 実装者メモ（round 2）

対象 head: b3c22ddb4be67f05a2a1ec6ddb4e7363c0ece462

1. 詰まった箇所: 手順 6 の `mise run verify`: `scripts/tests/conductor-watch-patrol-state.test.sh` が失敗した。変更を退避した木でも単独実行で同じ試験 16 が失敗するため、環境起因として `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「`docs/worklogs/issue-1121.md` を追加し、実装前と最終の失敗の筋を記録してほしい。」（PR #1129 のレビュー round 1 の must-fix）。調査の記録（日付付き worklog）と実装者メモを 1 つにまとめるかどうか。
3. 仮定と解釈: 調査の記録は変えず、実装者メモと失敗の筋だけを `docs/worklogs/issue-1121.md` に置くと解釈した。選ばなかった解釈は、日付付き worklog をこのファイルへ移すこと。
4. 足りなかった情報・検証手段: 調査の報告 PR の「対象」に `Implementer:` 行があるときに実装者メモが要るかの規則。`write-pull-request` の「対象」には、実装担当の PR のときの書き方だけがある。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に、報告 PR の「対象」と実装者メモの要否を書く。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`
