#!/usr/bin/env bash
# desktop-release.yml が呼ぶ scripts/desktop-release.sh と、workflow の配線の検査。
# 公開した Release には添付を足せず、タグも使い直せないので、公開の前に止まるべき所で止まることを確かめる。
# GitHub には触れず、偽の gh で呼ばれた順を見る。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/desktop-release.sh"
WF="$ROOT/.github/workflows/desktop-release.yml"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=()
fail() { failures+=("$1"); }
# has <名前> <出力> <含むはずの文>
has() { [[ "$2" == *"$3"* ]] || fail "$1: 「$3」が出ない: $2"; }

# ---- check: タグの版と package.json の版、公開するかどうか。
version="$(jq -r .version "$ROOT/client/apps/desktop/package.json")"
check() { REF_TYPE="$1" REF_NAME="$2" DRY_RUN_TAG="$3" bash "$SCRIPT" check 2>&1; }

out="$(check tag "desktop-v$version" "")" || fail "check: 版の合うタグで失敗した: $out"
has "check: タグ" "$out" "publish=true"
out="$(check branch main "")" || fail "check: ブランチの dry-run で失敗した: $out"
has "check: dry-run" "$out" "publish=false"
out="$(check branch main "desktop-v$version")" || fail "check: 版の合う dry_run_tag で失敗した: $out"
has "check: dry_run_tag" "$out" "publish=false"
for args in "tag desktop-v99.0.0 -" "branch main desktop-v99.0.0" "tag v$version -" "tag desktop-v$version-rc.1 -" "tag desktop-v$version desktop-v$version"; do
  read -r type name dry <<<"$args"
  if out="$(check "$type" "$name" "${dry#-}")"; then fail "check: 止まらない: $args: $out"; fi
  [[ "$out" != *publish=* ]] || fail "check: 失敗したのに publish を出した: $args"
done

# ---- collect: 3 つの OS の配布物を 1 か所に集める。
make_input() {
  rm -rf "$tmp/in" "$tmp/out"
  local spec os file
  for spec in linux:a.AppImage windows:a.exe macos:a.dmg macos:a.zip; do
    os="${spec%%:*}" file="${spec#*:}"
    mkdir -p "$tmp/in/$os"
    echo "$file" >"$tmp/in/$os/$file"
    echo '{}' >"$tmp/in/$os/$file.cdx.json"
    (cd "$tmp/in/$os" && sha256sum "$file" >>SHA256SUMS)
  done
}
collect() { bash "$SCRIPT" collect "$tmp/in" "$tmp/out" 2>&1; }

make_input
out="$(collect)" || fail "collect: そろっているのに失敗した: $out"
[[ "$(find "$tmp/out" -type f | wc -l)" == 9 ]] || fail "collect: 配布物 4・SBOM 4・SHA256SUMS の 9 件にならない"
[[ "$(wc -l <"$tmp/out/SHA256SUMS")" == 4 ]] || fail "collect: SHA256SUMS が 4 行にならない"
(cd "$tmp/out" && sha256sum --check --strict --quiet SHA256SUMS) || fail "collect: SHA256SUMS が合わない"

make_input; rm -r "$tmp/in/windows"
out="$(collect)" && fail "collect: Windows の分が無いのに通った"
has "collect: OS の欠け" "$out" "exe"
make_input; rm "$tmp/in/macos/a.dmg.cdx.json"
out="$(collect)" && fail "collect: SBOM が無いのに通った"
has "collect: SBOM の欠け" "$out" "a.dmg.cdx.json"
make_input; echo 改変 >"$tmp/in/linux/a.AppImage"
collect >/dev/null && fail "collect: sha256 が合わないのに通った"

# ---- publish: 偽の gh。呼ばれた変更の操作を $tmp/calls に書く。
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
  "api repos/o/r/commits/"*) [[ -n "$FAKE_TAG_SHA" ]] && echo "$FAKE_TAG_SHA" ;;
  "release view")
    [[ -n "$FAKE_DRAFT" ]] || { echo "release not found" >&2; exit 1; }
    if [[ "$*" == *isDraft* ]]; then echo "$FAKE_DRAFT"; else
      (cd "$FAKE_DIR" && ls); [[ -z "$FAKE_EXTRA" ]] || echo "$FAKE_EXTRA"
    fi ;;
  *) echo "$1 $2 $3 ${*: -1}" >>"$FAKE_CALLS" ;;
esac
GH
chmod +x "$tmp/bin/gh"
make_input; collect >/dev/null
publish() { # $1 = タグの指すコミット、$2 = isDraft の値（空なら Release が無い）、$3 = 余分な添付
  : >"$tmp/calls"
  PATH="$tmp/bin:$PATH" FAKE_TAG_SHA="$1" FAKE_DRAFT="$2" FAKE_EXTRA="$3" FAKE_DIR="$tmp/out" FAKE_CALLS="$tmp/calls" \
    GITHUB_REPOSITORY=o/r GITHUB_SHA=abc TAG=desktop-v1.2.3 bash "$SCRIPT" publish "$tmp/out" 2>&1
}

out="$(publish abc true "")" || fail "publish: 失敗した: $out"
[[ "$(cut -d' ' -f1-3 "$tmp/calls")" == $'release upload desktop-v1.2.3\nrelease edit desktop-v1.2.3' ]] \
  || fail "publish: 添付してから公開、の順でない: $(cat "$tmp/calls")"
has "publish: 公開" "$(tail -n 1 "$tmp/calls")" "--draft=false"

for args in "abc|||下書きの Release が無い" "abc|false||下書きでない" "|true||タグ" "def|true||タグ"; do
  IFS='|' read -r sha draft extra want <<<"$args"
  if out="$(publish "$sha" "$draft" "$extra")"; then fail "publish: 止まらない: $args"; fi
  has "publish: $args" "$out" "$want"
  [[ ! -s "$tmp/calls" ]] || fail "publish: 止まる前に Release を変えた: $args: $(cat "$tmp/calls")"
done
out="$(publish abc true old.zip)" && fail "publish: 知らない添付が残っているのに通った"
has "publish: 余分な添付" "$out" "old.zip"
grep -q 'release edit' "$tmp/calls" && fail "publish: 添付が合わないのに公開した"

# ---- workflow の配線: 書き込みの権限は公開のジョブだけが持ち、タグのときだけ動く。
[[ "$(yq '.on | keys | join(",")' "$WF")" == workflow_dispatch ]] || fail "workflow: workflow_dispatch だけで始まらない"
[[ "$(yq '.permissions.contents' "$WF")" == read ]] || fail "workflow: 既定の権限が contents: read でない"
[[ "$(yq '[.jobs | to_entries[] | select(.value.permissions.contents == "write") | .key] | join(",")' "$WF")" == publish ]] \
  || fail "workflow: contents: write を持つのが publish だけでない"
[[ "$(yq '.jobs.publish.if' "$WF")" == "needs.check.outputs.publish == 'true'" ]] || fail "workflow: publish の条件が違う"
[[ "$(yq '.jobs.build.needs' "$WF")" == check ]] || fail "workflow: 版の検査より先に作る"
grep -nE 'gh release create|git push|git tag|/git/refs' "$WF" "$SCRIPT" && fail "Release かタグを作る操作がある"

if [[ ${#failures[@]} -gt 0 ]]; then
  printf 'FAIL: %s\n' "${failures[@]}"
  exit 1
fi
echo "desktop-release: ok"
