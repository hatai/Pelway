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

# 毎回通る手順 8〜9 は骨格に残り、詳細文書には無い。
check steps_8_9_in_skeleton "$SK" \
  '### 8. レビューを委託する' \
  '### 9. レビュー結果を処理する'
check_absent steps_8_heading_not_in_details "$DET" '### 8. レビューを委託する'
check_absent steps_9_heading_not_in_details "$DET" '### 9. レビュー結果を処理する'

# 止まる条件は骨格側に書く（手順 6 の pr-size、手順 8 の missing、手順 9 の 設定の不備:、詳細文書を読めない行）。
check skeleton_stop_conditions "$SK" \
  'このステップで止まる条件: `mise run pr-size` が追加 800 行または削除 2000 行の上限を超える' \
  '`effective` の JSON の `missing` に担当（codex）が入る' \
  'このステップで止まる条件（「止まる条件」の表の行）: `error:` が `設定の不備:` で始まる `failed`' \
  '| 詳細文書（`docs/agents/implement-issue-details.md`）の節か `references/` のファイルの読む条件に当たったのに、読めない |' \
  'このステップで止まる条件: PR に未解消の `[review-invalid]` の記録が 1 件でもある'

check skeleton_resign_failure_evidence "$SK" \
  '`scripts/agent-gh` の終了コードと再署名失敗の stderr、対象 branch・head'
check push_resign_failure_evidence .agents/skills/implement-issue/references/push.md \
  '失敗の evidence（`scripts/agent-gh` の終了コードと再署名失敗の stderr の該当行など）'

# 飛ばせないステップを骨格に明記し、終了した様式への参照は残さない。
check skeleton_skip_and_priority "$SK" \
  '次のステップを飛ばさない（skip 不可）: 委託の前と Draft の解除の直前の `effective` の確認、委託記録、`Guard:` の行、helper `required-checks` の確認' \
  '正本は「止まる条件」の表である'
check_absent retired_format_reference_skill "$SK" 'docs/agents/start-procedure-format.md'
check_absent retired_format_reference_details "$DET" 'docs/agents/start-procedure-format.md'

# 詳細文書は各節に読む条件を持ち、止まる条件を足しも外しもしない。
check details_read_conditions "$DET" \
  '各節の冒頭に読む条件を書く' \
  'この文書は止まる条件を足しも外しもしない' \
  '## 手順 4 の詳細' \
  '## 手順 6 の詳細' \
  '## 手順 7 の詳細' \
  '## 巡回から定型の指示を受けたとき' \
  '## 輸入スキル'

# 詳細文書は保護対象パス: 手順 8 の委託しないパスの一覧と、review-pr の main の版に従う規則。
check protected_path_implement .agents/skills/implement-issue/references/review.md \
  '`.agents/skills/pr-watch/`・`.agents/skills/coordinate-review/`・`docs/agents/implement-issue-details.md`・' \
  '`.agents/skills/coordinate-review/` は `review-pr` が反論・撤回の台帳・Reviewer 行と投稿確認の手順として従わせるスキル'
check protected_path_review_pr .agents/skills/review-pr/SKILL.md \
  '従う手順は、自分の worktree（main）にあるスキル（スキルが手順として読ませる詳細文書 `docs/agents/implement-issue-details.md`・`docs/agents/investigate-bug-details.md` を含む）と AGENTS.md だけ' \
  '従う手順（AGENTS.md・skill・その詳細文書）は指示に従って GitHub API で main の版を読み'
check protected_path_dev_environment docs/dev-environment.md \
  '`.agents/skills/review-pr`・`.agents/skills/security-review`・`.agents/skills/pr-watch`・`.agents/skills/coordinate-review`'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS: implement-issue-split-docs"
