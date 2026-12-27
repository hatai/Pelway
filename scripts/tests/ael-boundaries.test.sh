#!/usr/bin/env bash
# ael-check の境界が、違反を入れた変更を落とすことを確かめる（Issue #1158）。
# 作業ツリーの .ael/ と crates/ を一時リポジトリへ写し、違反を 1 つずつ足して検査する。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export AEL_NO_DAEMON=1
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

if command -v ael >/dev/null 2>&1; then AEL=(ael); else AEL=(mise -C "$ROOT" exec -- ael); fi

repo="$tmp/repo"
mkdir -p "$repo"
(cd "$ROOT" && git ls-files -z --cached --others --exclude-standard -- .ael crates \
  | while IFS= read -r -d '' f; do [[ -f "$f" ]] && printf '%s\0' "$f"; done \
  | tar --null -T - -cf -) | tar -xf - -C "$repo"
git -C "$repo" init -q
git -C "$repo" add -A
git -C "$repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm base --no-verify

fail() { echo "FAIL: $1" >&2; failures=$((failures + 1)); }

check() { # check <名前> <期待する終了コード> <出力にあるべき文字列>
  local out rc
  out="$("${AEL[@]}" --root "$repo" check --strict </dev/null 2>&1)"; rc=$?
  if [[ "$rc" != "$2" || "$out" != *"$3"* ]]; then
    fail "$1: exit=$rc（期待 $2）、出力に「$3」が必要"
    printf '%s\n' "$out" >&2
  fi
}

violate() { # violate <名前> <ファイル> <足すコード> <出力にあるべき文字列>
  mkdir -p "$(dirname "$repo/$2")"
  printf '\n%s\n' "$3" >>"$repo/$2"
  check "$1" 1 "$4"
  git -C "$repo" checkout -q -- . && git -C "$repo" clean -fdq
}

check clean 0 "0 errors, 0 warnings"

# 境界 1: pelway-http の src/ は pelway_llm を使わない。
violate http-llm-use crates/pelway-http/src/mail.rs 'use pelway_llm::LlmGateway;' "(component.http) imports"
violate http-llm-path crates/pelway-http/src/lib.rs 'fn leak() { let _ = pelway_llm::config::OPENAI_BASE_URL; }' "forbidden by \`component.http\`"
violate demo-server-llm crates/pelway-http/src/bin/pelway-demo-server.rs 'use pelway_llm::LlmGateway;' "forbidden by \`component.demo_server\`"

# 境界 2: pelway-client-ui の src/ は pelway_http を使わない。
violate client-ui-http crates/pelway-client-ui/src/net.rs 'use pelway_http::mail::Mailer;' "forbidden by \`component.client_ui\`"

# 境界 3: pelway_runner::demo はデモの入口だけが使う。
violate http-demo-use crates/pelway-http/src/lib.rs 'use pelway_runner::demo::ScriptGateway;' "(component.runner_demo)"
violate http-demo-group crates/pelway-http/src/lib.rs 'use pelway_runner::{demo::ScriptGateway as Gateway};' "(component.runner_demo)"
violate http-demo-module crates/pelway-http/src/lib.rs 'use pelway_runner::demo;' "(component.runner_demo)"
violate http-demo-path crates/pelway-http/src/lib.rs 'fn leak(g: pelway_runner::demo::ScriptGateway) {}' "(component.runner_demo)"
violate runner-demo-use crates/pelway-runner/src/lib.rs 'use demo::ScriptGateway;' "forbidden by \`component.runner\`"
violate runner-demo-crate-path crates/pelway-runner/src/lib.rs 'fn leak(g: crate::demo::ScriptGateway) {}' "forbidden by \`component.runner\`"
violate runner-demo-path crates/pelway-runner/src/lib.rs 'fn leak(g: demo::ScriptGateway) {}' "forbidden by \`component.runner\`"
violate other-crate-demo crates/dev-smoke/src/lib.rs 'use pelway_runner::demo::ScriptGateway;' "(component.runner_demo)"

# 境界 1・2: import が無くても、開発用の依存を通常の依存へ移す変更を落とす。
cp "$ROOT/Cargo.toml" "$ROOT/Cargo.lock" "$repo/"
if command -v bun >/dev/null 2>&1; then BUN=(bun); else BUN=(mise -C "$ROOT" exec -- bun); fi
deps_check() { # deps_check <名前> <期待する終了コード> <出力にあるべき文字列>
  local out rc
  out="$("${BUN[@]}" "$ROOT/scripts/crate-deps-check.ts" "$repo" 2>&1)"; rc=$?
  [[ "$rc" == "$2" && "$out" == *"$3"* ]] || fail "$1: exit=$rc（期待 $2）: $out"
}
promote() { # promote <名前> <依存する側> <相手> <足す表の見出し>
  printf '\n[%s]\n%s = { path = "../%s", version = "0.0.0" }\n' "$4" "$3" "$3" >>"$repo/crates/$2/Cargo.toml"
  deps_check "$1" 1 "$2 の $3 への依存は dev-dependencies に留める"
  git -C "$repo" checkout -q -- crates
}
deps_check deps-clean 0 "crate-deps-check: ok"
# [dependencies] の表は既にあるので、同じ意味の target 別の表と、ビルドの依存で足す。
promote http-llm-normal pelway-http pelway-llm "target.'cfg(all())'.dependencies"
promote http-llm-build pelway-http pelway-llm build-dependencies
promote client-ui-http-normal pelway-client-ui pelway-http "target.'cfg(all())'.dependencies"
# Issue が挙げた形そのもの: dev-dependencies の行を [dependencies] へ移す。
for pair in "pelway-http pelway-llm" "pelway-client-ui pelway-http"; do
  read -r from to <<<"$pair"
  m="$repo/crates/$from/Cargo.toml"
  line="$(grep -m1 "^$to = " "$m")"
  sed -i "/^$to = /d" "$m"
  awk -v l="$line" '{ print } $0 == "[dependencies]" { print l }' "$m" >"$tmp/m" && cp "$tmp/m" "$m"
  deps_check "moved-$from" 1 "$from の $to への依存は dev-dependencies に留める"
  git -C "$repo" checkout -q -- crates
done

# AEL は extern crate で付けた別名を追えないので、別名そのものを落とす。
printf '\nextern crate pelway_runner as r;\nfn leak(g: r::demo::ScriptGateway) {}\n' >>"$repo/crates/pelway-http/src/lib.rs"
deps_check http-demo-extern-crate 1 "crates/pelway-http/src/lib.rs: extern crate に別名を付けない"
git -C "$repo" checkout -q -- crates

# どの component にも属さないファイルは、置き場所を決めるまで落ちる。
violate unowned-crate crates/pelway-new/src/lib.rs 'pub fn f() {}' "bind/unowned-file"
violate unowned-http-bin crates/pelway-http/src/bin/other.rs 'fn main() {}' "bind/unowned-file"

# tests/ と examples/ では、src/ で禁じた依存を使ってよい。
printf 'use pelway_llm::LlmGateway;\nuse pelway_runner::demo::ScriptGateway;\n' >"$repo/crates/pelway-http/tests/ael_probe.rs"
cp "$repo/crates/pelway-http/tests/ael_probe.rs" "$repo/crates/pelway-http/examples/ael_probe.rs"
check tests-and-examples-allowed 0 "0 errors, 0 warnings"
git -C "$repo" clean -fdq

# コミット済みの仕様を書き換えると、承認の指定があるまで終了コード 3 で落ちる。
printf '\n# edited\n' >>"$repo/.ael/system.k"
check spec-readonly 3 "spec/readonly"

if [[ "$failures" != 0 ]]; then exit 1; fi
echo ok
