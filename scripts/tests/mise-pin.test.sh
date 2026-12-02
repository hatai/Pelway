#!/usr/bin/env bash
# workflow が固定する mise 本体の版の検査（Issue #904）。
# mise は 2026.11.5 では HTTP 618（release の download URL のキャッシュ済み 302 の JWT 失効）を
# 成功扱いし、エラーページをダウンロードとして保存していた（jdx/mise #16284）。v2026.12.0 が
# これをリトライする（jdx/mise #16283）。そのため:
#   - jdx/mise-action の version: は、v2026.12.0 以降のただ一つの版であること
#   - 各 Setup mise ステップの直後の Assert mise version は、同じ版を検証すること
#   - Assert の grep の引数は YYYY\.M\.P の形（両ドットをエスケープ）であること。
#     外れると照合が任意文字一致に緩むうえ、抽出が 0 件になって検査が飛ぶ
# 対象は mise-action を使うすべての workflow（verify・nightly・security-scan・mise-bump）。
# 前半で検査そのものを一時の workflow で確かめ、後半でリポジトリの workflow を検査する。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()
MIN_MAJOR=2026 MIN_MINOR=12

# ver_ge <a> <b>: 版 a（YYYY.M）が b 以上なら 0。
ver_ge() {
  local a="$1" b="$2"
  if [[ "${a%%.*}" -gt "${b%%.*}" ]]; then return 0; fi
  [[ "${a%%.*}" -eq "${b%%.*}" && "${a#*.}" -ge "${b#*.}" ]]
}

# check_file <file>: 違反を 1 行 1 件で標準出力に出す。違反があれば 1、無ければ 0 を返す。
check_file() {
  local f="$1" found=0 pins assert_pins pin n_assert n_assert_run n_setup
  n_setup="$(grep -cE '^[[:space:]]+uses: jdx/mise-action@' "$f")"
  pins="$(grep -E '^[[:space:]]+version:[[:space:]]*v?[0-9]{4}\.[0-9]+\.[0-9]+' "$f" \
    | sed -E 's/^[[:space:]]+version:[[:space:]]*v?//' || true)"
  pins_line="$(printf '%s\n' "$pins" | grep -c .)"
  if [[ "$pins_line" -eq 0 ]]; then
    if [[ "$n_setup" -gt 0 ]]; then
      printf '%s: jdx/mise-action を使うのに version: の pin が無い\n' "$f"
      return 1
    fi
    return 0
  fi
  # pin は使われている版の集合（重複を除く）。1 つでなければならない。
  pin="$(printf '%s\n' "$pins" | sort -u)"
  if [[ "$(printf '%s\n' "$pin" | grep -c .)" -gt 1 ]] || ! printf '%s\n' "$pin" | grep -qx '[0-9]\{4\}\.[0-9]\+\.[0-9]\+'; then
    printf '%s: mise-action の version: が 1 つの YYYY.M.P ではない（%s）\n' "$f" "$(printf '%s ' "$pins")"
    return 1
  fi
  if ! ver_ge "${pin%.*}" "$MIN_MAJOR.$MIN_MINOR"; then
    printf '%s: mise %s は v%s.%s.0 未満（HTTP 618 をリトライしない）\n' "$f" "$pin" "$MIN_MAJOR" "$MIN_MINOR"
    found=1
  fi
  assert_pins="$(grep -E '^[[:space:]]+run: mise --version \| grep -q' "$f" \
    | grep -oE 'grep -q "[0-9]+\\.[0-9]+\\.[0-9]+"' | sed -E 's/.*"([0-9]+)\\.([0-9]+)\\.([0-9]+)"/\1.\2.\3/' || true)"
  n_assert="$(printf '%s\n' "$assert_pins" | grep -c .)"
  n_assert_run="$(grep -cE '^[[:space:]]+run: mise --version \| grep -q' "$f")"
  # Assert の run 行があって版を抽出できない（YYYY\.M\.P の形でない）ものは違反にする。
  # 抽出 0 件を許すと Assert 関連の検査が全部飛ぶ（round 1 の Assert のエスケープ落ちの実害）。
  if [[ "$n_assert" -ne "$n_assert_run" ]]; then
    printf '%s: Assert mise version の grep が YYYY\\.M\\.P 形式でない行が %s 箇所\n' "$f" "$((n_assert_run - n_assert))"
    found=1
  fi
  # mise-bump.yml には Assert ステップが無い。導入ステップのうち、直後に Assert が無いものは許す。
  if [[ "$n_assert" -gt 0 ]]; then
    while IFS= read -r a; do
      [[ -n "$a" ]] || continue
      if [[ "$a" != "$pin" ]]; then
        printf '%s: Assert mise version が %s を検証している（version: は %s）\n' "$f" "$a" "$pin"
        found=1
      fi
    done <<<"$assert_pins"
  fi
  if [[ "$n_assert" -gt 0 && "$n_assert" -ne "$n_setup" ]]; then
    printf '%s: Setup mise が %s 箇所、Assert mise version が %s 箇所\n' "$f" "$n_setup" "$n_assert"
    found=1
  fi
  return "$found"
}

# ---- 検査の試験（一時の workflow）。
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

ok_job() {
  local v="$1" dotted="${1//./\\.}"
  cat <<EOF
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v${v}
      - name: Assert mise version
        run: mise --version | grep -q "${dotted}" || { echo "::error::mise version mismatch"; exit 1; }
EOF
}

mkdir -p "$work/good"
ok_job 2026.12.0 >"$work/good/new.yml"
ok_job 2027.1.3 >"$work/good/later.yml"
cat >"$work/good/no-action.yml" <<'EOF'
jobs:
  a:
    steps:
      - uses: actions/checkout@v7.0.1
EOF
out="$(check_file "$work/good/new.yml"; check_file "$work/good/later.yml"; check_file "$work/good/no-action.yml")"
if [[ -n "$out" ]]; then
  failures+=("v2026.12.0 以降の固定と、mise-action を使わない workflow が失敗する: $out")
fi

mkdir -p "$work/bad"
ok_job 2026.11.5 >"$work/bad/old.yml"
out="$(check_file "$work/bad/old.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"は v2026.12.0 未満"* ]]; then
  failures+=("v2026.11.5 の固定で失敗しない（rc=$rc, out=$out）")
fi

cat >"$work/bad/assert.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
      - name: Assert mise version
        run: mise --version | grep -q "2026\.11\.5" || { echo "::error::mise version mismatch"; exit 1; }
EOF
out="$(check_file "$work/bad/assert.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"Assert mise version が 2026.11.5 を検証している"* ]]; then
  failures+=("version: と Assert のずれで失敗しない（rc=$rc, out=$out）")
fi

cat >"$work/bad/two.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.11.5
      - name: Assert mise version
        run: mise --version | grep -q "2026\.12\.0" || { echo "::error::mise version mismatch"; exit 1; }
EOF
out="$(check_file "$work/bad/two.yml")"
if [[ $? != 1 ]]; then
  failures+=("版が 2 つある workflow が失敗しない")
fi

cat >"$work/bad/nopin.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
EOF
out="$(check_file "$work/bad/nopin.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"version: の pin が無い"* ]]; then
  failures+=("mise-action に version: pin が無い workflow で失敗しない（rc=$rc, out=$out）")
fi

cat >"$work/bad/assert-form.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
      - name: Assert mise version
        run: mise --version | grep -q "2026\.12.0" || { echo "::error::mise version mismatch"; exit 1; }
EOF
out="$(check_file "$work/bad/assert-form.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"形式でない"* ]]; then
  failures+=("Assert の grep のエスケープ落ちで失敗しない（rc=$rc, out=$out）")
fi

# ---- リポジトリの workflow。
n=0
for f in "$ROOT"/.github/workflows/*.yml; do
  [[ -f "$f" ]] || continue
  grep -qE '^[[:space:]]+uses: jdx/mise-action@' "$f" || continue
  n=$((n + 1))
  if ! check_file "$f" | tee "$work/out.txt"; then
    failures+=("$(sed -e "s#^/##" "$work/out.txt")")
  fi
done
if [[ "$n" -eq 0 ]]; then
  failures+=("mise-action を使う workflow が無い")
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS mise-pin"
