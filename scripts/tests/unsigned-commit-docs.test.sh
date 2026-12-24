#!/usr/bin/env bash
# 未署名コミットの既定の扱い（Issue #1338）の正本の見出しと、ほかの文書からの参照があることを確かめるテスト。
# 位置づけ: 文言の存在の確認（wording pin）で、ほかの文書が読む見出しと参照だけを見る。規則の意味や整合性は
# 確かめない（AGENTS.md「LLM judges」。意味は skill review-pr のレビューで正本を読んで確かめる）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local file="$1" p
  shift
  for p in "$@"; do
    if ! grep -qF -- "$p" "$ROOT/$file"; then
      failures+=("$file に無い: $p")
    fi
  done
}

# 正本の見出しと、正本が指す main の取り込みの節・項の見出し。
check .agents/skills/command-team/SKILL.md \
  '#### 未署名コミットの既定の扱い' \
  '### main の取り込みのあとの確認'
check .agents/skills/command-team/references/merge.md \
  '「main の取り込みのあとの確認」の「未署名の merge コミット」に当たるもの'
check .agents/skills/command-team/references/rounds.md \
  '- 未署名の merge コミット: '

# 照合する役割が読む文書から、正本の見出しへの参照。
# shellcheck disable=SC2016 # バッククォートは文書の文字そのもの
ref='skill `command-team` の「マージ」の「未署名コミットの既定の扱い」'
check .agents/skills/implement-issue/references/review.md \
  "レビューを委託する前に、${ref}の照合を行う"
check .agents/skills/implement-issue/references/results.md \
  "Draft の解除の直前に、${ref}の照合を行う"
check docs/agents/grokbot-runbook.md \
  "QA 待ちの判定の前に、${ref}の照合を行い" \
  "対象 PR の未署名コミットについて ${ref}の照合を行い"
check docs/superpowers/specs/agent-team.md "$ref"
check docs/agents/decisions.md '「マージ」の「未署名コミットの既定の扱い」'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "unsigned-commit-docs: ok"
