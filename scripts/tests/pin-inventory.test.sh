#!/usr/bin/env bash
# Issue #1193: 正本に書いた依存ピンをテストへ複写しないことの検査。
# postgres の image digest は workflow が正本で、Renovate が更新する。同じ digest が
# テスト（scripts/tests、スキル同梱テスト、Rust テストを含む crates）に現れたら、
# 依存更新でテストだけが壊れる複写が戻ったとみなす。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

images="$({
  yq -r '.jobs.test.services.postgres.image // ""' "$ROOT/.github/workflows/nightly.yml"
  yq -r '.jobs.coverage.services.postgres.image // ""' "$ROOT/.github/workflows/verify.yml"
} | sort -u)"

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
  hits="$(rg -l --fixed-strings "$digest" "$ROOT/scripts/tests" "$ROOT/.agents/skills" "$ROOT/crates" 2>/dev/null || true)"
  if [[ -n "$hits" ]]; then
    while IFS= read -r hit; do
      failures+=("postgres digest の複写がある: ${hit#"$ROOT/"}（正本は workflow の services.postgres.image）")
    done <<<"$hits"
  fi
done <<<"$images"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
