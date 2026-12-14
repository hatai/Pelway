#!/usr/bin/env bash
# hk.pkl の client_typecheck ステップのテスト。一時 git リポジトリで、
# client/ の staged file だけを引き金に client/ で bun check が実行され、
# bun check の失敗が pre-commit の失敗になることを確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

make_fake_bun() {
  mkdir -p "$ROOT/bin"
  cat > "$ROOT/bin/bun" <<EOF2
#!/usr/bin/env bash
printf '%s|%s\n' "\$PWD" "\$*" >> '$ROOT/bun.log'
if [ -f '$ROOT/fail-bun' ]; then
  echo 'fake type error' >&2
  exit 1
fi
echo 'fake bun check ok'
EOF2
  chmod +x "$ROOT/bin/bun"
}

make_repo() {
  local dir="$1"
  git -C "$ROOT" init -q "$dir"
  git -C "$dir" config user.name test
  git -C "$dir" config user.email test@example.invalid
  cp "$REPO/hk.pkl" "$dir/hk.pkl"
  mkdir -p "$dir/client"
  git -C "$dir" add hk.pkl
}

run_hk() {
  local dir="$1"
  ( CDPATH='' cd "$dir" && PATH="$ROOT/bin:$PATH" hk run pre-commit --staged --no-progress --step client_typecheck ) >"$ROOT/hk.out" 2>&1
}

make_fake_bun

# client/ のファイルをステージしたとき、client/ を cwd にして bun check が走る
make_repo "$ROOT/case-client"
echo 'export const x: number = 1;' > "$ROOT/case-client/client/example.ts"
git -C "$ROOT/case-client" add client/example.ts
run_hk "$ROOT/case-client"; rc=$?
check "staged client file runs bun check: hk exits 0" [ "$rc" -eq 0 ]
check "staged client file runs bun check: bun ran in client" \
  bash -c "grep -q '/client|check' '$ROOT/bun.log'"

# client/ の外だけなら走らない
rm -f "$ROOT/bun.log"
make_repo "$ROOT/case-outside"
echo x > "$ROOT/case-outside/unrelated.txt"
git -C "$ROOT/case-outside" add unrelated.txt
run_hk "$ROOT/case-outside"; rc=$?
check "outside-client change skips bun check: hk exits 0" [ "$rc" -eq 0 ]
check "outside-client change skips bun check: bun did not run" [ ! -e "$ROOT/bun.log" ]

# bun check の失敗が hk の失敗になる
rm -f "$ROOT/bun.log"
touch "$ROOT/fail-bun"
make_repo "$ROOT/case-fail"
echo 'export const x: number = 1;' > "$ROOT/case-fail/client/example.ts"
git -C "$ROOT/case-fail" add client/example.ts
run_hk "$ROOT/case-fail"; rc=$?
check "bun check failure fails pre-commit: hk exits non-zero" [ "$rc" -ne 0 ]
check "bun check failure fails pre-commit: type error reaches hk output" \
  bash -c "grep -q 'fake type error' '$ROOT/hk.out'"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
