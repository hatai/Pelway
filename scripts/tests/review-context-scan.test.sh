#!/usr/bin/env bash
# scripts/review-context-scan のテスト。Claude の instructions attachment と
# Codex の skills_instructions を写した fixture で、専用 home の外の指示ファイルを
# 外部経路と判定すること、対策後の形を誤判定しないことを確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/review-context-scan"
failures=()
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

run_case() {
  local name="$1" want_rc="$2" file="$3" kind="$4"
  local out rc
  out="$(python3 -I "$SCRIPT" --kind "$kind" --home /home/hatai "$file" 2>&1)"
  rc=$?
  if [[ "$rc" != "$want_rc" ]]; then
    failures+=("$name: exit $rc, want $want_rc: $out")
  fi
  REPLY_OUT="$out"
}

cat >"$tmp/claude-external.jsonl" <<'FIXTURE'
{"type":"attachment","attachment":{"type":"instructions","files":[{"path":"/home/hatai/.claude/CLAUDE.md","type":"Project","content":"@RTK.md"},{"path":"/home/hatai/.claude/rules/pstack-models.md","type":"Project","content":"rules"},{"path":"/home/hatai/.t3/worktrees/Pelway/x/AGENTS.md","type":"Project","content":"repo"}]}}
{"type":"attachment","attachment":{"type":"skill_listing","content":"- anthropic-skills:pdf: x\n- engineering:code-review: x\n- review-pr: x"}}
FIXTURE
run_case claude_external 1 "$tmp/claude-external.jsonl" claude
for p in '/home/hatai/.claude/CLAUDE.md' '/home/hatai/.claude/rules/pstack-models.md'; do
  if ! grep -qF "external instruction file: $p" <<<"$REPLY_OUT"; then
    failures+=("claude_external: missing $p")
  fi
done
if ! grep -qF 'external synced skill: anthropic-skills:pdf' <<<"$REPLY_OUT"; then
  failures+=("claude_external: missing synced skill")
fi
if ! grep -qF 'external plugin skill: engineering:code-review' <<<"$REPLY_OUT"; then
  failures+=("claude_external: missing plugin skill")
fi

cat >"$tmp/claude-clean.jsonl" <<'FIXTURE'
{"type":"attachment","attachment":{"type":"instructions","files":[{"path":"/home/hatai/.t3/worktrees/Pelway/x/CLAUDE.md","type":"Project","content":"repo"},{"path":"/home/hatai/.t3/worktrees/Pelway/x/AGENTS.md","type":"Project","content":"repo"}]}}
{"type":"attachment","attachment":{"type":"skill_listing","content":"- review-pr: x\n- security-review: x"}}
FIXTURE
run_case claude_clean 0 "$tmp/claude-clean.jsonl" claude
if ! grep -qF 'result=clean' <<<"$REPLY_OUT"; then
  failures+=("claude_clean: missing clean result")
fi

cat >"$tmp/codex-external.jsonl" <<'FIXTURE'
{"type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"<skills_instructions>\n### Skill roots\n- `r0` = `/home/hatai/.agents/skills`\n- `r1` = `/home/hatai/.codex-review/skills/.system`\n- `r2` = `/home/hatai/.t3/worktrees/Pelway/x/.agents/skills`\n### Available skills\n- grilling: x (file: r0/grilling/SKILL.md)\n- review-pr: x (file: r2/review-pr/SKILL.md)\n</skills_instructions>"}]}}
FIXTURE
run_case codex_external 1 "$tmp/codex-external.jsonl" codex
for p in '/home/hatai/.agents/skills' 'r0/grilling/SKILL.md'; do
  if ! grep -qF "$p" <<<"$REPLY_OUT"; then
    failures+=("codex_external: missing $p")
  fi
done

cat >"$tmp/codex-clean.jsonl" <<'FIXTURE'
{"type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"<skills_instructions>\n### Skill roots\n- `r0` = `/home/hatai/.codex-review/skills/.system`\n- `r1` = `/home/hatai/.t3/worktrees/Pelway/x/.agents/skills`\n### Available skills\n- imagegen: x (file: r0/imagegen/SKILL.md)\n- review-pr: x (file: r1/review-pr/SKILL.md)\n</skills_instructions>"}]}}
FIXTURE
run_case codex_clean 0 "$tmp/codex-clean.jsonl" codex
if ! grep -qF 'result=clean' <<<"$REPLY_OUT"; then
  failures+=("codex_clean: missing clean result")
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-context-scan: ok"
