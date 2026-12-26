#!/usr/bin/env bash
# Issue #802 の BYOK 提供元規約リスク表の構造を確かめる。
# 位置づけ: 文書・表・URL・索引・作業ログの存在という観測可能な事実だけを確かめる
# 決定的な検査であり、規約の解釈や表の意味が正しいかは評価しない。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ROOT
failures=()

if ! /usr/bin/python3 -I <<'PY'
import os
import pathlib
import re
import sys

root = pathlib.Path(os.environ["ROOT"])
errors = []
doc = root / "docs" / "research" / "byok-provider-terms.md"
if not doc.is_file():
    errors.append("doc_missing: docs/research/byok-provider-terms.md が無い")
else:
    text = doc.read_text(encoding="utf-8")
    lines = text.splitlines()
    rows = []
    in_table_section = False
    for line in lines:
        if line.strip() == "## 提供元 × 使い方の表":
            in_table_section = True
            continue
        if in_table_section and line.startswith("## "):
            break
        if not in_table_section or not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if not cells or cells[0] in {"提供元", "---"} or (cells[0] and set(cells[0]) <= set("-: ")):
            continue
        rows.append((line, cells))
    if len(rows) < 6:
        errors.append(f"table_rows: 提供元ごとの表の行が {len(rows)} 行だけ（6 行以上必要）")
    providers_in_rows = {cells[0] for _, cells in rows}
    for provider in ("Z.ai", "OpenAI", "Vertex AI"):
        if provider not in providers_in_rows:
            errors.append(f"provider_missing: {provider} が表の 1 列目に無い")
    for index, (row, cells) in enumerate(rows, 1):
        if not cells[0]:
            errors.append(f"provider_empty: 表の {index} 行目の提供元が空")
        if len(cells) < 5 or not re.search(r"https://[^)\s|]+", cells[4]):
            errors.append(f"source_url: 表の {index} 行目の出典に https URL が無い")

readme = root / "docs" / "research" / "README.md"
if not readme.is_file():
    errors.append("readme_missing: docs/research/README.md が無い")
else:
    readme_text = readme.read_text(encoding="utf-8")
    if "[BYOK の提供元の規約上のリスク](byok-provider-terms.md)" not in readme_text:
        errors.append("readme_row: docs/research/README.md に byok-provider-terms.md への行が無い")

worklog = root / "docs" / "worklogs" / "issue-802.md"
if not worklog.is_file():
    errors.append("worklog_missing: docs/worklogs/issue-802.md が無い")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
PY
then
  failures+=("structure")
fi

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "byok-provider-terms-docs: ok"
