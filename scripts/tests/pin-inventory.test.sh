#!/usr/bin/env bash
# Issue #1193: 正本に書いた依存ピンをテストへ複写しないことの検査。
# postgres の image digest は workflow が正本で、Renovate が更新する。同じ digest が
# テスト（scripts/tests、スキル同梱テスト、Rust テストを含む crates）に現れたら、
# 依存更新でテストだけが壊れる複写が戻ったとみなす。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

postgres_image() {
  # postgres_image <label> <file> <yq-expression>: 抽出の失敗を複写なしと混同しない。
  local label="$1" file="$2" expr="$3" out err rc
  err="$(mktemp)" || return 2
  out="$(yq -r "$expr" "$file" 2>"$err")"; rc=$?
  if [[ "$rc" != 0 ]]; then
    failures+=("$label の postgres image の抽出に失敗: $(tr '\n' ' ' <"$err")")
  elif [[ -z "$out" || "$out" == "null" || "$out" == *$'\n'* ]]; then
    failures+=("$label の postgres image が 1 つの値として取れない: $(printf '%q' "$out")")
  else
    printf '%s\n' "$out"
  fi
  rm -f "$err"
}

nightly_image="$(postgres_image nightly.yml "$ROOT/.github/workflows/nightly.yml" '.jobs.test.services.postgres.image // ""')"
verify_image="$(postgres_image verify.yml "$ROOT/.github/workflows/verify.yml" '.jobs.coverage.services.postgres.image // ""')"
images="$(
  {
    [[ -z "$nightly_image" ]] || printf '%s\n' "$nightly_image"
    [[ -z "$verify_image" ]] || printf '%s\n' "$verify_image"
  } | sort -u
)"

if [[ -z "$images" ]]; then
  failures+=("正本の postgres image が nightly.yml / verify.yml から取れない")
fi

while IFS= read -r image; do
  [[ -n "$image" ]] || continue
  digest="${image##*@sha256:}"
  if [[ "$digest" == "$image" || ! "$digest" =~ ^[0-9a-f]{64}$ ]]; then
    failures+=("正本の postgres image が sha256 digest 付きでない: $image")
    continue
  fi
  grep_err="$(mktemp)"
  hits="$(grep -rlF -- "$digest" "$ROOT/scripts/tests" "$ROOT/.agents/skills" "$ROOT/crates" 2>"$grep_err")"
  grep_rc=$?
  if [[ "$grep_rc" == 0 ]]; then
    while IFS= read -r hit; do
      [[ -z "$hit" ]] || failures+=("postgres digest の複写がある: ${hit#"$ROOT/"}（正本は workflow の services.postgres.image）")
    done <<<"$hits"
  elif [[ "$grep_rc" != 1 ]]; then
    failures+=("postgres digest の検索に失敗: $(tr '\n' ' ' <"$grep_err")")
  fi
  rm -f "$grep_err"
done <<<"$images"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
