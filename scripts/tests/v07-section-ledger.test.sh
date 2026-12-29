#!/usr/bin/env bash
# docs/technical/v0.7/verification/verify.py の節台帳検査のテスト。
# 実ファイルを書き換えず、複製した v0.7 ツリーで行番号ずれと未登録節を検出できることを確かめる。
set -uo pipefail

failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BASE="$ROOT/base"
mkdir -p "$BASE/docs/technical/v0.7"
cp -a "$REPO/docs/technical/v0.7/." "$BASE/docs/technical/v0.7/"
for entry in "$REPO/docs"/*; do
  name="${entry##*/}"
  [[ "$name" == technical ]] || ln -s "$entry" "$BASE/docs/$name"
done
for entry in "$REPO/docs/technical"/*; do
  name="${entry##*/}"
  [[ "$name" == v0.7 ]] || ln -s "$entry" "$BASE/docs/technical/$name"
done

# 02 の「調査を受けた採否」が3つの台帳へ登録されている。
python3 - "$BASE/docs/technical/v0.7" <<'PY' || failures+=("research adoption section is not registered in all ledgers")
import json,sys
from pathlib import Path
root=Path(sys.argv[1])
cur=json.loads((root/'verification/current-sections.json').read_text())
sections=cur['02-stack-comparison.md']
if not any(s['heading']=='## 調査を受けた採否' and s['anchor']=='調査を受けた採否' for s in sections):
    raise SystemExit(1)
rows=json.loads((root/'verification/section-correspondence.json').read_text())
if not any(r['target']=='body/02-stack-comparison.md#調査を受けた採否' for r in rows):
    raise SystemExit(1)
if 'body/02-stack-comparison.md#調査を受けた採否' not in (root/'source-correspondence.md').read_text():
    raise SystemExit(1)
PY

copy_case() {
  local name="$1"
  mkdir -p "$ROOT/$name"
  cp -a "$BASE/." "$ROOT/$name/"
}

run_verify() {
  local name="$1"
  VERIFY_RC=0
  python3 "$ROOT/$name/docs/technical/v0.7/verification/verify.py" >"$ROOT/$name.out" 2>&1 || VERIFY_RC=$?
}

# 何も変えない複製では verify.py が通る。
copy_case pass
run_verify pass
[[ "$VERIFY_RC" == 0 ]] || failures+=("unmodified copy: exit $VERIFY_RC, want 0")
python3 - "$ROOT/pass.out" <<'PY' || failures+=("unmodified copy: static_pass is not true or errors remain")
import json,sys
result=json.load(open(sys.argv[1]))
if not result['static_pass'] or result['current_sections_without_mapping']:
    raise SystemExit(1)
PY

# 台帳の line を1つずらすと、厳密な行番号検査で失敗する。
copy_case shifted
python3 - "$ROOT/shifted/docs/technical/v0.7/verification/current-sections.json" <<'PY'
import json,sys
path=sys.argv[1]
data=json.load(open(path))
for section in data['02-stack-comparison.md']:
    if section['anchor']=='ch02-s07':
        section['line']+=1
        break
else:
    raise SystemExit('test fixture lacks ch02-s07')
open(path,'w').write(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
PY
run_verify shifted
[[ "$VERIFY_RC" != 0 ]] || failures+=("shifted line: exit 0, want failure")
grep -qF 'line mismatch: body/02-stack-comparison.md#ch02-s07' "$ROOT/shifted.out" ||
  failures+=("shifted line: output lacks the line mismatch entry")

# 明示アンカーの直後に見出しがある節を台帳から消すと、未登録節として失敗する。
copy_case missing
python3 - "$ROOT/missing/docs/technical/v0.7/verification/current-sections.json" <<'PY'
import json,sys
path=sys.argv[1]
data=json.load(open(path))
sections=data['02-stack-comparison.md']
data['02-stack-comparison.md']=[s for s in sections if s['anchor']!='ch02-s07']
if len(data['02-stack-comparison.md'])==len(sections):
    raise SystemExit('test fixture lacks ch02-s07')
open(path,'w').write(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
PY
run_verify missing
[[ "$VERIFY_RC" != 0 ]] || failures+=("missing section: exit 0, want failure")
grep -qF 'unregistered section: body/02-stack-comparison.md#ch02-s07' "$ROOT/missing.out" ||
  failures+=("missing section: output lacks the unregistered section entry")

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}" >&2
  exit 1
fi
printf 'ok v07-section-ledger\n'
