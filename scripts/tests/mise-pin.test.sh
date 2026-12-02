#!/usr/bin/env bash
# workflow が固定する mise 本体の版の検査（Issue #904）。
# mise は 2026.11.5 では HTTP 618（release の download URL のキャッシュ済み 302 の JWT 失効）を
# 成功扱いし、エラーページをダウンロードとして保存していた（jdx/mise #16284）。v2026.12.0 が
# これをリトライする（jdx/mise #16283）。そのため:
#   - jdx/mise-action を使う step には .with.version があり、workflow 内でも workflow 間でも、
#     v2026.12.0 以降のただ一つの版であること（テキストの行集めでは step と対応付かず、
#     env や別 action の version で埋め合わせられるため、yq で step に対応付けて検査する）
#   - 各 Setup mise ステップの直後の Assert mise version は、同じ版を検証すること。
#     数は job ごとに一致すること（ファイル全体の総数だと job 間の相殺を検出できない）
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

# uses: jdx/mise-action の行の形。ツリー検査で対象ファイルを安く絞るためだけに使い、
# 検査の本体は yq の parse に委ねる。字下げだけの書き方と `- uses:` の 1 行書きの両方を拾う。
USES_PATTERN='^[[:space:]]*(-[[:space:]]+)?uses: jdx/mise-action@'

# Assert を持たない workflow（ファイル名で明示する例外）。mise-bump.yml は週次の
# ツール更新 PR を作るだけで、導入の直後に版を確かめる設計にしていない。
ASSERT_EXEMPT="mise-bump.yml"

# setup_versions <file>: 式の共通部分。mise-action の step の .with.version を
# 1 行ずつ出す（with が無い・version が無い step は MISSING）。yq で parse するのは、
# テキストの行集めだと env や別 action の version: で件数を埋め合わせられるため。
setup_versions() {
  yq -r '.jobs[].steps[]? | select(.uses // "" | test("^jdx/mise-action@")) | .with.version // "MISSING"' "$1"
}

# check_file <file>: 違反を 1 行 1 件で標準出力に出す。違反があれば 1、無ければ 0 を返す。
check_file() {
  local f="$1" base found=0 njobs i jname nsetup nassert v pin uniq a
  local versions=()
  base="$(basename "$f")"
  njobs="$(yq '.jobs | length' "$f")"
  local total_assert=0
  for ((i = 0; i < njobs; i++)); do
    jname="$(yq -r ".jobs | to_entries[$i] | .key" "$f")"
    nsetup="$(yq "[.jobs | to_entries[$i] | .value.steps[]? | select(.uses // \"\" | test(\"^jdx/mise-action@\"))] | length" "$f")"
    nassert="$(yq "[.jobs | to_entries[$i] | .value.steps[]? | select(.run // \"\" | test(\"mise --version\"))] | length" "$f")"
    total_assert=$((total_assert + nassert))
    while IFS= read -r v; do
      if [[ "$v" == "MISSING" ]]; then
        printf '%s: job %s の mise-action に .with.version が無い\n' "$f" "$jname"
        found=1
        continue
      fi
      if [[ ! "$v" =~ ^v?[0-9]{4}\.[0-9]+\.[0-9]+$ ]]; then
        printf '%s: job %s の mise-action の .with.version が YYYY.M.P 形式でない（%s）\n' "$f" "$jname" "$v"
        found=1
        continue
      fi
      versions+=("${v#v}")
    done < <(yq -r ".jobs | to_entries[$i] | .value.steps[]? | select(.uses // \"\" | test(\"^jdx/mise-action@\")) | .with.version // \"MISSING\"" "$f")
    # Assert の数は job ごとに Setup の数と一致する。ファイル全体の総数だと、
    # 片方の job で省略した Assert を別 job の余分な Assert で相殺できてしまう。
    if [[ " $ASSERT_EXEMPT " != *" $base "* && "$nsetup" -gt 0 && "$nsetup" -ne "$nassert" ]]; then
      printf '%s: job %s で Setup mise が %s 箇所、Assert mise version が %s 箇所\n' "$f" "$jname" "$nsetup" "$nassert"
      found=1
    fi
  done
  if [[ "${#versions[@]}" -eq 0 ]]; then
    return "$found"
  fi
  # pin は使われている版の集合（重複を除く）。1 つでなければならない。
  uniq="$(printf '%s\n' "${versions[@]}" | sort -u)"
  if [[ "$(printf '%s\n' "$uniq" | grep -c .)" -gt 1 ]]; then
    printf '%s: mise-action の .with.version が 1 つの YYYY.M.P ではない（%s）\n' "$f" "$(printf '%s ' "${versions[@]}")"
    return 1
  fi
  pin="$uniq"
  if ! ver_ge "${pin%.*}" "$MIN_MAJOR.$MIN_MINOR"; then
    printf '%s: mise %s は v%s.%s.0 未満（HTTP 618 をリトライしない）\n' "$f" "$pin" "$MIN_MAJOR" "$MIN_MINOR"
    found=1
  fi
  if [[ " $ASSERT_EXEMPT " == *" $base "* ]]; then
    return "$found"
  fi
  # Assert の run は step の .run から取り、grep の引数が YYYY\.M\.P の形のものだけ版を抽出する。
  # 抽出は `\\\.`（ERE でバックスラッシュ + literal のドット）で照合する。
  # `\\.` だとバックスラッシュ + 任意の 1 文字になり、"2026\x12\x0" のような行を 2026.12.0 に正規化して見逃す。
  local assert_runs assert_pins n_assert
  assert_runs="$(yq -r '[.jobs[].steps[]? | select(.run // "" | test("mise --version")) | .run] | join("\n")' "$f")"
  assert_pins="$(printf '%s\n' "$assert_runs" | grep -oE 'grep -q "[0-9]+\\\.[0-9]+\\\.[0-9]+"' | sed -E 's/.*"([0-9]+)\\\.([0-9]+)\\\.([0-9]+)"/\1.\2.\3/' || true)"
  n_assert="$(printf '%s\n' "$assert_pins" | grep -c .)"
  # Assert の step があって版を抽出できない（YYYY\.M\.P の形でない）ものは違反にする。
  # 抽出 0 件を許すと Assert 関連の検査が全部飛ぶ（round 1 の Assert のエスケープ落ちの実害）。
  if [[ "$n_assert" -ne "$total_assert" ]]; then
    printf '%s: Assert mise version の grep が YYYY\\.M\\.P 形式でない行が %s 箇所\n' "$f" "$((total_assert - n_assert))"
    found=1
  fi
  while IFS= read -r a; do
    [[ -n "$a" ]] || continue
    if [[ "$a" != "$pin" ]]; then
      printf '%s: Assert mise version が %s を検証している（version: は %s）\n' "$f" "$a" "$pin"
      found=1
    fi
  done <<<"$assert_pins"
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
    done < <(setup_versions "$f" | grep -E '^v?[0-9]{4}\.[0-9]+\.[0-9]+$' | sed 's/^v//' | sort -u | sed "s#\$# $f#")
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
cat >"$work/good/mise-bump.yml" <<'EOF'
jobs:
  bump:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
EOF
out="$(check_file "$work/good/new.yml"; check_file "$work/good/later.yml"; check_file "$work/good/no-action.yml")"
if [[ -n "$out" ]]; then
  failures+=("v2026.12.0 以降の固定と、mise-action を使わない workflow が失敗する: $out")
fi
out="$(check_file "$work/good/mise-bump.yml")"
rc=$?
if [[ "$rc" != 0 || -n "$out" ]]; then
  failures+=("例外の mise-bump.yml（Assert 無し）が失敗する（rc=$rc, out=$out）")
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
      - name: Assert mise version
        run: mise --version | grep -q "2026\.12\.0" || { echo "::error::mise version mismatch"; exit 1; }
  b:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.11.5
      - name: Assert mise version
        run: mise --version | grep -q "2026\.11\.5" || { echo "::error::mise version mismatch"; exit 1; }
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
if [[ "$rc" != 1 || "$out" != *".with.version が無い"* ]]; then
  failures+=("mise-action に .with.version が無い workflow で失敗しない（rc=$rc, out=$out）")
fi

# レビュー指摘の筋そのもの: uses に with を付けず、同じ step の env に version: を置いた囮。
# テキストの行集めでは件数が合って通ってしまうが、mise-action には pin が無い。
cat >"$work/bad/env-decoy.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        env:
          version: v2026.12.0
      - name: Assert mise version
        run: mise --version | grep -q "2026\.12\.0" || { echo "::error::mise version mismatch"; exit 1; }
EOF
out="$(check_file "$work/bad/env-decoy.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *".with.version が無い"* ]]; then
  failures+=("env の version で埋め合わせる囮で失敗しない（rc=$rc, out=$out）")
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
if [[ "$rc" != 1 || "$out" != *"job a で Setup mise が 2 箇所、Assert mise version が 1 箇所"* ]]; then
  failures+=("Setup と Assert の数の不一致で失敗しない（rc=$rc, out=$out）")
fi

# job をまたいだ相殺: job a は Setup だけ、job b は Assert だけ。ファイル全体の総数では
# 1 対 1 で揃うため、総数の比較では検出できない。
cat >"$work/bad/offset.yml" <<'EOF'
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
  b:
    steps:
      - name: Assert mise version
        run: mise --version | grep -q "2026\.12\.0" || { echo "::error::mise version mismatch"; exit 1; }
EOF
out="$(check_file "$work/bad/offset.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *"job a で Setup mise が 1 箇所、Assert mise version が 0 箇所"* ]]; then
  failures+=("job 間で相殺した Assert で失敗しない（rc=$rc, out=$out）")
fi

cat >"$work/bad/inline-nopin.yml" <<'EOF'
jobs:
  a:
    steps:
      - uses: jdx/mise-action@v5.3.0
EOF
out="$(check_file "$work/bad/inline-nopin.yml")"
rc=$?
if [[ "$rc" != 1 || "$out" != *".with.version が無い"* ]]; then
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
if [[ "$rc" != 1 || "$out" != *".with.version が無い"* ]]; then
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
if [[ "$rc" != 1 || "$out" != *"YYYY.M.P 形式でない（latest）"* ]]; then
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
      - name: Assert mise version
        run: mise --version | grep -q "2026\.12\.0" || { echo "::error::mise version mismatch"; exit 1; }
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
