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

frontmatter_value() {
  local file="$1" key="$2" frontmatter parsed
  frontmatter="$(awk '
    NR == 1 && $0 == "---" { inside = 1; next }
    inside && $0 == "---" { exit }
    inside { print }
  ' "$file")"
  if parsed="$(printf '%s\n' "$frontmatter" | yq eval ".[\"$key\"]" - 2>/dev/null)"; then
    if [[ "$parsed" == null ]]; then
      parsed=""
    fi
    printf '%s' "$parsed"
    return 0
  fi
  printf '%s\n' "$frontmatter" | awk -v key="$key" '
    {
      line = $0
      sub(/^[[:space:]]+/, "", line)
      if (index(line, key) == 1) {
        rest = substr(line, length(key) + 1)
        if (rest ~ /^[[:space:]]*:/) {
          sub(/^[[:space:]]*:[[:space:]]*/, "", rest)
          sub(/[[:space:]]+$/, "", rest)
          print rest
          exit
        }
      }
    }
  '
}

unquote() {
  local value="$1"
  if ((${#value} >= 2)) && {
    { [[ ${value:0:1} == '"' && ${value: -1} == '"' ]]; } ||
    { [[ ${value:0:1} == "'" && ${value: -1} == "'" ]]; }
  }; then
    value="${value:1:-1}"
  fi
  printf '%s' "$value"
}

check_skill_file() {
  local name="$1" file="$2" problems=0
  local flag_raw flag_value flag_lower frontmatter_name description expected

  if [[ ! -f "$file" ]]; then
    printf '%s\n' "$name: SKILL.md が無い"
    return 1
  fi

  flag_raw="$(frontmatter_value "$file" disable-model-invocation)"
  if [[ -n "$flag_raw" ]]; then
    flag_value="$(unquote "$flag_raw")"
    flag_lower="${flag_value,,}"
    case "$flag_lower" in
      true|yes|on)
        printf '%s\n' "$name: Claude Code で名前指しが Skill ツールに拒否されるため有効な disable-model-invocation が残っている"
        problems=$((problems + 1))
        ;;
    esac
  fi

  frontmatter_name="$(unquote "$(frontmatter_value "$file" name)")"
  if [[ "$frontmatter_name" != "$name" ]]; then
    printf '%s\n' "$name: frontmatter の name が対象スキル名に一致しない"
    problems=$((problems + 1))
  fi

  description="$(unquote "$(frontmatter_value "$file" description)")"
  expected="Internal role instructions. Do not invoke automatically. Use only when the exact skill name $name appears in the prompt."
  if [[ "$description" != "$expected" ]]; then
    printf '%s\n' "$name: description の値が明示指名限定の文と対象スキル名に一致しない"
    problems=$((problems + 1))
  fi

  if ! grep -qF '名前を指されたら `.agents/skills/'"$name"'/SKILL.md` を読んで適用する' "$file"; then
    printf '%s\n' "$name: SKILL.md に呼び出し契約が無い"
    problems=$((problems + 1))
  fi
  if [[ "$name" == review-pr ]] &&
     ! grep -qF '委託レビューでは、この入口の案内より取得元の固定を優先し、従う手順は GitHub API で解決した main の承認済みの版に限る' "$file"; then
    printf '%s\n' "$name: 委託レビューの main 固定の優先順位が無い"
    problems=$((problems + 1))
  fi
  if [[ "$name" == verify-pelway ]] &&
     ! grep -qF 'レビュー担当（review-pr）はこのスキルを使わない' "$file"; then
    printf '%s\n' "$name: レビュー担当の除外が無い"
    problems=$((problems + 1))
  fi
  return "$problems"
}

for name in "${skills[@]}"; do
  file="$ROOT/.agents/skills/$name/SKILL.md"
  while IFS= read -r failure; do
    failures+=("$failure")
  done < <(check_skill_file "$name" "$file")
done

# 上の検査が、有効なフラグの揺れと対象スキル名の取り違えを拾うことを確かめる mutation 確認。
selftest_dir="$(mktemp -d)"
trap 'rm -rf -- "$selftest_dir"' EXIT
insert_after_line2() {
  local source="$1" dest="$2" insert="$3"
  awk -v insert="$insert" 'NR == 2 { print; print insert; next } { print }' "$source" >"$dest"
}

fixture_source="$ROOT/.agents/skills/command-team/SKILL.md"
mutation_n=0
for flagline in \
  'disable-model-invocation:  "true"' \
  'disable-model-invocation:true' \
  "disable-model-invocation: 'true'" \
  'disable-model-invocation: true # comment' \
  'disable-model-invocation: "true" # comment'; do
  mutation_n=$((mutation_n + 1))
  mutation_file="$selftest_dir/flag-$mutation_n.md"
  insert_after_line2 "$fixture_source" "$mutation_file" "$flagline"
  if check_skill_file command-team "$mutation_file" >/dev/null; then
    failures+=("selftest: 有効な disable-model-invocation を見逃した（$flagline）")
  fi
done

wrong_name_file="$selftest_dir/wrong-name.md"
sed 's/exact skill name command-team/exact skill name review-pr/' "$fixture_source" >"$wrong_name_file"
if check_skill_file command-team "$wrong_name_file" >/dev/null; then
  failures+=("selftest: description の対象スキル名の取り違えを見逃した")
fi

wrong_frontmatter_name_file="$selftest_dir/wrong-frontmatter-name.md"
sed 's/^name: command-team$/name: review-pr/' "$fixture_source" >"$wrong_frontmatter_name_file"
if check_skill_file command-team "$wrong_frontmatter_name_file" >/dev/null; then
  failures+=("selftest: frontmatter の対象スキル名の取り違えを見逃した")
fi

spec="$ROOT/docs/superpowers/specs/agent-team.md"
if [[ ! -f "$spec" ]]; then
  failures+=("agent-team.md が無い")
else
  for pattern in \
    '役割別スキルは、プロンプトで名前を指されたときだけ使う' \
    '名前を指されたエージェントは `.agents/skills/<name>/SKILL.md` を読んで適用する' \
    'Skill ツールの一覧や起動可否に依存しない' \
    '役割ごとに定められた手順の取得元を優先する' \
    '委託レビューでは、worktree の版ではなく GitHub API で解決した main の承認済みの版に従う' \
    '`disable-model-invocation: true` は対象スキルに付けない' \
    'Claude Code 2.1.348 ではこのフラグがあるとスレッド内のモデルによる名前指しの Skill 呼び出しが拒否される'; do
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
    'Invoke the role skills' \
    'only when the exact skill name appears in a user or thread prompt' \
    'Do not invoke them merely because a task matches their descriptions' \
    'read and apply `.agents/skills/<name>/SKILL.md`' \
    'use the same procedure when the Skill tool is absent or cannot start it' \
    'When an active procedure references a section, follow that reference' \
    'Role-specific rules about where instructions are read from take precedence' \
    'delegated reviews follow the approved `main` version'; do
    if ! grep -qF -- "$pattern" "$agents"; then
      failures+=("AGENTS.md に無い: $pattern")
    fi
  done

  defaults_agent_workflow="$(awk '
    $0 == "## Defaults" { in_defaults = 1; next }
    in_defaults && $0 ~ /^## / { exit }
    in_defaults && $0 == "### Agent workflow" { in_section = 1; next }
    in_defaults && in_section && $0 ~ /^### / { exit }
    in_defaults && in_section { print }
  ' "$agents")"
  if ! grep -qF 'Invoke the role skills' <<<"$defaults_agent_workflow"; then
    failures+=("AGENTS.md: 呼び出し規則が Defaults の Agent workflow に無い")
  fi
  hard_rules="$(awk '
    $0 == "## Hard rules" { inside = 1; next }
    inside && $0 ~ /^## / { exit }
    inside { print }
  ' "$agents")"
  if grep -qF 'Invoke the role skills' <<<"$hard_rules" || grep -qF '役割別スキル（' <<<"$hard_rules"; then
    failures+=("AGENTS.md: 呼び出し規則が Hard rules に残っている")
  fi
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS: skill-invocation-contract-docs"
