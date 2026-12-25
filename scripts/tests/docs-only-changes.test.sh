#!/usr/bin/env bash
# scripts/ci-docs-only-changes のテスト。docs 系だけの逆アプローチ判定、
# pull_request 以外のフル実行、リネーム・削除を含む git diff の扱い、
# CI が検査するマージ結果との照合を確かめる。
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
  docs/worklogs/2026-12-20-inventory.md \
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
# 判定は標準入力を読まずに終わるので、パイプで渡すと書き込み側が SIGPIPE を受けることがある。
for event in push workflow_dispatch; do
  out="$(bash "$SCRIPT" --event-name "$event" 2>"$ROOT/event-$event.err" <<<docs/agents/x.md)"
  rc=$?
  [[ "$rc" == 0 ]] || failures+=("event_${event}_false: exit $rc, want 0 ($(cat "$ROOT/event-$event.err"))")
  [[ "$out" == "skip=false" ]] || failures+=("event_${event}_false: got '$out', want 'skip=false'")
done

# 判定できない入力は終了コード 2 で止まり、stdout には何も出さない（workflow では step の
# 失敗でジョブが落ちる fail-closed。skip=false を出す形に変わったときに気付けるよう pin する）。
out="$(bash "$SCRIPT" --event-name pull_request 2>"$ROOT/missing-args.err")"
rc=$?
[[ "$rc" == 2 ]] || failures+=("missing_args_exit2: exit $rc, want 2")
[[ -z "$out" ]] || failures+=("missing_args_stdout_empty: got '$out', want empty")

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

# pr_end <repo>: pr ブランチの先端を main に --no-ff でマージし、CI が checkout する
# マージ結果に相当するマージコミットを作る。"<head> <merge>" を出力する。
pr_end() {
  local repo="$1" head merge
  head="$(git -C "$repo" rev-parse HEAD)"
  git -C "$repo" checkout -q main
  git -C "$repo" merge -q --no-ff -m merge pr
  merge="$(git -C "$repo" rev-parse HEAD)"
  printf '%s %s\n' "$head" "$merge"
}

# run_git_case <name> <repo> <base> <expected-skip>
# 呼び出し前に pr ブランチで変更を commit しておく。main にマージしたうえで、
# base・head・マージ結果を CI と同じ形で script に渡す。
run_git_case() {
  local name="$1" repo="$2" base="$3" want="$4"
  local res head merge out rc
  res="$(pr_end "$repo")"
  head="${res% *}"
  merge="${res#* }"
  out="$(cd "$repo" && bash "$SCRIPT" --event-name pull_request --base-sha "$base" --head-sha "$head" --merge-sha "$merge" 2>"$ROOT/$name.err")"
  rc=$?
  [[ "$rc" == 0 ]] || failures+=("$name: exit $rc, want 0 ($(cat "$ROOT/$name.err"))")
  [[ "$out" == "skip=$want" ]] || failures+=("$name: got '$out', want 'skip=$want'")
}

# docs 系の変更だけなら true。空白を含むパスも -z の読み取りで壊れない。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
printf 'more\n' >>"$repo/docs/guide.md"
printf 'space\n' >"$repo/docs/my document.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m docs-only
run_git_case git_docs_only_true "$repo" "$base" true

# Rust コードの削除は、新しいパスだけを見ると取りこぼすため false。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
rm "$repo/crates/pelway-contract/src/lib.rs"
git -C "$repo" add -A
git -C "$repo" commit -q -m delete-code
run_git_case git_delete_code_false "$repo" "$base" false

# Rust コードから docs へのリネームは、古いパスがコードなので false。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
git -C "$repo" mv crates/pelway-contract/src/lib.rs docs/lib.md
git -C "$repo" commit -q -m rename-code-to-docs
run_git_case git_rename_code_to_docs_false "$repo" "$base" false

# 解決できない sha は終了コード 2 で stdout は空。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
head="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash "$SCRIPT" --event-name pull_request --base-sha 0000000000000000000000000000000000000000 --head-sha "$head" --merge-sha "$head" 2>"$ROOT/bad-sha.err")"
rc=$?
[[ "$rc" == 2 ]] || failures+=("bad_sha_exit2: exit $rc, want 2")
[[ -z "$out" ]] || failures+=("bad_sha_stdout_empty: got '$out', want empty")

# typechange（ファイルから symlink への変更）は A/M/D/R/C 以外の status なので、
# docs のパスでも証明できない方向に倒して false。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
rm "$repo/docs/guide.md"
ln -s ../crates/pelway-contract/src/lib.rs "$repo/docs/guide.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m typechange-docs
run_git_case git_typechange_false "$repo" "$base" false

# docs からコード側への copy は、copy 先が non-docs の追加として現れるため false
# （copy の検出は要らない。git diff は既定で copy を検出せず、検出されても copy 先は必ず判定に入る）。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
cp "$repo/docs/guide.md" "$repo/crates/pelway-contract/src/copy.rs"
git -C "$repo" add -A
git -C "$repo" commit -q -m copy-docs-to-code
run_git_case git_copy_docs_to_code_false "$repo" "$base" false

# コードから docs への copy は、copy 元のコードが残り docs への追加だけが増えるため true
# （docs/ はコンパイルの入力ではないため、中身がコードでも docs だけの変更）。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
cp "$repo/crates/pelway-contract/src/lib.rs" "$repo/docs/lib-copy.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m copy-code-to-docs
run_git_case git_copy_code_to_docs_true "$repo" "$base" true

# 差分が空なら false（全部が docs 系と証明できない方向に倒す）。
# 空の変更の PR は --allow-empty の commit で再現する。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
git -C "$repo" commit -q --allow-empty -m empty
run_git_case git_empty_diff_false "$repo" "$base" false

# マージ結果がマージコミットでないときは証明できない方向に倒して false（fail ではなく full 実行）。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
printf 'more\n' >>"$repo/docs/guide.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m docs-only
head="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash "$SCRIPT" --event-name pull_request --base-sha "$base" --head-sha "$head" --merge-sha "$head" 2>"$ROOT/not-merge.err")"
rc=$?
[[ "$rc" == 0 ]] || failures+=("git_merge_not_merge_false: exit $rc, want 0 ($(cat "$ROOT/not-merge.err"))")
[[ "$out" == "skip=false" ]] || failures+=("git_merge_not_merge_false: got '$out', want 'skip=false'")

# マージ結果の親が base/head と食い違うときは、検査対象のツリーが PR と対応しないため false。
repo_info="$(new_repo)"
base="$(head -n1 <<<"$repo_info")"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
printf 'more\n' >>"$repo/docs/guide.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m docs-only
res="$(pr_end "$repo")"
head="${res% *}"
merge="${res#* }"
other="$(git -C "$repo" rev-parse main^)"
out="$(cd "$repo" && bash "$SCRIPT" --event-name pull_request --base-sha "$base" --head-sha "$other" --merge-sha "$merge" 2>"$ROOT/parent-mismatch.err")"
rc=$?
[[ "$rc" == 0 ]] || failures+=("git_merge_parent_mismatch_false: exit $rc, want 0 ($(cat "$ROOT/parent-mismatch.err"))")
[[ "$out" == "skip=false" ]] || failures+=("git_merge_parent_mismatch_false: got '$out', want 'skip=false'")

# 分岐の回帰試験: base 側で docs のファイルがコード側へ移動し、PR 側の編集がマージ時に
# 移動先へ反映される場合。base...head の差分だけなら docs の編集に見えるが、CI が検査する
# マージ結果ではコードのパスが変わるため false。
repo_info="$(new_repo)"
repo="$(tail -n1 <<<"$repo_info")"
git -C "$repo" checkout -q -b pr
printf 'pr edit\n' >>"$repo/docs/guide.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m edit-doc
head="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" checkout -q main
git -C "$repo" mv docs/guide.md crates/pelway-contract/src/guide.md
git -C "$repo" commit -q -m move-doc-to-code
base="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" merge -q --no-ff -m merge pr 2>"$ROOT/diverged-merge.err" || failures+=("git_diverged_setup: merge failed ($(cat "$ROOT/diverged-merge.err"))")
merge="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash "$SCRIPT" --event-name pull_request --base-sha "$base" --head-sha "$head" --merge-sha "$merge" 2>"$ROOT/diverged.err")"
rc=$?
[[ "$rc" == 0 ]] || failures+=("git_diverged_rename_false: exit $rc, want 0 ($(cat "$ROOT/diverged.err"))")
[[ "$out" == "skip=false" ]] || failures+=("git_diverged_rename_false: got '$out', want 'skip=false'")
# 対照: 同じ形で移動先が docs のままなら、マージ結果も docs だけなので true。
repo_info="$(new_repo)"
repo="$(tail -n1 <<<"$repo_info")"
mkdir -p "$repo/docs/guides"
git -C "$repo" checkout -q -b pr
printf 'pr edit\n' >>"$repo/docs/guide.md"
git -C "$repo" add -A
git -C "$repo" commit -q -m edit-doc
head="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" checkout -q main
git -C "$repo" mv docs/guide.md docs/guides/guide.md
git -C "$repo" commit -q -m move-doc-within-docs
base="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" merge -q --no-ff -m merge pr 2>"$ROOT/diverged-docs-merge.err" || failures+=("git_diverged_docs_setup: merge failed ($(cat "$ROOT/diverged-docs-merge.err"))")
merge="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash "$SCRIPT" --event-name pull_request --base-sha "$base" --head-sha "$head" --merge-sha "$merge" 2>"$ROOT/diverged-docs.err")"
rc=$?
[[ "$rc" == 0 ]] || failures+=("git_diverged_docs_true: exit $rc, want 0 ($(cat "$ROOT/diverged-docs.err"))")
[[ "$out" == "skip=true" ]] || failures+=("git_diverged_docs_true: got '$out', want 'skip=true'")

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
