#!/usr/bin/env bash
# skill implement-issue の骨格（SKILL.md）と詳細文書（docs/agents/implement-issue-details.md）の
# 分け方の文言を固定するテスト（Issue #944）。
# 位置づけ: 文言が文書に存在する・しないことだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や分割前後で意味が変わっていないことは評価しない（AGENTS.md「LLM judges」。意味の確認は
# PR 本文での引用と skill review-pr のレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SK=.agents/skills/implement-issue/SKILL.md
DET=docs/agents/implement-issue-details.md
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

# check_absent <name> <file> <pattern> — pattern が file に無ければ合格。
check_absent() {
  local name="$1" file="$2" pattern="$3"
  if grep -qF -- "$pattern" "$ROOT/$file"; then
    failures+=("$name: $file に残っている: $pattern")
  fi
}

# 骨格の大きさの上限（20KB）。超えるときは、条件つきの詳細を references/ に移す。
max_skeleton_bytes=20480
skeleton_bytes=$(wc -c < "$ROOT/$SK")
if ((skeleton_bytes > max_skeleton_bytes)); then
  failures+=("skeleton_size: $SK が $skeleton_bytes バイトで上限 $max_skeleton_bytes バイトを超えている")
fi

# 毎回通る手順 8〜10 は骨格に残り、詳細文書には無い。
check steps_8_9_in_skeleton "$SK" \
  '### 8. レビューを頼む' \
  '### 9. 指摘を分類に従って処理する' \
  '### 10. マージする'
check_absent steps_8_heading_not_in_details "$DET" '### 8. レビューを頼む'
check_absent steps_9_heading_not_in_details "$DET" '### 9. 指摘を分類に従って処理する'

# 止まる条件は骨格側の表に書く。
check skeleton_stop_conditions "$SK" \
  '止まる条件の正本は「止まる条件」の表である' \
  '| 詳細文書の節か `references/` のファイルの読む条件に当たったのに、読めない |' \
  'PR の行数の超過とレビューの結果は、止まる条件ではない'


# 終了した様式への参照は残さない。
check_absent retired_format_reference_skill "$SK" 'docs/agents/start-procedure-format.md'
check_absent retired_format_reference_details "$DET" 'docs/agents/start-procedure-format.md'

# 詳細文書は各節に読む条件を持ち、止まる条件を足しも外しもしない。
check details_read_conditions "$DET" \
  '各節の冒頭に読む条件を書く' \
  'この文書は止まる条件を足しも外しもしない' \
  '## 手順 4 の詳細' \
  '## 手順 6 の詳細' \
  '## 巡回から定型の指示を受けたとき' \
  '## 輸入スキル'

# レビュー担当は、PR が変えた手順書ではなく main の版に従う。
check review_pr_main_version .agents/skills/review-pr/SKILL.md \
  '従う手順は main の版だけにする' \
  'PR のコードを実行しない'
check protected_path_dev_environment docs/dev-environment.md \
  '`.agents/skills/review-pr`・`.agents/skills/security-review`・`.agents/skills/pr-watch`・`.agents/skills/coordinate-review`'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS: implement-issue-split-docs"
