#!/usr/bin/env bash
# Issue #1193: 正本に書いた依存ピンをテストへ複写しないことの検査。
# postgres の image digest は workflow が正本で、Renovate が更新する。同じ digest が
# テスト（scripts/tests、スキル同梱テスト、Rust テストを含む crates）に現れたら、
# 依存更新でテストだけが壊れる複写が戻ったとみなす。
set -uo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
PIN_INVENTORY_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pin-inventory.test.sh"
failures=()

postgres_image() {
  # postgres_image <label> <file> <yq-expression> <result-var>: 値は result-var へ返し、
  # 抽出の失敗は stderr と非 0 で返す。コマンド置換のサブシェルで失敗が消えないようにする。
  local label="$1" file="$2" expr="$3" result_var="$4" out err rc
  err="$(mktemp)" || return 2
  out="$(yq -r "$expr" "$file" 2>"$err")"; rc=$?
  if [[ "$rc" != 0 ]]; then
    printf '%s の postgres image の抽出に失敗: %s' "$label" "$(tr '\n' ' ' <"$err")" >&2
    rm -f "$err"
    return 2
  fi
  rm -f "$err"
  if [[ -z "$out" || "$out" == "null" || "$out" == *$'\n'* ]]; then
    printf '%s の postgres image が 1 つの値として取れない: %s' "$label" "$(printf '%q' "$out")" >&2
    return 2
  fi
  printf -v "$result_var" '%s' "$out"
}

extract_postgres_image() {
  # extract_postgres_image <label> <file> <yq-expression> <result-var>
  local label="$1" file="$2" expr="$3" result_var="$4" err rc
  err="$(mktemp)" || { failures+=("$label の診断用一時ファイルを作れない"); return 2; }
  postgres_image "$label" "$file" "$expr" "$result_var" 2>"$err"
  rc=$?
  if [[ "$rc" != 0 ]]; then
    failures+=("$(cat "$err")")
  fi
  rm -f "$err"
}

nightly_image=''
verify_image=''
extract_postgres_image nightly.yml "$ROOT/.github/workflows/nightly.yml" '.jobs.test.services.postgres.image // ""' nightly_image
extract_postgres_image verify.yml "$ROOT/.github/workflows/verify.yml" '.jobs.coverage.services.postgres.image // ""' verify_image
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

# 陰性: 片側の workflow から image を取れない入力で、この検査自身が失敗すること。
# サブシェルへ分けた抽出の失敗が親の failures から消える形に戻ると、ここが落ちる。
if [[ "${PIN_INVENTORY_SKIP_SELFTEST:-0}" != "1" ]]; then
  # fixture の準備（mktemp/mkdir/cp/yq）の失敗と、子の非 0 の理由を分ける。
  # 終了コードだけ見ると、nightly 側まで壊れた fixture で子が別理由に落ちても陰性が通ってしまうため、
  # nightly が有効な（nightly 側の抽出失敗が出ない）状態で、verify 側の抽出失敗の診断を照合する。
  pinvt="$(mktemp -d)" && \
    mkdir -p "$pinvt/.github/workflows" "$pinvt/scripts/tests" "$pinvt/.agents/skills" "$pinvt/crates" && \
    cp "$ROOT/.github/workflows/nightly.yml" "$pinvt/.github/workflows/nightly.yml" && \
    yq 'del(.jobs.coverage.services.postgres)' "$ROOT/.github/workflows/verify.yml" >"$pinvt/.github/workflows/verify.yml"
  setup_rc=$?
  # 準備コマンド列の終了コードをその場で確かめる。yq が途中まで書き出して非 0 で終わると
  # ファイルは空でないため -s の検査を通るが、子は不完全な YAML を「抽出に失敗」と診断し、
  # 意図した「正常に読める YAML で verify 側の image だけが無い」ケースを確認できない。
  if [[ "$setup_rc" != 0 || -z "${pinvt:-}" || ! -s "$pinvt/.github/workflows/verify.yml" || ! -s "$pinvt/.github/workflows/nightly.yml" ]]; then
    failures+=("pin inventory の陰性 fixture を作れない")
  else
    child_out="$(PIN_INVENTORY_SKIP_SELFTEST=1 bash "$PIN_INVENTORY_SCRIPT" "$pinvt" 2>&1)"; child_rc=$?
    if [[ "$child_rc" == 0 ]]; then
      failures+=("片側の postgres image を抽出できない入力を見逃す")
    elif [[ "$child_rc" != 1 ]]; then
      failures+=("陰性 fixture の子の終了コードが 1 でない: rc=$child_rc out=$(printf '%q' "$child_out")")
    elif ! grep -q 'verify\.yml の postgres image が 1 つの値として取れない' <<<"$child_out"; then
      failures+=("陰性 fixture の失敗が verify 側の image 欠落の診断を示さない: $(printf '%q' "$child_out")")
    elif grep -q 'nightly\.yml の postgres image' <<<"$child_out"; then
      failures+=("陰性 fixture で nightly 側の抽出まで失敗している: $(printf '%q' "$child_out")")
    fi
  fi
  [[ -z "${pinvt:-}" ]] || rm -rf "$pinvt"
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
