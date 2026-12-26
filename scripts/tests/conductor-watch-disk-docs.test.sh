#!/usr/bin/env bash
# 見張りの DISK 行（Issue #861）の説明が runbook の「指揮役の定期巡回（スケジュール起床）」にあることの
# テスト。位置づけ: 文言が存在することだけを確かめる決定的な検査（wording pin）であり、意味は評価しない
# （AGENTS.md「LLM judges」。意味の確認はレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RUNBOOK="$ROOT/docs/agents/grokbot-runbook.md"
failures=()

# 節の中の、DISK low で始まる箇条書きの 1 行
line="$(awk '
  index($0, "### 指揮役の定期巡回（スケジュール起床）") == 1 { in_sec = 1; next }
  in_sec && /^##/ { exit }
  in_sec && index($0, "- `DISK low since=<時刻> avail_gb=<整数>`") == 1 { print }
' "$RUNBOOK")"
[[ -n "$line" ]] || failures+=("定期巡回の節に DISK low の箇条書きが無い")
for p in '`DISK recovered since=<最初に下回った時刻> avail_gb=<整数>`' '「9. 片付け」のディスクの逼迫の手順に入り' '毎回の巡回で見張りの状態ディレクトリ' '`disk_low`'; do
  [[ "$line" == *"$p"* ]] || failures+=("DISK low の箇条書きに無い: $p")
done

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "conductor-watch-disk-docs: ok"
