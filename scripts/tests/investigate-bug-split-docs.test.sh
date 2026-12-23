#!/usr/bin/env bash
# skill investigate-bug の骨格（SKILL.md）と詳細文書（docs/agents/investigate-bug-details.md）の
# 分け方の文言を固定するテスト（Issue #946、Issue #997）。
# 位置づけ: 文言が文書に存在する・しないことだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や分割前後で意味が変わっていないことは評価しない（AGENTS.md「LLM judges」。意味の確認は
# PR 本文での引用と skill review-pr のレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SK=.agents/skills/investigate-bug/SKILL.md
DET=docs/agents/investigate-bug-details.md
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF -- "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

# Issue #997 で実装時に置く骨格の目標。決まり・止まる条件・手順の要点と参照が入る大きさとして 140 行を上限にする。
max_skeleton_lines=140
skeleton_lines=$(wc -l < "$ROOT/$SK")
if (( skeleton_lines > max_skeleton_lines )); then
  failures+=("skeleton_size: $SK が $skeleton_lines 行で上限 $max_skeleton_lines 行を超えている")
fi

# 骨格は、決まり・止まる条件・手順 1〜5 の見出しと要点・詳細文書への参照で構成する。
check skeleton_structure "$SK" \
  '## 決まり（毎回守る）' \
  '## 止まる条件' \
  '## 手順' \
  '### 1. 報告を読む' \
  '### 2. 修正済みでないかを確認する' \
  '### 3. 証拠を集める（本番・共有環境は読み取り専用）' \
  '### 4. 根本原因を突き止める' \
  '### 5. 報告して止まる' \
  '## 外部スキルの使い方' \
  '## 輸入スキル（mattpocock/skills）' \
  '## 引き渡し（実装は別工程）'
check skeleton_detail_references "$SK" \
  '詳細文書の「手順 1 の詳細: 報告の読み取り」' \
  '詳細文書の「手順 2 の詳細: 修正済みでないかの確認」' \
  '詳細文書の「手順 3 の詳細: 証拠の集め方」' \
  '詳細文書の「手順 4 の詳細: 根本原因のたどり方」' \
  '詳細文書の「手順 5 の詳細: 報告と Draft PR」' \
  '詳細文書の「外部スキルの使い方の詳細」'

# 止まる条件は骨格側に書く（手順 1 の不足、手順 2 の対応中、手順 4 の脆弱性の疑い、詳細文書を読めない）。
check skeleton_stop_conditions "$SK" \
  '## 止まる条件' \
  'このステップで止まる条件: 答えが無いと調べる対象が決まらない不足がある' \
  'このステップで止まる条件: 対応中の PR や Issue がある' \
  'このステップで止まる条件: 原因が脆弱性の疑い（迷ったら疑いとして扱う。' \
  'どちらかに迷ったら疑いとして扱う。' \
  'その調査の報告ファイル（`docs/worklogs/bugs/<slug>/report.md`）を作らない' \
  '- 詳細文書（`docs/agents/investigate-bug-details.md`）の節の読む条件に当たったのに、その文書または節を読めない' \
  '手順 4 で「手順 4 の詳細: 脆弱性の疑いの見分け方」の節を読めないときだけ' \
  '詳細文書の節の読む条件に当たったら、その節を読んでから進む。読めなければ進まずに止まる'

# 飛ばせないステップを骨格に明記する。
check skeleton_skip_and_priority "$SK" \
  '次のステップは skip しない（skip 不可）' \
  '`scripts/agent-team-config effective <login>` の確認（`effective` の確認）、委託記録、`Guard:` の行、helper `required-checks` による必須チェックの確認'
# 詳細文書は各節に読む条件を持ち、止まる条件を足しも外しもしない。
check details_read_conditions "$DET" \
  '各節の冒頭に読む条件を書く' \
  'この文書は止まる条件を足しも外しもしない' \
  '## 手順 1 の詳細: 報告の読み取り' \
  '読む条件: 手順 1 を行うとき。' \
  '## 手順 2 の詳細: 修正済みでないかの確認' \
  '読む条件: 手順 2 を行うとき。' \
  '## 手順 3 の詳細: 証拠の集め方' \
  '読む条件: 手順 3 を行うとき。' \
  '## 手順 3 の詳細: 領域ごとに読む文書' \
  '## 手順 4 の詳細: 根本原因のたどり方' \
  '読む条件: 手順 4 を行うとき。' \
  '## 手順 4 の詳細: 脆弱性の疑いの見分け方' \
  '## 手順 5 の詳細: 報告と Draft PR' \
  '読む条件: 手順 5 を行うとき。' \
  '## 外部スキルの使い方の詳細' \
  '読む条件: 手順 3 で外部スキルを読むとき。' \
  '## 輸入スキル: 試行の割り当てでの diagnosing-bugs'

# 詳細文書は保護対象パス: implement-issue 手順 8 の委託しないパスの一覧と、review-pr の main の版に従う規則。
check protected_path_implement .agents/skills/implement-issue/SKILL.md \
  '`docs/agents/implement-issue-details.md`・`docs/agents/investigate-bug-details.md`・どのディレクトリ' \
  '`docs/agents/investigate-bug-details.md` は skill `investigate-bug` の手順として読まれる定義を持つ詳細文書'
check protected_path_review_pr .agents/skills/review-pr/SKILL.md \
  '詳細文書 `docs/agents/implement-issue-details.md`・`docs/agents/investigate-bug-details.md` を含む）と AGENTS.md だけ'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS: investigate-bug-split-docs"
