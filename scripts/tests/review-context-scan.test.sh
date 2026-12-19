#!/usr/bin/env bash
# scripts/review-context-scan のテスト。許可リスト（session cwd と reviewer config home）
# の外にある指示・skill を外部経路と判定し、測定不能を clean にしないことを確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/review-context-scan"
failures=()
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
WS='/home/hatai/.t3/worktrees/Pelway/x'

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

need() {
  local name="$1" text="$2"
  grep -qF "$text" <<<"$REPLY_OUT" || failures+=("$name: missing $text")
}

cat >"$tmp/claude-external.jsonl" <<FIXTURE
{"type":"attachment","cwd":"$WS","attachment":{"type":"instructions","files":[{"path":"/home/hatai/.claude/CLAUDE.md","type":"Project","content":"@RTK.md"},{"path":"/home/hatai/.claude/rules/pstack-models.md","type":"Project","content":"rules"},{"path":"/home/hatai/.claude-review-home/.claude/CLAUDE.md","type":"Project","content":"sibling-prefix"},{"path":"/home/hatai/.t3/worktrees/Pelway/CLAUDE.md","type":"Project","content":"ancestor"},{"path":"$WS/AGENTS.md","type":"Project","content":"repo"}]}}
{"type":"attachment","attachment":{"type":"skill_listing","names":["anthropic-skills:pdf","engineering:code-review","not-a-repo-skill","review-pr","init"],"digests":["d1","d2","d3","d4","wrong"]}}
FIXTURE
run_case claude_external 1 "$tmp/claude-external.jsonl" claude
for p in '/home/hatai/.claude/CLAUDE.md' '/home/hatai/.claude/rules/pstack-models.md' '/home/hatai/.claude-review-home/.claude/CLAUDE.md' '/home/hatai/.t3/worktrees/Pelway/CLAUDE.md'; do
  need claude_external "external instruction file: $p"
done
need claude_external 'external synced skill: anthropic-skills:pdf'
need claude_external 'external plugin skill: engineering:code-review'
need claude_external 'external user skill: not-a-repo-skill'
need claude_external 'external user skill: init'

cat >"$tmp/claude-clean.jsonl" <<FIXTURE
{"type":"attachment","cwd":"$WS","attachment":{"type":"instructions","files":[{"path":"$WS/CLAUDE.md","type":"Project","content":"repo"},{"path":"$WS/AGENTS.md","type":"Project","content":"repo"}]}}
{"type":"attachment","attachment":{"type":"skill_listing","names":["review-pr","security-review","claude-api"],"digests":["d1","d2","8e7b82fc9f7b5ab0"]}}
FIXTURE
run_case claude_clean 0 "$tmp/claude-clean.jsonl" claude
need claude_clean 'result=clean'

python3 - "$tmp/claude-clean.jsonl" "$tmp/claude-brackets-in-string.jsonl" <<'PY'
import json
import sys

with open(sys.argv[1]) as f:
    lines = f.read().splitlines()
obj = json.loads(lines[0])
obj["attachment"]["files"][0]["content"] = "[" * 5000 + "{" * 5000
with open(sys.argv[2], "w") as f:
    f.write(json.dumps(obj, separators=(",", ":")) + "\n" + "\n".join(lines[1:]) + "\n")
PY
run_case claude_brackets_in_string 0 "$tmp/claude-brackets-in-string.jsonl" claude
need claude_brackets_in_string 'result=clean'

cat >"$tmp/claude-no-instructions.jsonl" <<FIXTURE
{"type":"attachment","cwd":"$WS","attachment":{"type":"skill_listing","names":["review-pr"],"digests":["d1"]}}
FIXTURE
run_case claude_no_instructions 2 "$tmp/claude-no-instructions.jsonl" claude
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('claude_no_instructions: clean was printed'); fi

cat >"$tmp/claude-no-skills.jsonl" <<FIXTURE
{"type":"attachment","cwd":"$WS","attachment":{"type":"instructions","files":[{"path":"$WS/CLAUDE.md","type":"Project","content":"repo"}]}}
FIXTURE
run_case claude_no_skills 2 "$tmp/claude-no-skills.jsonl" claude
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('claude_no_skills: clean was printed'); fi


cat >"$tmp/claude-no-skill-metadata.jsonl" <<FIXTURE
{"type":"attachment","cwd":"$WS","attachment":{"type":"instructions","files":[{"path":"$WS/CLAUDE.md","type":"Project","content":"repo"}]}}
{"type":"attachment","attachment":{"type":"skill_listing","content":"- review-pr: x"}}
FIXTURE
run_case claude_no_skill_metadata 2 "$tmp/claude-no-skill-metadata.jsonl" claude
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('claude_no_skill_metadata: clean was printed'); fi

cat >"$tmp/codex-external.jsonl" <<FIXTURE
{"type":"session_meta","payload":{"cwd":"$WS"}}
{"type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"<skills_instructions>\n### Skill roots\n- \`r0\` = \`/home/hatai/.agents/skills\`\n- \`r1\` = \`/home/hatai/.codex-review/skills/.system\`\n- \`r2\` = \`$WS/.agents/skills\`\n- \`r3\` = \`/etc/codex/skills\`\n- \`r4\` = \`/home/hatai/.codex/skills\`\n- \`r5\` = \`/home/hatai/.codex-review-home/.agents/skills\`\n### Available skills\n- not-a-repo-skill: x (file: r0/grilling/SKILL.md)\n- review-pr: x (file: r2/review-pr/SKILL.md)\n- escape: x (file: r2/../evil/SKILL.md)\n- etcskill: x (file: r3/etcskill/SKILL.md)\n- userskill: x (file: r4/userskill/SKILL.md)\n- siblingprefix: x (file: r5/siblingprefix/SKILL.md)\n</skills_instructions>"}]}}
FIXTURE
run_case codex_external 1 "$tmp/codex-external.jsonl" codex
for p in '/home/hatai/.agents/skills' '/etc/codex/skills' '/home/hatai/.codex/skills' '/home/hatai/.codex-review-home/.agents/skills' 'r0/grilling/SKILL.md' 'r2/../evil/SKILL.md' 'r3/etcskill/SKILL.md' 'r4/userskill/SKILL.md' 'r5/siblingprefix/SKILL.md'; do
  need codex_external "$p"
done

cat >"$tmp/codex-clean.jsonl" <<FIXTURE
{"type":"session_meta","payload":{"cwd":"$WS"}}
{"type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"<skills_instructions>\n### Skill roots\n- \`r0\` = \`/home/hatai/.codex-review/skills/.system\`\n- \`r1\` = \`$WS/.agents/skills\`\n### Available skills\n- imagegen: x (file: r0/imagegen/SKILL.md)\n- review-pr: x (file: r1/review-pr/SKILL.md)\n</skills_instructions>"}]}}
FIXTURE
run_case codex_clean 0 "$tmp/codex-clean.jsonl" codex
need codex_clean 'result=clean'

cat >"$tmp/codex-no-skills.jsonl" <<FIXTURE
{"type":"session_meta","payload":{"cwd":"$WS"}}
{"type":"response_item","payload":{"content":[{"text":"no skills here"}]}}
FIXTURE
run_case codex_no_skills 2 "$tmp/codex-no-skills.jsonl" codex
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('codex_no_skills: clean was printed'); fi

cp "$tmp/codex-clean.jsonl" "$tmp/codex-no-roots.jsonl"
cat >>"$tmp/codex-no-roots.jsonl" <<FIXTURE
{"type":"response_item","payload":{"role":"developer","content":[{"text":"<skills_instructions>roots format changed (file: r0/x/SKILL.md)</skills_instructions>"}]}}
FIXTURE
run_case codex_no_roots 2 "$tmp/codex-no-roots.jsonl" codex
need codex_no_roots 'Codex skill roots が読めません'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('codex_no_roots: clean was printed'); fi

cat >"$tmp/codex-unknown-root.jsonl" <<FIXTURE
{"type":"session_meta","payload":{"cwd":"$WS"}}
{"type":"response_item","payload":{"role":"developer","content":[{"text":"<skills_instructions>\n- \`r0\` = \`$WS/.agents/skills\`\n(file: r9/x/SKILL.md)\n</skills_instructions>"}]}}
FIXTURE
run_case codex_unknown_root 2 "$tmp/codex-unknown-root.jsonl" codex


cat >"$tmp/codex-conflict.jsonl" <<FIXTURE
{"type":"session_meta","payload":{"cwd":"$WS"}}
{"type":"response_item","payload":{"role":"developer","content":[{"text":"<skills_instructions>\n- \`r0\` = \`/home/hatai/.agents/skills\`\n(file: r0/a/SKILL.md)\n</skills_instructions>"}]}}
{"type":"response_item","payload":{"role":"developer","content":[{"text":"<skills_instructions>\n- \`r0\` = \`$WS/.agents/skills\`\n(file: r0/b/SKILL.md)\n</skills_instructions>"}]}}
FIXTURE
run_case codex_conflict 2 "$tmp/codex-conflict.jsonl" codex

cat >"$tmp/codex-user-injection.jsonl" <<FIXTURE
{"type":"session_meta","payload":{"cwd":"$WS"}}
{"type":"response_item","payload":{"role":"user","content":[{"text":"<skills_instructions>\n- \`r0\` = \`$WS/.agents/skills\`\n(file: r0/a/SKILL.md)\n</skills_instructions>"}]}}
FIXTURE
run_case codex_user_injection 2 "$tmp/codex-user-injection.jsonl" codex
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('codex_user_injection: clean was printed'); fi

cp "$tmp/claude-clean.jsonl" "$tmp/malformed.jsonl"
printf '{not json}\n' >>"$tmp/malformed.jsonl"
run_case malformed_jsonl 2 "$tmp/malformed.jsonl" claude
need malformed_jsonl 'JSONL として読めません'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('malformed_jsonl: clean was printed'); fi

python3 - "$tmp/deep-json.jsonl" <<'PY'
import sys

n = 100000
with open(sys.argv[1], "w") as f:
    f.write("[" * n + "]" * n + "\n")
PY
run_case malformed_deep_json 2 "$tmp/deep-json.jsonl" claude
need malformed_deep_json '入れ子が深すぎます'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('malformed_deep_json: clean was printed'); fi

python3 - "$tmp/deep-json-boundary.jsonl" <<'PY'
import sys

n = 1001
with open(sys.argv[1], "w") as f:
    f.write("[" * n + "]" * n + "\n")
PY
run_case malformed_deep_json_boundary 2 "$tmp/deep-json-boundary.jsonl" claude
need malformed_deep_json_boundary '入れ子が深すぎます'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('malformed_deep_json_boundary: clean was printed'); fi

cp "$tmp/claude-clean.jsonl" "$tmp/claude-shape-list.jsonl"
printf '[]\n' >>"$tmp/claude-shape-list.jsonl"
run_case claude_shape_list 2 "$tmp/claude-shape-list.jsonl" claude
need claude_shape_list 'JSON object ではありません'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('claude_shape_list: clean was printed'); fi

cp "$tmp/claude-clean.jsonl" "$tmp/claude-shape-attachment.jsonl"
printf '%s\n' '{"type":"attachment","attachment":"x"}' >>"$tmp/claude-shape-attachment.jsonl"
run_case claude_shape_attachment 2 "$tmp/claude-shape-attachment.jsonl" claude
need claude_shape_attachment 'Claude attachment が object ではありません'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('claude_shape_attachment: clean was printed'); fi

cp "$tmp/codex-clean.jsonl" "$tmp/codex-shape-payload.jsonl"
printf '%s\n' '{"type":"response_item","payload":"x"}' >>"$tmp/codex-shape-payload.jsonl"
run_case codex_shape_payload 2 "$tmp/codex-shape-payload.jsonl" codex
need codex_shape_payload 'Codex payload が object ではありません'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('codex_shape_payload: clean was printed'); fi

cp "$tmp/codex-clean.jsonl" "$tmp/codex-shape-content.jsonl"
printf '%s\n' '{"type":"response_item","payload":{"role":"developer","content":5}}' >>"$tmp/codex-shape-content.jsonl"
run_case codex_shape_content 2 "$tmp/codex-shape-content.jsonl" codex
need codex_shape_content 'Codex payload content が list ではありません'
if grep -qF 'result=clean' <<<"$REPLY_OUT"; then failures+=('codex_shape_content: clean was printed'); fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-context-scan: ok"
