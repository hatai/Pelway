#!/usr/bin/env bash
# Issue #1034: codeql.yml の配線の固定。倒すべき筋:
#   - PR トリガー（pull_request / pull_request_target）が復活すると PR ごとの
#     スキャン（削減対象）が戻る。pull_request_target は危険なトリガーでもある
#   - main push / 週次 schedule / 手動実行のどれかが欠けると検査自体が止まる
#   - 言語マトリクスから言語が落ちるとその言語のスキャンが消える
#   - rust の build-mode: none が欠けると非対応モードで初期化が失敗する
#   - security-events: write が欠けると結果のアップロードが権限不足で失敗する
# 後半は negative fixture: 変異させた workflow の写しがそれぞれ FAIL になる
# ことを確かめ、このテスト自体の検出能力を固定する。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()
# shellcheck source=scripts/tests/actions-lock.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/actions-lock.sh"
CODEQL_ACTION="$(locked_action "$ROOT" .github/workflows/codeql.yml github/codeql-action)"
[[ "$CODEQL_ACTION" =~ ^github/codeql-action@ ]] || failures+=("actions.lock から github/codeql-action を導出できない: $CODEQL_ACTION")
CODEQL_VERSION="${CODEQL_ACTION#github/codeql-action@}"

check_wf() {
  # $1 = workflow のパス。FAIL 理由を stdout に出し、問題なければ空で返る。
  local WF="$1" out=()
  [[ -f "$WF" ]] || { echo "workflow が無い: $WF"; return; }

  local key_on="on"
  if yq eval 'has("on")' "$WF" 2>/dev/null | grep -q true; then key_on="on";
  elif yq eval 'has("true")' "$WF" 2>/dev/null | grep -q true; then key_on="true"; fi

  local trig
  for trig in pull_request pull_request_target; do
    if yq eval ".$key_on | has(\"$trig\")" "$WF" 2>/dev/null | grep -q true; then
      out+=("$trig トリガーが残っている")
    fi
  done
  local push_branches
  push_branches=$(yq eval ".$key_on.push.branches[]" "$WF" 2>/dev/null)
  [[ "$push_branches" == "main" ]] || out+=("push branches が main のみでない: $push_branches")
  local cron_count
  cron_count=$(yq eval ".$key_on.schedule | length" "$WF" 2>/dev/null)
  { [[ "$cron_count" =~ ^[0-9]+$ ]] && [[ "$cron_count" -ge 1 ]]; } || out+=("schedule トリガーが無い")
  yq eval ".$key_on | has(\"workflow_dispatch\")" "$WF" 2>/dev/null | grep -q true || out+=("workflow_dispatch が無い")
  local lang
  for lang in actions javascript-typescript python rust; do
    yq eval ".jobs.analyze.strategy.matrix.include[] | select(.language == \"$lang\") | .language" "$WF" 2>/dev/null | grep -q "$lang" \
      || out+=("マトリクスに $lang が無い")
  done
  local bm
  bm=$(yq eval '.jobs.analyze.strategy.matrix.include[] | select(.language == "rust") | .build-mode' "$WF" 2>/dev/null)
  [[ "$bm" == "none" ]] || out+=("rust の build-mode が none でない: $bm")
  local se
  se=$(yq eval '.jobs.analyze.permissions."security-events"' "$WF" 2>/dev/null)
  [[ "$se" == "write" ]] || out+=("security-events: write が無い: $se")
  grep -qF "uses: github/codeql-action/init@$CODEQL_VERSION" "$WF" || out+=("codeql-action/init が actions.lock と違う: $CODEQL_VERSION")
  grep -qF "uses: github/codeql-action/analyze@$CODEQL_VERSION" "$WF" || out+=("codeql-action/analyze が actions.lock と違う: $CODEQL_VERSION")
  printf '%s\n' "${out[@]}"
}

# 1. 本体: リポジトリの workflow が通ること
problems="$(check_wf "$ROOT/.github/workflows/codeql.yml")"
if [[ -n "$problems" ]]; then
  while IFS= read -r line; do failures+=("本体: $line"); done <<< "$problems"
fi

# 2. negative fixture: 変異ごとに FAIL になること
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
base="$ROOT/.github/workflows/codeql.yml"

make_variant() { # $1 = 名前。残りの引数を sed のプログラムとして本体に適用した写しを $tmp/$1.yml に作る
  local name="$1"; shift
  sed "$@" "$base" > "$tmp/$name.yml"
}

# pull_request の復活
make_variant pr -e 's/^  workflow_dispatch:/  workflow_dispatch:\n  pull_request:/'
# pull_request_target の追加
make_variant prt -e 's/^  workflow_dispatch:/  workflow_dispatch:\n  pull_request_target:/'
# push branches の拡大
make_variant pushwide -e 's/branches: \[main\]/branches: [main, develop]/'
# schedule の欠落
make_variant nosched -e '/^  schedule:/d' -e "/cron: '23 3 \* \* 1'/d"
# workflow_dispatch の欠落
make_variant nodispatch -e 's/^  workflow_dispatch:/  # workflow_dispatch:/'
# 言語の欠落（python）
make_variant nolang -e 's/^          - language: python$/          # - language: python/'
# rust build-mode の変更
make_variant buildmode -e 's/build-mode: none/build-mode: autobuild/'
# security-events の欠落
make_variant nosec -e 's/^      security-events: write$/      # security-events: write/'

# 変異ごとに、落ちることだけでなく狙った理由で落ちることまで確かめる
declare -A expect=(
  [pr]="pull_request トリガーが残っている"
  [prt]="pull_request_target トリガーが残っている"
  [pushwide]="push branches が main のみでない"
  [nosched]="schedule トリガーが無い"
  [nodispatch]="workflow_dispatch が無い"
  [nolang]="マトリクスに python が無い"
  [buildmode]="rust の build-mode が none でない"
  [nosec]="security-events: write が無い"
)
for v in pr prt pushwide nosched nodispatch nolang buildmode nosec; do
  [[ -s "$tmp/$v.yml" ]] || { failures+=("fixture $v の生成に失敗"); continue; }
  got="$(check_wf "$tmp/$v.yml")"
  if [[ -z "$got" ]]; then
    failures+=("negative fixture $v を検出できない")
  elif [[ "$got" != *"${expect[$v]}"* ]]; then
    failures+=("negative fixture $v が狙った理由で落ちていない（期待: ${expect[$v]}、実際: $got）")
  fi
done

if [[ ${#failures[@]} -gt 0 ]]; then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "codeql-workflow: ok"
