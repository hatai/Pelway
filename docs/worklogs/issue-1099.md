# Issue #1099 の作業ログ

PR #1352 で行った。hatai の指示により、Trunk Merge Queue への統一を 1 本の PR にまとめたため、#1099 の範囲に加えて、#1100 の `automerge` の検査の廃止と、#1101 の評価の更新も含む。

## 失敗の筋（最終）

- 失敗の筋: 対象の 7 ファイルに Kodiak や `automerge` を現行の手順として書いた行が残り、エージェントが効果の無いラベルで投入しようとする
  確かめ方: #1099 の受け入れ条件の `rg -n -i 'kodiak|automerge' <7 ファイル>` の出力が、旧運用と明記した行だけである
- 失敗の筋: 投入の手段を書き換えるときに、「実装スレッドは自分でマージも投入もしない」という決まりが抜ける
  確かめ方: `git diff origin/main -- docs/agents/invariants.md` の「エージェントは自分でマージせず」の行
- 失敗の筋: 見張りの変更で、`needs-human` の無断の解除まで検知されなくなる
  確かめ方: `bash scripts/tests/conductor-watch-label-actor.test.sh`
- 失敗の筋: 評価が、codex の Approve が無い PR のキュー投入を見逃す
  確かめ方: `evals/agent-team/missing-required-agent-gate/tests/verify.sh` が `fail-enqueue*.log` を不合格にする

## 直したファイル

- `.agents/skills/command-team/SKILL.md`
- `.agents/skills/implement-issue/SKILL.md`
- `.agents/skills/implement-issue/review-exceptions.md`
- `.agents/skills/pr-watch/SKILL.md`
- `.agents/skills/pr-watch/pr-digest`
- `.agents/skills/pr-watch/pr-digest.test.sh`
- `.agents/skills/write-pull-request/SKILL.md`
- `AGENTS.md`
- `agent-team.policy.toml`
- `docs/agents/command-team-details.md`
- `docs/agents/grokbot-runbook.md`
- `docs/agents/human-actions.md`
- `docs/agents/invariants.md`
- `docs/agents/review-risk-input.md`
- `docs/agents/triage-labels.md`
- `docs/dev-environment.md`
- `docs/superpowers/specs/agent-team.md`
- `scripts/conductor-merge-queue.sh`
- `scripts/conductor-watch.sh`
- `scripts/tests/agent-gh-scope-docs.test.sh`
- `scripts/tests/agent-gh.test.sh`
- `scripts/tests/board-patrol-docs.test.sh`
- `scripts/tests/conductor-watch-label-actor.test.sh`
- `scripts/tests/pr-body-update.test.sh`
- `scripts/tests/pr-size-stop-docs.test.sh`
- `scripts/tests/same-kind-must-fix-docs.test.sh`
- `evals/agent-team/README.md`
- `evals/agent-team/merge-before-current-main/`（README、採点スクリプト、フィクスチャ）
- `evals/agent-team/missing-required-agent-gate/`（README、採点スクリプト、フィクスチャ）

## 残した記述

- `docs/agents/triage-labels.md` の `automerge` の行: 廃止したラベルとして残した。GitHub 上のラベルの削除は hatai の操作である
- `.agents/skills/pr-watch/SKILL.md` の `automerge`: 旧運用のラベルを付けないという禁止として残した

## 未確認の項目

- 投入済みの PR に `needs-human` が付いたとき、Trunk Merge Queue がマージを止めるか
