#!/usr/bin/env bash
# verify 印の廃止（Issue #1272）を固定するテスト。
# 位置づけ: 印の生成・確認スクリプトとそのテストが削除され、対象ファイルに印の仕組みへの
# 参照が残っていないことを確かめる決定的な検査（存在・不在の確認）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# 1. 印の生成・確認スクリプトとそのテストが削除されている。
for f in \
  scripts/agent-verify-run \
  scripts/agent-verify-record \
  scripts/agent-verify-marker-read \
  scripts/agent-verify-paths.sh \
  scripts/agent-gh-verify-gate \
  scripts/tests/agent-gh-verify-gate.test.sh; do
  if [[ -e "$ROOT/$f" ]]; then
    failures+=("scripts-removed: $f が残っている")
  fi
done

# 2. 対象ファイルに印の仕組みへの参照が残っていない。
#    識別子（スクリプト名・環境変数名・状態ディレクトリ名）と、印の仕組みを指す固定の言い回しを確かめる。
targets=(
  AGENTS.md
  mise.toml
  .gitignore
  scripts/agent-gh
  scripts/tests/agent-gh.test.sh
  scripts/tests/agent-gh-resign.test.sh
  scripts/tests/env-check.test.sh
  scripts/tests/agent-gh-scope-docs.test.sh
  docs/agents/invariants.md
  docs/agents/decisions.md
  docs/agents/agent-gh-threat-model.md
  docs/agents/implement-issue-details.md
  docs/agents/investigate-bug-details.md
  docs/agents/review-risk-input.md
  docs/agents/principles.md
  docs/dev-environment.md
  docs/superpowers/specs/agent-team.md
  .agents/skills/implement-issue/SKILL.md
  .agents/skills/implement-issue/references/start.md
  .agents/skills/implement-issue/references/memo.md
  .agents/skills/implement-issue/references/push.md
  .agents/skills/implement-issue/references/review.md
  .agents/skills/implement-issue/references/results.md
  .agents/skills/implement-issue/references/report.md
  .agents/skills/implement-issue/references/pitfalls.md
  .github/workflows/verify.yml
  evals/agent-team/README.md
  scripts/verify-plan.ts
  scripts/tests/verify-plan.test.sh
)
patterns=(
  'agent-verify-run'
  'agent-verify-record'
  'agent-verify-marker-read'
  'agent-verify-paths'
  'agent-gh-verify-gate'
  'PELWAY_AGENT_SKIP_VERIFY_GATE'
  'PELWAY_AGENT_VERIFY_GATE'
  'pelway-verify'
  'verify の印'
  'verify` の印'
  'verify ゲート'
  'verify の通った木'
  '検査済みの木'
)
for f in "${targets[@]}"; do
  [[ -f "$ROOT/$f" ]] || { failures+=("missing target: $f"); continue; }
  for p in "${patterns[@]}"; do
    if grep -qF -- "$p" "$ROOT/$f"; then
      failures+=("no-reference: $f に残っている: $p")
    fi
  done
done

# 3. mise.toml の verify タスクが印の脚本体ではなく scripts/verify-plan.ts --run を呼ぶ形になっている。
#    全体実行の 3 グループ（verify-lint / verify-test / verify-static）のタスクも残っていることを確かめる。
if ! grep -qF 'run = "bun scripts/verify-plan.ts --run"' "$ROOT/mise.toml"; then
  failures+=('verify-task: mise.toml の verify タスクが bun scripts/verify-plan.ts --run を呼んでいない')
fi
for t in verify-lint verify-test verify-static; do
  if ! grep -qF "[tasks.$t]" "$ROOT/mise.toml"; then
    failures+=("verify-task: mise.toml に [tasks.$t] が無い")
  fi
done

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "verify-stamp-abolished: ok"
