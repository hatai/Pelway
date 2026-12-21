#!/usr/bin/env bash
# 作業ログの定期キュレーション（Issue #308）の正本の
# 必須文言を固定するテスト。
# 位置づけ: このスクリプトは「必須文言が正本に存在する」という観測可能な
# 事実だけを確かめる決定的な検査（wording pin）であり、受け入れ条件の意味や仕様の整合性は評価しない
# （AGENTS.md「LLM judges」: 自然言語の意味の評価は rubric 付きの LLM judge が担い、
# 決定的な検査は観測可能な効果に限る。語句が残っていれば矛盾した記述でも通るため、
# 意味の確認は PR 本文での引用と skill review-pr のレビューで行う）。
# 文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

CT=.agents/skills/command-team/SKILL.md
# 改善ループの本文（定期キュレーションを含む）は skill command-team から詳細文書へ移した（Issue #945）。
CTD=docs/agents/command-team-details.md
RB=docs/agents/grokbot-runbook.md

# 条件1: command-team の改善ループ（詳細文書）に、定期キュレーションの位置づけが書かれていること
# （レビュー指摘を入口とする既存ループとの役割分担、提案までで正本を直接編集しないこと、
# 候補を同じ候補プールと事前承認の条件に載せること）。
# 骨格（skill 本文）にも、提案までで正本を直接編集しない禁止が残っていること。
check cond1_positioning "$CTD" \
  '### 定期キュレーション' \
  'worklog 群と implementer-record コメント' \
  'レビュー指摘' \
  '候補' \
  '同じ候補プール' \
  '候補への事前承認と割り当て' \
  '直接編集しない'
check cond1_skeleton_stop "$CT" \
  'キュレーションは候補の提案までとし、正本（AGENTS.md、スキル、runbook）を直接編集しない'

# 条件2: runbook に実行手順があること（頻度＝週1回、対象＝worklog 群、
# 観点＝繰り返しの型・正本と実態のずれ・長期間動いていない待ち、出力＝worklog への候補リスト）。
check cond2_procedure "$RB" \
  '## 12. 作業ログの定期キュレーション' \
  '週 1 回' \
  'worklog 群と implementer-record コメント' \
  '繰り返し' \
  '正本' \
  '長期間動いていない待ち' \
  '候補リスト'

# 条件3: 初回の走査が実施され、候補リスト（候補が無い場合はその旨）が
# worklog に残っていること（docs/worklogs/<日付>-curation.md）。
curation_file=""
for f in "$ROOT"/docs/worklogs/*-curation.md; do
  [[ -e "$f" ]] || continue
  if grep -q '候補' "$f"; then
    curation_file="$f"
    break
  fi
done
if [[ -z "$curation_file" ]]; then
  failures+=("cond3_scan: docs/worklogs/ に候補リストを含む <日付>-curation.md が無い")
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "worklog-curation: ok"
