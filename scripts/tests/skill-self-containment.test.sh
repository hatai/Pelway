#!/usr/bin/env bash
# Issue の自己完結性の規則（Issue #253）のスキル本文の
# 必須文言を固定するテスト。
# 位置づけ: このスクリプトは「必須文言がスキル本文に存在する」という観測可能な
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

# 条件1: write-issue の関連情報 — リポジトリ外の成果物は URL か判断に足る抜粋を必須。
check cond1_write_issue_external_artifact .agents/skills/write-issue/SKILL.md \
  'リポジトリ外の成果物（素案・調査文書など）を参照するときは、取得可能な URL か、判断に足る抜粋の引用を本文に残す'

# 条件2: write-issue の受け入れ条件の書き方 — 到達点の状態の欄。
check cond2_write_issue_endpoint_state .agents/skills/write-issue/SKILL.md \
  '到達点の状態を 1 行に含める' \
  'Draft PR の存在をもって完了とする' \
  '受け入れ条件に到達点の状態が書かれている'

# 分割した役割スキルの SKILL.md の大きさの上限（20KB）。超えるときは、詳細を references/ に移す。
# implement-issue は implement-issue-split-docs.test.sh が確かめる。
max_skeleton_bytes=20480
for skill in command-team coordinate-review review-pr verify-pelway; do
  skeleton_bytes=$(wc -c < "$ROOT/.agents/skills/$skill/SKILL.md")
  if ((skeleton_bytes > max_skeleton_bytes)); then
    failures+=("skeleton_size: $skill の SKILL.md が $skeleton_bytes バイトで上限 $max_skeleton_bytes バイトを超えている")
  fi
done

# 条件3: implement-issue の停止条件の表に 2 行。
check cond3_implement_issue_stop_conditions .agents/skills/implement-issue/SKILL.md \
  'Issue が依存するリポジトリ外の成果物（関連情報の URL・抜粋）に到達できない' \
  'Issue の未決事項に挙がっておらず、避けて進めることもできず、受け入れ条件の成否に関わる判断が必要'

# 条件4: 根拠・事例には一次記録への引用を必須とし、裏付けられない内容は「想定」。
check cond4a_command_team_citation docs/agents/command-team-details.md \
  '引用で裏付けられない内容は「想定」と明記する'
check cond4b_investigate_bug_citation .agents/skills/investigate-bug/SKILL.md \
  '引用で裏付けられない内容は「想定」と明記する'
check cond4c_write_pr_citation .agents/skills/write-pull-request/SKILL.md \
  '引用で裏付けられない内容は「想定」と明記する'

# 条件5: command-team の手当て・引き継ぎの前の確認（適用範囲 (a)〜(d)、対象外の明記）。
check cond5_command_team_handling_gate .agents/skills/command-team/SKILL.md \
  '手当て・引き継ぎの前の確認' \
  '対象 Issue の受け入れ条件と到達点の状態'
check cond5_command_team_handling_gate_handling .agents/skills/command-team/references/handling.md \
  '(a) PR の Draft 解除と Draft への復帰' \
  '(b) PR への main 取り込み（update-branch）と base の変更' \
  '(c) Issue のクローズと再オープン' \
  '(d) 受け入れ条件に触れる Issue 本文の変更' \
  'マージとレビュー投稿はこの確認の対象外'

# 条件6: Issue #273 — mattpocock/skills の輸入スキルの適用ルールが役割スキルに落ちている。
check cond6a_implement_issue_tdd .agents/skills/implement-issue/SKILL.md \
  'tdd' \
  '使ったスキル'
# 輸入スキルの適用ルールは skill implement-issue の詳細文書の「輸入スキル」にある。
check cond6a_implement_issue_tdd_details docs/agents/implement-issue-details.md \
  'tdd' \
  'seam は受け入れ条件から決め' \
  'codebase-design'
check cond6b_investigate_bug_diagnosing .agents/skills/investigate-bug/SKILL.md \
  'diagnosing-bugs' \
  'Phase 5' \
  'needs-info'
# 試行の割り当てでの diagnosing-bugs の読み替えと、報告に書く使ったスキルの項目は skill investigate-bug の詳細文書にある。
check cond6b_investigate_bug_diagnosing_details docs/agents/investigate-bug-details.md \
  'diagnosing-bugs' \
  '使ったスキル' \
  'Phase 1〜Phase 4 を採用する' \
  'Phase 5' \
  'needs-info'
check cond6c_command_team_grill docs/agents/external-skills.md \
  '推測で埋めずに人間に聞く' \
  '質問票' \
  '3 分類' \
  '使ったスキル'
check cond6d_review_pr_used_skills .agents/skills/review-pr/references/checks.md \
  '使ったスキル' \
  '抜き取り'
check cond6e_external_skills_doc docs/agents/external-skills.md \
  'mattpocock/skills' \
  '5863806dd4e15c63174bee4e7515a4256792ecfa' \
  'MIT License' \
  'Copyright (c) 2026 Matt Pocock'
check cond6f_readme_separate_versions README.md \
  'repo 配置の版' \
  'external-skills.md'

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
