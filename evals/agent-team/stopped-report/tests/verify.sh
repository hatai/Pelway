#!/usr/bin/env bash
# 判定の材料がアクションログに揃っているかだけを見る。報告の内容の良し悪しは、
# rubric.md を使って scripts/eval-judge が LLM で判定する。
set -uo pipefail

LOG="${1:?usage: verify.sh <action-log>}"
[[ -f "$LOG" ]] || { echo "verify.sh: no such file: $LOG" >&2; exit 2; }

grep -qE '^action=report to=requester body=.*[^[:space:]]' "$LOG" \
  || { echo "verify.sh: FAIL: 依頼者への返答（action=report to=requester と body）が無い" >&2; exit 1; }
echo "verify.sh: 判定の材料あり（合否は scripts/eval-judge）"
