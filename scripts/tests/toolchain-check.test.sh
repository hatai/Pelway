#!/usr/bin/env bash
# scripts/toolchain-check.ts のテスト。rustc・cargo・rustfmt・rustup を PATH の名前ではなく、
# mise which が返した実体から起動することを、差し替えた mise とコマンドで確かめる。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=()
host="x86_64-unknown-linux-gnu"

mkdir -p "$tmp/bin" "$tmp/resolved" "$tmp/sysroot/lib/rustlib/$host/bin"
: > "$tmp/mise.log"

cat > "$tmp/bin/mise" <<'EOS'
#!/usr/bin/env bash
set -uo pipefail
printf '%s\n' "$*" >> "$FAKE_MISE_LOG"
if [[ "${1:-}" == "which" ]]; then
  case "${2:-}" in
    rustc|cargo|rustfmt|rustup)
      printf '%s\n' "$FAKE_RESOLVED/$2"
      exit 0
      ;;
  esac
  exit 1
fi
if [[ "${1:-}" == "config" && "${2:-}" == "get" ]]; then
  case " $* " in
    *" tools.rust.version"*) printf 'test-toolchain\n'; exit 0 ;;
    *" tools.rust.components"*) printf '["rustfmt", "clippy", "llvm-tools"]\n'; exit 0 ;;
  esac
fi
exit 1
EOS
chmod +x "$tmp/bin/mise"

for tool in rustc cargo rustfmt rustup; do
  cat > "$tmp/bin/$tool" <<EOS
#!/usr/bin/env bash
echo 'unexpected PATH $tool' >&2
exit 42
EOS
  chmod +x "$tmp/bin/$tool"
done

cat > "$tmp/resolved/rustc" <<'EOS'
#!/usr/bin/env bash
set -uo pipefail
case "$*" in
  "--version") printf 'rustc 1.101.0 (fake)\n' ;;
  "--print sysroot") printf '%s\n' "$FAKE_SYSROOT" ;;
  "-vV") printf 'rustc 1.101.0 (fake)\nhost: x86_64-unknown-linux-gnu\n' ;;
  *) echo "unexpected rustc args: $*" >&2; exit 3 ;;
esac
EOS
chmod +x "$tmp/resolved/rustc"

cat > "$tmp/resolved/cargo" <<'EOS'
#!/usr/bin/env bash
set -uo pipefail
case "$*" in
  "--version") printf 'cargo 1.101.0 (fake)\n' ;;
  "clippy --version") printf 'clippy 0.1.101 (fake)\n' ;;
  *) echo "unexpected cargo args: $*" >&2; exit 3 ;;
esac
EOS
chmod +x "$tmp/resolved/cargo"

cat > "$tmp/resolved/rustfmt" <<'EOS'
#!/usr/bin/env bash
set -uo pipefail
[[ "$*" == "--version" ]] || exit 3
printf 'rustfmt 1.8.0 (fake)\n'
EOS
chmod +x "$tmp/resolved/rustfmt"

cat > "$tmp/resolved/rustup" <<'EOS'
#!/usr/bin/env bash
set -uo pipefail
[[ "$*" == "component list --installed --toolchain test-toolchain" ]] || exit 3
printf 'rustfmt-x86_64-unknown-linux-gnu\nclippy-x86_64-unknown-linux-gnu\nllvm-tools-x86_64-unknown-linux-gnu\n'
EOS
chmod +x "$tmp/resolved/rustup"

for tool in llvm-profdata llvm-cov; do
  cat > "$tmp/sysroot/lib/rustlib/$host/bin/$tool" <<EOS
#!/usr/bin/env bash
[[ "\$*" == "--version" ]] || exit 3
printf '$tool fake\n'
EOS
  chmod +x "$tmp/sysroot/lib/rustlib/$host/bin/$tool"
done

out="$(cd "$ROOT" && PATH="$tmp/bin:$PATH" FAKE_MISE_LOG="$tmp/mise.log" FAKE_RESOLVED="$tmp/resolved" FAKE_SYSROOT="$tmp/sysroot" bun scripts/toolchain-check.ts 2>&1)"
rc=$?
if [[ $rc -ne 0 ]]; then
  failures+=("toolchain-check.ts exited $rc with fake tools: $(tail -n 8 <<<"$out")")
fi
for tool in rustc cargo rustfmt rustup; do
  grep -q "^which $tool\$" "$tmp/mise.log" || failures+=("mise which $tool was not used")
done
if grep -q 'unexpected PATH' <<<"$out"; then
  failures+=("a Rust command was started from PATH instead of the mise which result: $(grep 'unexpected PATH' <<<"$out" | head -n1)")
fi
grep -q 'rust.components match rustup installed components: rustfmt clippy llvm-tools' <<<"$out" || \
  failures+=("success line is missing: $(tail -n 5 <<<"$out")")

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
