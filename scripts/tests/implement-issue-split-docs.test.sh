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
  '### 8. レビューを頼む' \
  '### 9. 指摘を扱い、マージする'
check_absent steps_8_heading_not_in_details "$DET" '### 8. レビューを頼む'
check_absent steps_9_heading_not_in_details "$DET" '### 9. 指摘を扱い、マージする'

# 止まる条件の正本は骨格側の表に置く。
check skeleton_stop_conditions "$SK" \
  '## 止まる条件' \
  '止まる条件の正本は「止まる条件」の表である' \
  '| 詳細文書の節か `references/` のファイルの読む条件に当たったのに、読めない |'

# 終了した様式への参照は残さない。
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

# レビュー担当は、詳細文書も main の版で読む。
check protected_path_review_pr .agents/skills/review-pr/SKILL.md \
  '`docs/agents/implement-issue-details.md`・`docs/agents/investigate-bug-details.md` を含む）と `AGENTS.md` だけ'

# 普通の gh で進める手順なので、旧経路の道具・名義・レビュー専用インスタンス・委託の記録を手順書に残さない。
# pelway-dev[bot] は、前の名義で書かれた記録を読む行だけに残る。
# pelway-review は、レビュー結果の書き手を表す login（pelway-review[bot]）の形だけを認める（Issue #1539）。
for f in "$ROOT"/.agents/skills/{review-pr,implement-issue}/{SKILL.md,references/*.md} "$ROOT/$DET"; do
  for p in 'scripts/agent-gh' 'pelway-qa' 'codex_review' 'claude_review' 'devin_review' 'coordinate-review' '[review-request]' 'runtimeMode'; do
    check_absent old_route "${f#"$ROOT"/}" "$p"
  done
  # grep -q へのパイプは、pipefail のもとで sed が SIGPIPE で落ちると一致を見落とす。
  rest="$(sed 's/pelway-review\[bot\]//g' "$f")"
  if [[ "$rest" == *pelway-review* ]]; then
    failures+=("old_route: ${f#"$ROOT"/} に残っている: pelway-review（書き手の login 以外）")
  fi
done

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS: implement-issue-split-docs"
