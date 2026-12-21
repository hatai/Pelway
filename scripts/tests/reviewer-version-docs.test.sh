#!/usr/bin/env bash
# reviewer-version の記録と仮説対応表の必須文言を固定する wording pin。
# 文言の存在だけを確かめ、意味の判定はレビューに委ねる。
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()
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
check reviewer_version_review_pr .agents/skills/review-pr/SKILL.md \
  '<!-- reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver> -->' \
  'reviewer-version 行と末尾の `Reviewer:` 行の値の決め方は skill `coordinate-review` の「Reviewer 行と reviewer-version」に従う'
check reviewer_version_coordinate .agents/skills/coordinate-review/SKILL.md \
  '`Reviewer:` の直前に reviewer-version の 1 行を必ず書く' \
  '値にはそのレビューで実際に使ったものを書き、前のレビューから写さない' \
  'worktree の手順に従うときは `git log -1 --format=%H` で読んだ worktree の HEAD の SHA' \
  'GitHub API で main の版の手順書を読んだときは `<instructions sha>`' \
  'GitHub Action として実行していない現在の委託・指揮役スレッドでは action=none' \
  'taxonomy には、実際に従った指示の版にある docs/agents/review-finding-classes.md にある「分類表の版」'
check reviewer_version_round_summary .agents/skills/coordinate-review/SKILL.md \
  'reviewer-version: instructions=<sha> action=<ver> model=<id> taxonomy=<ver>' \
  '処理したレビューの reviewer-version 行から写す'
check taxonomy_version docs/agents/review-finding-classes.md \
  '分類表の版: 1' \
  '分類表を変えるときは版を 1 つ進める'
check hypothesis_register docs/agents/review-round-analysis.md \
  '| 5 | 主担当の継続は、交代 round の新規 must-fix を減らす |' \
  '| 12 | レビュワーの自己改善ループは、誤検知と重大な見落としを減らす |'
if ! table_errors="$(python3 - "$ROOT/docs/agents/review-round-analysis.md" <<'PY'
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
errors = []
if not any(line.strip() == "| # | 仮説 | 判定 | 根拠 |" for line in lines):
    errors.append("表の見出し行 `| # | 仮説 | 判定 | 根拠 |` が無い")
rows = {}
for line in lines:
    stripped = line.strip()
    if not stripped.startswith("|"):
        continue
    cells = [cell.strip() for cell in stripped.strip("|").split("|")]
    if len(cells) == 4 and cells[0].isdigit():
        rows[cells[0]] = cells
allowed = {"支持", "条件付き支持", "一部支持", "未判定"}
for number in range(5, 13):
    row = rows.get(str(number))
    if row is None:
        errors.append(f"仮説 {number} の行が無い")
    elif row[2] not in allowed:
        errors.append(f"仮説 {number} の判定が許可された値ではない: {row[2] or '(空)'}")
    elif not row[3]:
        errors.append(f"仮説 {number} の根拠が空")
if errors:
    print("\n".join(errors))
    sys.exit(1)
PY
)"; then
  failures+=("hypothesis_register_table: $table_errors")
fi
if ((${#failures[@]})); then
  printf 'FAIL: %s
' "${failures[@]}" >&2
  exit 1
fi
echo 'reviewer-version-docs: ok'
