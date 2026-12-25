#!/usr/bin/env bash
# scripts/doc-claims のテスト。一時 git リポジトリの差分から、並ぶ行と終了コードを確かめる。
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/doc-claims"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

repo="$ROOT/repo"
git init -q -b main "$repo"
cd "$repo" || exit 1
git config user.name test
git config user.email test@example.invalid
git config commit.gpgsign false
# 利用者の git 設定で差分の形が変わっても、同じ一覧になること。
git config diff.noprefix true
git config diff.mnemonicPrefix true
git config diff.interHunkContext 10
mkdir -p docs/worklogs src
printf '# 題\n\n前からある文\n' >docs/guide.md
printf '// 前からあるコメント\nfn a() {}\n' >src/a.rs
git add -A && git commit -q -m base && git tag base

expect_claims() {
  local name="$1" want="$2" out rc
  out="$("$SCRIPT" --base base 2>&1)"; rc=$?
  out="$(sed '/^doc-claims: /,$d' <<<"$out")"
  [[ "$rc" == 0 ]] || failures+=("$name: exit $rc, want 0")
  [[ "$out" == "$want" ]] || failures+=("$name: got [$out], want [$want]")
}

expect_claims no_diff ""
[[ "$("$SCRIPT" --base base --count)" == 0 ]] || failures+=("count_zero")

# コミット済み・未コミット・未追跡の 3 つが並び、前からある行は並ばない。
printf '# 題\n\n前からある文\n足した文\n' >docs/guide.md
git commit -qam change
printf '// 前からあるコメント\nfn a() {}\n    /// 上限は 3 回\nfn b() {} // 末尾\n*last = now;\n' >src/a.rs
printf '#!/usr/bin/env bash\n# 説明\necho "# 出力"\n' >run
want='docs/guide.md:4: 足した文
run:2: # 説明
src/a.rs:3: /// 上限は 3 回'
expect_claims committed_unstaged_untracked "$want"
[[ "$("$SCRIPT" --base base --count)" == 3 ]] || failures+=("count_three")
[[ "$(git status --porcelain)" == $' M src/a.rs\n?? run' ]] || failures+=("index_untouched: $(git status --porcelain)")
expect_claims_sub="$(cd src && "$SCRIPT" --base base --count)"
[[ "$expect_claims_sub" == 3 ]] || failures+=("from_subdirectory: $expect_claims_sub")
git add -A && git commit -q -m next && git tag -f base >/dev/null

# 記録の文書・コードブロックの囲み・記号だけの行・コードは並ばない。
printf '記録\n' >docs/worklogs/x.md
printf '\n```\ncmd\n```\n|---|---|\n' >>docs/guide.md
printf '[tasks.x]\ndescription = "整形と検査"\nrun = "x"\n# 注\n' >mise.toml
printf 'const a = 1;\n/*\n * 説明\n */\n' >src/b.ts
expect_claims kinds 'docs/guide.md:7: cmd
mise.toml:2: description = "整形と検査"
mise.toml:4: # 注
src/b.ts:3: * 説明'
git add -A && git commit -q -m next && git tag -f base >/dev/null

# 差分の見出しに似た本文でも、パスと行番号がずれない。
printf '++ b/other.md\n次の文\n' >docs/plus.md
printf -- '-- 消える行\n' >docs/gone.md
expect_claims header_like 'docs/gone.md:1: -- 消える行
docs/plus.md:1: ++ b/other.md
docs/plus.md:2: 次の文'

git add -A && git commit -q -m next && git tag -f base >/dev/null

# 離れた 2 か所の変更で、2 つ目の行番号がずれない。
printf '一\n次の文\n二\n' >docs/plus.md
expect_claims distant_changes 'docs/plus.md:1: 一
docs/plus.md:3: 二'

expect_rc() {
  local name="$1" want="$2" rc
  shift 2
  "$SCRIPT" "$@" >/dev/null 2>&1; rc=$?
  [[ "$rc" == "$want" ]] || failures+=("$name: exit $rc, want $want")
}
expect_rc help 0 --help
expect_rc unknown_option 2 --nope
expect_rc missing_value 2 --base
expect_rc unknown_base 3 --base no-such-ref

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "doc-claims: ok"
