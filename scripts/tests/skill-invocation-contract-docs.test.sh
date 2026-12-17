#!/usr/bin/env bash
# 役割別スキルの明示呼び出し契約を固定するテスト（Issue #1242）。
# 位置づけ: 文言と frontmatter の存在だけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 実際に自動参照されないことの意味評価はしない（AGENTS.md「LLM judges」。実測は PR 本文に記録する）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

skills=(
  command-team
  implement-issue
  review-pr
  verify-pelway
  investigate-bug
)

for name in "${skills[@]}"; do
  file="$ROOT/.agents/skills/$name/SKILL.md"
  if [[ ! -f "$file" ]]; then
    failures+=("$name: SKILL.md が無い")
    continue
  fi
  frontmatter="$(awk 'NR == 1 && $0 == "---" { inside = 1; next } inside && $0 == "---" { exit } inside { print }' "$file")"
  if grep -qF 'disable-model-invocation: true' <<<"$frontmatter"; then
    failures+=("$name: Claude Code で名前指しが Skill ツールに拒否されるため disable-model-invocation: true が残っている")
  fi
  if ! grep -qF 'Do not invoke automatically' <<<"$frontmatter" \
      || ! grep -qF 'Use only when the exact skill name' <<<"$frontmatter"; then
    failures+=("$name: description に明示指名限定の説明が無い")
  fi
  if ! grep -qF '名前を指されたら `.agents/skills/'"$name"'/SKILL.md` を読んで適用する' "$file"; then
    failures+=("$name: SKILL.md に呼び出し契約が無い")
  fi
done

spec="$ROOT/docs/superpowers/specs/agent-team.md"
if [[ ! -f "$spec" ]]; then
  failures+=("agent-team.md が無い")
else
  for pattern in \
    '役割別スキルは、プロンプトで名前を指されたときだけ使う' \
    '名前を指されたエージェントは `.agents/skills/<name>/SKILL.md` を読んで適用する' \
    'Skill ツールの一覧や起動可否に依存しない' \
    '`disable-model-invocation: true` は対象スキルに付けない'; do
    if ! grep -qF -- "$pattern" "$spec"; then
      failures+=("agent-team.md に無い: $pattern")
    fi
  done
fi

agents="$ROOT/AGENTS.md"
if [[ ! -f "$agents" ]]; then
  failures+=("AGENTS.md が無い")
else
  for pattern in \
    'description との意味の一致だけでは呼び出さない' \
    '名前を指されたら `.agents/skills/<name>/SKILL.md` を読んで適用する' \
    'Skill ツールが無い、または起動できないときも同じ手順にする' \
    '適用中の手順が節を指定して参照するときは、その参照に従う'; do
    if ! grep -qF -- "$pattern" "$agents"; then
      failures+=("AGENTS.md に無い: $pattern")
    fi
  done
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS: skill-invocation-contract-docs"
