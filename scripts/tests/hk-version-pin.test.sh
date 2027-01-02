#!/usr/bin/env bash
# hk.pkl のピン（amends / import の package:// URL と min_hk_version）が mise.toml の hk の版に
# 揃っていることの検査。Renovate は両方を同時に更新する（renovate.json）が、手作業や
# mise-bump では hk.pkl の更新が漏れることがあり、放っておくと黙って広がる。
# 両方は同じ版を指す（hk.pkl 冒頭の注記）。
set -uo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
failures=()

# mise.toml の hk の版。"x.y.z" か { version = "x.y.z", ... } の最初の文字列。
mise_hk="$(grep -E '^hk[[:space:]]*=' "$ROOT/mise.toml" | sed -E 's/^hk[[:space:]]*=[[:space:]]*(\{[[:space:]]*version[[:space:]]*=[[:space:]]*)?"([^"]+)".*$/\2/')"
if [[ "$(grep -cE '^hk[[:space:]]*=' "$ROOT/mise.toml")" != 1 || ! "$mise_hk" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)*$ ]]; then
  failures+=("mise.toml: hk の版を x.y.z の形で 1 つ取れない: '$mise_hk'")
fi

# hk.pkl の package:// URL。パス側（v の後）と @ の後の版の両方を見る。
# amends が無いと検査が空で通るため、amends の存在も確かめる。
url_re='^(amends|import)[[:space:]]+"package://github\.com/jdx/hk/releases/download/v([^/"@#]+)/hk@([^/"@#]+)#/[^"]+"[[:space:]]*$'
amends_seen=0
while IFS= read -r line; do
  [[ -n "$line" ]] || continue
  if [[ "$line" =~ $url_re ]]; then
    kind="${BASH_REMATCH[1]}"
    [[ "$kind" == amends ]] && amends_seen=1
    for v in "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"; do
      [[ "$v" == "$mise_hk" ]] || failures+=("hk.pkl: $kind の package:// URL の版が mise.toml の hk と違う: '$v' ≠ '$mise_hk'")
    done
  else
    failures+=("hk.pkl: package:// の URL から版を取れない: $line")
  fi
done <<<"$(grep -E '^(amends|import)[[:space:]]+"package://github\.com/jdx/hk/releases/download/' "$ROOT/hk.pkl")"
((amends_seen)) || failures+=("hk.pkl: amends に hk の package:// URL が無い（検査が空で通る）")

min_re='^min_hk_version[[:space:]]*=[[:space:]]*"([^"]+)"[[:space:]]*$'
min_line="$(grep -E '^min_hk_version[[:space:]]*=' "$ROOT/hk.pkl")"
if [[ "$min_line" =~ $min_re ]]; then
  [[ "${BASH_REMATCH[1]}" == "$mise_hk" ]] || failures+=("hk.pkl: min_hk_version が mise.toml の hk と違う: '${BASH_REMATCH[1]}' ≠ '$mise_hk'")
else
  failures+=("hk.pkl: min_hk_version の行から版を取れない: '$min_line'")
fi

# mise.lock の hk エントリ。mise.toml の hk だけ上げてロックを作り直していないと、ロック
# インストールで旧版が入る。version・specifiers・全プラットフォームの配布物 URL が揃っていること。
# mise.lock が無い環境（一時ディレクトリでの自己検査）では飛ばす。
if [[ -f "$ROOT/mise.lock" ]]; then
  lock="$(awk '/^\[\[tools\.hk\]\]/{on=1; print; next} /^\[\[tools\./{on=0} on' "$ROOT/mise.lock")"
  if [[ -n "$lock" ]]; then
    while IFS= read -r line; do
      if [[ "$line" =~ ^version[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]] \
        || [[ "$line" =~ ^specifiers[[:space:]]*=[[:space:]]*\[\"([^\"]+)\"\] ]] \
        || [[ "$line" =~ ^url[[:space:]]*=[[:space:]]*\"https://github\.com/jdx/hk/releases/download/v([^/]+)/ ]]; then
        [[ "${BASH_REMATCH[1]}" == "$mise_hk" ]] || failures+=("mise.lock: hk エントリの版が mise.toml の hk と違う: '$line'")
      fi
    done <<<"$lock"
    urls="$(grep -cE '^url[[:space:]]*=[[:space:]]*"https://github\.com/jdx/hk/releases/download/' <<<"$lock")"
    platforms="$(grep -cE '^\[tools\.hk\."platforms\.' <<<"$lock")"
    ((urls > 0 && urls == platforms)) || failures+=("mise.lock: hk のプラットフォーム数（$platforms）と配布物 URL 数（$urls）が違う")
  else
    failures+=("mise.lock: [[tools.hk]] エントリが無い")
  fi
fi

# 陰性・陽性: 一時ディレクトリに写した 2 ファイルで、4 か所（mise.toml の hk・amends・import・
# min_hk_version）のどれか 1 か所だけを元の版に残してほかを 9.9.9 にすると失敗し、4 か所すべてを
# 9.9.9 にすると通る（検査は特定の版に依存しない）ことを確かめる。
if [[ "${HK_VERSION_PIN_SKIP_SELFTEST:-0}" != "1" ]]; then
  # rewrite <dir> <site>...: 写した 2 ファイルの <site> の版を 9.9.9 に書き換える
  rewrite() {
    local dir="$1"; shift
    cp "$ROOT/mise.toml" "$dir/mise.toml"; cp "$ROOT/hk.pkl" "$dir/hk.pkl"
    local site
    for site in "$@"; do
      case "$site" in
        mise)   sed -i -E '/^hk[[:space:]]*=/ s/"[^"]+"/"9.9.9"/' "$dir/mise.toml" ;;
        amends) sed -i -E '/^amends[[:space:]]/ s|v[^/"@#]+/hk@[^/"@#]+|v9.9.9/hk@9.9.9|' "$dir/hk.pkl" ;;
        import) sed -i -E '/^import[[:space:]]/ s|v[^/"@#]+/hk@[^/"@#]+|v9.9.9/hk@9.9.9|' "$dir/hk.pkl" ;;
        min)    sed -i -E '/^min_hk_version[[:space:]]*=/ s/"[^"]+"/"9.9.9"/' "$dir/hk.pkl" ;;
      esac
    done
  }
  if work="$(mktemp -d)"; then
    sites=(mise amends import min)
    rewrite "$work" "${sites[@]}"
    out="$(HK_VERSION_PIN_SKIP_SELFTEST=1 bash "$SELF" "$work" 2>&1)"; rc=$?
    [[ "$rc" == 0 ]] || failures+=("4 か所を揃えた入力が失敗する（rc=$rc out=$(printf '%q' "$out")）")
    for left in "${sites[@]}"; do
      moved=()
      for site in "${sites[@]}"; do [[ "$site" == "$left" ]] || moved+=("$site"); done
      rewrite "$work" "${moved[@]}"
      out="$(HK_VERSION_PIN_SKIP_SELFTEST=1 bash "$SELF" "$work" 2>&1)"; rc=$?
      [[ "$rc" == 1 ]] || failures+=("$left だけ版が残った入力で終了コードが 1 でない（rc=$rc out=$(printf '%q' "$out")）")
    done
    rm -rf "$work"
  else
    failures+=("自己検査用の一時ディレクトリを作れない")
  fi
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
