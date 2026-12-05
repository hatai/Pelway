#!/usr/bin/env bash
# Issue #1034: codeql.yml の配線の固定。倒すべき筋:
#   - PR トリガーが復活すると PR ごとのスキャン（削減対象）が戻る
#   - main push / 週次 schedule / 手動実行のどれかが欠けると検査自体が止まる
#   - 言語マトリクスから言語が落ちるとその言語のスキャンが消える
#   - rust の build-mode: none が欠けると非対応モードで初期化が失敗する
#   - security-events: write が欠けると結果のアップロードが権限不足で失敗する
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WF="$ROOT/.github/workflows/codeql.yml"
failures=()

[[ -f "$WF" ]] || { echo "FAIL: .github/workflows/codeql.yml が無い"; exit 1; }

q() { yq eval "$1" "$WF" 2>/dev/null; }

# YAML 1.1 では on が true に解釈されることがあるため両方見る
key_on() {
  if yq eval 'has("on")' "$WF" 2>/dev/null | grep -q true; then echo "on";
  elif yq eval 'has("true")' "$WF" 2>/dev/null | grep -q true; then echo "true";
  else echo "on"; fi
}
ONKEY=$(key_on)

# 1. トリガー: pull_request を含まない
if yq eval ".$ONKEY | has(\"pull_request\")" "$WF" 2>/dev/null | grep -q true; then
  failures+=("pull_request トリガーが残っている")
fi
# 2. push は main のみ
push_branches=$(q ".$ONKEY.push.branches[]" 2>/dev/null)
[[ "$push_branches" == "main" ]] || failures+=("push branches が main のみでない: $push_branches")
# 3. schedule（週次 cron）がある
cron_count=$(q ".$ONKEY.schedule | length" 2>/dev/null)
[[ "$cron_count" =~ ^[0-9]+$ ]] && [[ "$cron_count" -ge 1 ]] || failures+=("schedule トリガーが無い")
# 4. workflow_dispatch がある
yq eval ".$ONKEY | has(\"workflow_dispatch\")" "$WF" 2>/dev/null | grep -q true || failures+=("workflow_dispatch が無い")
# 5. 言語マトリクスに 4 言語ある
for lang in actions javascript-typescript python rust; do
  q ".jobs.analyze.strategy.matrix.include[] | select(.language == \"$lang\") | .language" | grep -q "$lang" \
    || failures+=("マトリクスに $lang が無い")
done
# 6. rust に build-mode: none がある
bm=$(q '.jobs.analyze.strategy.matrix.include[] | select(.language == "rust") | .build-mode')
[[ "$bm" == "none" ]] || failures+=("rust の build-mode が none でない: $bm")
# 7. analyze ジョブに security-events: write がある
se=$(q '.jobs.analyze.permissions."security-events"')
[[ "$se" == "write" ]] || failures+=("security-events: write が無い: $se")
# 8. init / analyze ステップが codeql-action@v4 を使う
grep -qE 'uses: github/codeql-action/init@v4' "$WF" || failures+=("codeql-action/init@v4 の uses が無い")
grep -qE 'uses: github/codeql-action/analyze@v4' "$WF" || failures+=("codeql-action/analyze@v4 の uses が無い")

if [[ ${#failures[@]} -gt 0 ]]; then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "codeql-workflow: ok"
