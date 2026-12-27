#!/usr/bin/env bash
# mise run toolchain-check の本体。cmd.exe では $(...) や \ の継続行が解釈できないため bash で書く。
# Windows の実行ファイルには .exe が付くので、ホストの target triple から拡張子を決める。
set -euo pipefail

rustc --version
cargo --version
rustfmt --version
cargo clippy --version
sysroot=$(rustc --print sysroot)
host=$(rustc -vV | awk '/^host:/{print $2}')
exe=""
case "$host" in
  *-windows-*) exe=".exe" ;;
esac
profdata="$sysroot/lib/rustlib/$host/bin/llvm-profdata$exe"
cov="$sysroot/lib/rustlib/$host/bin/llvm-cov$exe"
if [ ! -x "$profdata" ] || [ ! -x "$cov" ]; then
  echo "llvm-tools is missing from the project toolchain (expected $profdata and $cov). Declare it in mise.toml rust.components and run mise install --locked. Do not rely on implicit rustup auto-download." >&2
  exit 1
fi
"$profdata" --version
"$cov" --version
# components の名前が rustup の導入済み一覧（-<target> を除いた名前）にあるかを照合する。
# 別名（llvm-tools-preview など）で書くと mise が導入済みと判定できず、mise exec のたびに
# rust を入れ直す（#596）。成分の実体は上の検査で揃っていても、名前のずれはここで落とす。
version=$(mise config get -f mise.toml tools.rust.version)
installed=$(rustup component list --installed --toolchain "$version" | sed "s/-$host\$//")
missing=""
components=$(mise config get -f mise.toml tools.rust.components | tr -d '[]",')
read -r -a names <<< "$components"
for c in "${names[@]}"; do
  printf '%s\n' "$installed" | grep -qxF "$c" || missing="$missing $c"
done
if [ -n "$missing" ]; then
  echo "rust.components in mise.toml has name(s) not in 'rustup component list --installed --toolchain $version':$missing. Use the name rustup lists (without the -$host suffix)." >&2
  exit 1
fi
echo "rust.components match rustup installed components: $components"
