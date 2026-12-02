#!/usr/bin/env bash
# workflow が固定する mise 本体の版の検査（Issue #904）。
# mise は 2026.11.5 では HTTP 618（release の download URL のキャッシュ済み 302 の JWT 失効）を
# 成功扱いし、エラーページをダウンロードとして保存していた（jdx/mise #16284）。v2026.12.0 が
# これをリトライする（jdx/mise #16283）。そのため:
#   - jdx/mise-action の version: は、workflow 内でも workflow 間でも、v2026.12.0 以降のただ一つの版であること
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

# pin_of <file>: version: の pin の生の値を 1 行ずつ出す（無ければ空）。
pin_of() {
  grep -E '^[[:space:]]+version:[[:space:]]*v?[0-9]{4}\.[0-9]+\.[0-9]+' "$1" \
    | sed -E 's/^[[:space:]]+version:[[:space:]]*v?//' || true
}

# uses: jdx/mise-action の行の形。字下げだけの書き方と `- uses:` の 1 行書きの両方を拾う。
USES_PATTERN='^[[:space:]]*(-[[:space:]]+)?uses: jdx/mise-action@'

# check_file <file>: 違反を 1 行 1 件で標準出力に出す。違反があれば 1、無ければ 0 を返す。
check_file() {
  local f="$1" found=0 pins assert_pins pin n_assert n_assert_run n_setup
  n_setup="$(grep -cE "$USES_PATTERN" "$f")"
  pins="$(pin_of "$f")"
  pins_line="$(printf '%s\n' "$pins" | grep -c .)"
  if [[ "$pins_line" -eq 0 ]]; then
    if [[ "$n_setup" -gt 0 ]]; then
      printf '%s: jdx/mise-action を使うのに version: の pin が無い\n' "$f"
      return 1
    fi
    return 0
  fi
  # 使用ごとに pin を照合する。形式の合う pin だけを集めると、複数の使用の片方だけ
  # pin が無い（または latest など pin でない値）場合に正しい側だけで通ってしまう。
  if [[ "$n_setup" -gt 0 && "$pins_line" -ne "$n_setup" ]]; then
    printf '%s: mise-action は %s 箇所だが、YYYY.M.P 形式の version: pin は %s 箇所\n' "$f" "$n_setup" "$pins_line"
    return 1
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
  # 抽出は `\\\.`（ERE でバックスラッシュ + literal のドット）で照合する。
  # `\\.` だとバックスラッシュ + 任意の 1 文字になり、"2026\x12\x0" のような行を 2026.12.0 に正規化して見逃す。
  assert_pins="$(grep -E '^[[:space:]]+run: mise --version \| grep -q' "$f" \
    | grep -oE 'grep -q "[0-9]+\\\.[0-9]+\\\.[0-9]+"' | sed -E 's/.*"([0-9]+)\\\.([0-9]+)\\\.([0-9]+)"/\1.\2.\3/' || true)"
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

# check_tree <dir>: dir 内の *.yml・*.yaml のうち mise-action を使う workflow を検査する。
# ファイルごとの検査に加えて、pin を workflow 間で集めて 2 つ以上の版があれば違反にする
# （比べないと「workflow どうしで版が食い違う」は絶対に失敗しない）。
# 違反を 1 行 1 件で標準出力に出す。違反があれば 1、無ければ 0。mise-action の workflow が無ければ 2。
check_tree() {
  local dir="$1" f out rc n=0 found=0 pair pairs="" distinct
  for f in "$dir"/*.yml "$dir"/*.yaml; do
    [[ -f "$f" ]] || continue
    grep -qE "$USES_PATTERN" "$f" || continue
    n=$((n + 1))
    out="$(check_file "$f")"
    rc=$?
    if [[ "$rc" -ne 0 ]]; then
      printf '%s\n' "$out"
      found=1
    fi
    while IFS= read -r pair; do
      [[ -n "$pair" ]] || continue
      pairs+="$pair"$'\n'
    done < <(pin_of "$f" | sort -u | sed "s#\$# $f#")
  done
  if [[ "$n" -eq 0 ]]; then
    printf '%s: mise-action を使う workflow が無い\n' "$dir"
    return 2
  fi
  distinct="$(printf '%s' "$pairs" | awk '{print $1}' | sort -u | grep -c .)"
  if [[ "$distinct" -gt 1 ]]; then
    printf 'mise の版が workflow 間で食い違う: %s\n' "$(printf '%s' "$pairs" | sort -u | tr '\n' ' ' | sed 's/ $//')"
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

cat >"$work/bad/count.yml" <<'EOF'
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
          version: v2026.12.0
      - name: Assert mise version
        run: mise --version | grep -q "2026\.12\.0" || { echo "::error::mise version mismatch"; exit 1; }
EOF
out="$(check_file "$work/bad/count.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"Setup mise が 2 箇所、Assert mise version が 1 箇所"* ]]; then
  failures+=("Setup と Assert の数の不一致で失敗しない（rc=$rc, out=$out）")
fi

cat >"$work/bad/inline-nopin.yml" <<'EOF'
jobs:
  a:
    steps:
      - uses: jdx/mise-action@v5.3.0
EOF
out="$(check_file "$work/bad/inline-nopin.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"pin が無い"* ]]; then
  failures+=("1 行書きの uses で pin 無しが違反にならない（rc=$rc, out=$out）")
fi

cat >"$work/bad/mixed-pin.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
EOF
out="$(check_file "$work/bad/mixed-pin.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"mise-action は 2 箇所だが、YYYY.M.P 形式の version: pin は 1 箇所"* ]]; then
  failures+=("片方だけ pin がある混在で失敗しない（rc=$rc, out=$out）")
fi

cat >"$work/bad/latest-pin.yml" <<'EOF'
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
          version: latest
EOF
out="$(check_file "$work/bad/latest-pin.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"mise-action は 2 箇所だが、YYYY.M.P 形式の version: pin は 1 箇所"* ]]; then
  failures+=("latest を pin した混在で失敗しない（rc=$rc, out=$out）")
fi

cat >"$work/bad/assert-form-x.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
      - name: Assert mise version
        run: mise --version | grep -q "2026\x12\x0" || { echo "::error::mise version mismatch"; exit 1; }
EOF
out="$(check_file "$work/bad/assert-form-x.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"形式でない"* ]]; then
  failures+=("バックスラッシュ + 任意文字の Assert で失敗しない（rc=$rc, out=$out）")
fi

# ---- ツリー（workflow 間）の検査の試験。
mkdir -p "$work/goodtree"
ok_job 2026.12.0 >"$work/goodtree/a.yml"
cat >"$work/goodtree/b.yaml" <<'EOF'
jobs:
  a:
    steps:
      - uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
EOF
out="$(check_tree "$work/goodtree")"
rc=$?
if [[ "$rc" != 0 || -n "$out" ]]; then
  failures+=("版の揃った workflow 群（*.yaml と 1 行書きを含む）で失敗する（rc=$rc, out=$out）")
fi

mkdir -p "$work/badtree"
ok_job 2026.12.0 >"$work/badtree/a.yml"
ok_job 2027.1.0 >"$work/badtree/b.yml"
out="$(check_tree "$work/badtree")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"食い違う"* ]]; then
  failures+=("workflow 間の版の食い違いで失敗しない（rc=$rc, out=$out）")
fi

mkdir -p "$work/badtree-inline"
cat >"$work/badtree-inline/old.yml" <<'EOF'
jobs:
  a:
    steps:
      - uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.11.5
EOF
out="$(check_tree "$work/badtree-inline")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"は v2026.12.0 未満"* ]]; then
  failures+=("1 行書きの uses の workflow がツリー検査で失敗しない（rc=$rc, out=$out）")
fi

# ---- リポジトリの workflow。
out="$(check_tree "$ROOT/.github/workflows")"
rc=$?
if [[ "$rc" -ne 0 ]]; then
  failures+=("$(printf '%s\n' "$out" | sed -e "s#^/##")")
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo "PASS mise-pin"
