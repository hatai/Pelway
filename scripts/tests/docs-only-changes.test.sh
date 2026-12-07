#!/usr/bin/env bash
# scripts/ci-docs-only-changes のテスト。docs 系だけの逆アプローチ判定、
# pull_request 以外のフル実行、リネーム・削除を含む git diff の扱いを確かめる。
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/ci-docs-only-changes"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

# check_classify <name> <expected-skip> <path...>
check_classify() {
  local name="$1" want="$2"
  shift 2
  local out rc
  out="$(printf '%s\n' "$@" | bash "$SCRIPT" --classify 2>"$ROOT/$name.err")"
  rc=$?
  [[ "$rc" == 0 ]] || failures+=("$name: exit $rc, want 0 ($(cat "$ROOT/$name.err"))")
  [[ "$out" == "skip=$want" ]] || failures+=("$name: got '$out', want 'skip=$want'")
}

check_classify docs_only_true true \
  docs/agents/implement-issue-details.md \
  docs/worklogs/issue-1038.md \
  .agents/skills/implement-issue/SKILL.md \
  AGENTS.md \
  CLAUDE.md \
  GLOSSARY.md \
  README.md

for path in \
  crates/pelway-contract/src/lib.rs \
  client/src/main.ts \
  Cargo.toml \
  Cargo.lock \
  mise.toml \
  mise.lock \
  scripts/ci-docs-only-changes \
  .github/workflows/verify.yml \
  .claude/skills/implement-issue \
  unknown.txt; do
  check_classify "non_docs_${path//[^A-Za-z0-9]/_}" false "$path"
done

check_classify mixed_docs_and_code_false false docs/agents/x.md crates/pelway-contract/src/lib.rs

# 空の差分は「全部が docs 系」と証明できないため false に倒す。
out="$(bash "$SCRIPT" --classify </dev/null 2>"$ROOT/empty.err")"
rc=$?
[[ "$rc" == 0 ]] || failures+=("empty_false: exit $rc, want 0")
[[ "$out" == "skip=false" ]] || failures+=("empty_false: got '$out', want 'skip=false'")

# pull_request 以外は、docs 系だけでも常にフル実行（main・trunk-merge/** の push と手動実行をスキップしない）。
for event in push workflow_dispatch; do
  out="$(printf '%s\n' docs/agents/x.md | bash "$SCRIPT" --event-name "$event" 2>"$ROOT/event-$event.err")"
  rc=$?
  [[ "$rc" == 0 ]] || failures+=("event_${event}_false: exit $rc, want 0 ($(cat "$ROOT/event-$event.err"))")
  [[ "$out" == "skip=false" ]] || failures+=("event_${event}_false: got '$out', want 'skip=false'")
done

# 一時 git リポジトリで、実際の git diff からリネーム・削除の古いパスを拾うことを確かめる。
new_repo() {
  local dir
  dir="$(mktemp -d -p "$ROOT")"
  git -C "$dir" init -q -b main
  git -C "$dir" config user.name test
  git -C "$dir" config user.email test@example.invalid
  git -C "$dir" config commit.gpgsign false
  mkdir -p "$dir/docs" "$dir/crates/pelway-contract/src"
  printf 'doc\n' >"$dir/docs/guide.md"
  printf 'code\n' >"$dir/crates/pelway-contract/src/lib.rs"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m base
  git -C "$dir" rev-parse HEAD
  printf '%s\n' "$dir"
}

# run_git_case <name> <repo> <base> <expected-skip>
run_git_case() {
  local name="$1" repo="$2" base="$3" want="$4"
  local head out rc
  head="$(git -C "$repo" rev-parse HEAD)"
  out="$(cd "$repo" && bash "$SCRIPT" --event-name pull_request --base-sha "$base" --head-sha "$head" 2>"$ROOT/$name.err")"
  rc=$?
  [[ "$rc" == 0 ]] || failures+=("$name: exit $rc, want 0 ($(cat "$ROOT/$name.err"))")
  [[ "$out" == "skip=$want" ]] || failures+=("$name: got '$out', want 'skip=$want'")
}

# docs 系の変更だけなら true。空白を含むパスも -z の読み取りで壊れない。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
printf 'more\n' >>"$repo/docs/guide.md"
printf 'space\n' >"$repo/docs/my document.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m docs-only
run_git_case git_docs_only_true "$repo" "$base" true

# Rust コードの削除は、新しいパスだけを見ると取りこぼすため false。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
rm "$repo/crates/pelway-contract/src/lib.rs"
git -C "$repo" add -A
git -C "$repo" commit -q -m delete-code
run_git_case git_delete_code_false "$repo" "$base" false

# Rust コードから docs へのリネームは、古いパスがコードなので false。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" mv crates/pelway-contract/src/lib.rs docs/lib.md
git -C "$repo" commit -q -m rename-code-to-docs
run_git_case git_rename_code_to_docs_false "$repo" "$base" false

# 差分が空なら false（証明できない方向には倒さない）。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
run_git_case git_empty_diff_false "$repo" "$base" false

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
