#!/usr/bin/env bash
# scripts/env-check の試験。gh は代役に差し替え、本物の GitHub には触れない。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$REPO/scripts/env-check"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=()

mkdir -p "$TMP/bin" "$TMP/no-gh"
cat >"$TMP/bin/gh" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${FAKE_GH_LOG:?}"
echo "account-marker"
echo "token-marker" >&2
exit "${FAKE_GH_RC:-0}"
EOS
chmod +x "$TMP/bin/gh"
bash_bin="$(command -v bash)"

check_case() {
  local name="$1" want_rc="$2" want_out="$3" out rc
  shift 3
  : >"$TMP/gh.log"
  out="$(env FAKE_GH_LOG="$TMP/gh.log" "$@" 2>&1)"
  rc=$?
  [[ "$rc" == "$want_rc" ]] || failures+=("$name: exit $rc, want $want_rc")
  [[ "$out" == "$want_out" ]] || failures+=("$name: 出力が違う: $out")
}

usage='usage: scripts/env-check [collaborator]'
with_gh="PATH=$TMP/bin:/usr/bin:/bin"

# ログイン済みなら通る。gh の出力は表に出ない（出力の完全一致で確かめる）。
for arg in '' collaborator; do
  check_case "present:$arg" 0 'env-check: ok' "$with_gh" FAKE_GH_RC=0 "$bash_bin" "$SCRIPT" ${arg:+"$arg"}
  [[ "$(cat "$TMP/gh.log")" == 'auth status --active --hostname github.com' ]] ||
    failures+=("present:$arg: gh の呼び方が違う: $(cat "$TMP/gh.log")")
done
check_case not_logged_in 1 'missing: github.com へのログインを確かめられない（gh auth login を実行する）' \
  "$with_gh" FAKE_GH_RC=1 "$bash_bin" "$SCRIPT"
check_case no_gh 1 'missing: gh が見つからない（https://cli.github.com の手順で入れる）' \
  PATH="$TMP/no-gh" "$bash_bin" "$SCRIPT"

# 引数の誤りは終了コード 2 で、gh を呼ばない。
check_case help 0 "$usage" "$with_gh" "$bash_bin" "$SCRIPT" --help
check_case removed_tier 2 "$usage" "$with_gh" "$bash_bin" "$SCRIPT" fleet dev
check_case unknown 2 "$usage" "$with_gh" "$bash_bin" "$SCRIPT" fleet
[[ ! -s "$TMP/gh.log" ]] || failures+=("unknown: gh を呼んだ")

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "env-check.test: ok"
