#!/usr/bin/env bash
# scripts/pr-size.sh のテスト。一時 git リポジトリで base と HEAD を作り、数えた行数と終了コードを確かめる。
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/pr-size.sh"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

# 新しい一時リポジトリを作り、空の base コミットを置く。リポジトリのパスを出力する。
new_repo() {
  local dir
  dir="$(mktemp -d -p "$ROOT")"
  git -C "$dir" init -q -b main
  git -C "$dir" config user.name test
  git -C "$dir" config user.email test@example.invalid
  git -C "$dir" config commit.gpgsign false
  git -C "$dir" commit -q --allow-empty -m base
  git -C "$dir" tag base
  printf '%s\n' "$dir"
}

lines() { seq 1 "$1"; }

commit_all() { git -C "$1" add -A && git -C "$1" commit -q -m change; }

# run_case <name> <dir> <expected-exit> <expected-first-line or empty> [script args...]
run_case() {
  local name="$1" dir="$2" want_rc="$3" want_line="$4"
  shift 4
  local out rc
  out="$(cd "$dir" && bash "$SCRIPT" "$@" 2>/dev/null)"
  rc=$?
  if [[ "$rc" != "$want_rc" ]]; then
    failures+=("$name: exit $rc, want $want_rc")
    return
  fi
  if [[ -n "$want_line" && "$(head -n1 <<<"$out")" != "$want_line" ]]; then
    failures+=("$name: got '$(head -n1 <<<"$out")', want '$want_line'")
  fi
}

# check_size <追加> <削除> <期待する終了コード> <警告の有無 yes|no>: 既定の上限と目安の境界を確かめる
check_size() {
  local add="$1" del="$2" want_rc="$3" want_warn="$4" name="size_+$1_-$2" d err warn=no
  d="$(new_repo)"
  lines "$((del + 1))" >"$d/old.rs"; commit_all "$d"; git -C "$d" tag -f base >/dev/null
  lines 1 >"$d/old.rs"
  ((add == 0)) || lines "$add" >"$d/new.rs"
  commit_all "$d"
  run_case "$name" "$d" "$want_rc" "pr-size: +$add / -$del（追加の上限 1000、削除の上限 2500）" --base base
  err="$(cd "$d" && bash "$SCRIPT" --base base 2>&1 >/dev/null)"
  grep -q '^警告: 差分が目安（追加 800・削除 2000）を超えています' <<<"$err" && warn=yes
  [[ "$warn" == "$want_warn" ]] || failures+=("$name: 警告 $warn, want $want_warn")
}

# 目安以下は警告なしで通り、目安を超えて上限以下は警告つきで通り、上限を超えたら失敗する
check_size 800 2000 0 no
check_size 801 1 0 yes
check_size 1000 1 0 yes
check_size 1001 1 1 no
check_size 1 2001 0 yes
check_size 1 2500 0 yes
check_size 1 2501 1 no
check_size 1001 2501 1 no

# 追加の上限は --limit で変えられる
d="$(new_repo)"; lines 11 >"$d/a.rs"; commit_all "$d"
run_case add_limit_option "$d" 1 "pr-size: +11 / -0（追加の上限 10、削除の上限 2500）" --base base --limit 10

# 削除の上限は --delete-limit で変えられる
d="$(new_repo)"; lines 2100 >"$d/old.rs"; commit_all "$d"; git -C "$d" tag -f base >/dev/null
rm "$d/old.rs"; commit_all "$d"
run_case delete_limit_option "$d" 0 "pr-size: +0 / -2100（追加の上限 1000、削除の上限 2100）" --base base --delete-limit 2100

# 生成物の指定は base 側の .gitattributes から読む。
d="$(new_repo)"; printf 'tokens.json linguist-generated=true\n' >"$d/.gitattributes"; commit_all "$d"; git -C "$d" tag -f base >/dev/null
lines 1100 >"$d/tokens.json"; lines 5 >"$d/a.rs"; commit_all "$d"
run_case generated_excluded "$d" 0 "pr-size: +5 / -0（追加の上限 1000、削除の上限 2500）" --base base

d="$(new_repo)"; printf '\x00\x01\x02binary' >"$d/blob.bin"; commit_all "$d"
run_case binary_ignored "$d" 0 "pr-size: +0 / -0（追加の上限 1000、削除の上限 2500）" --base base

d="$(new_repo)"; lines 3 >"$d/my file.rs"; commit_all "$d"
run_case space_in_name "$d" 0 "pr-size: +3 / -0（追加の上限 1000、削除の上限 2500）" --base base

d="$(new_repo)"; lines 100 >"$d/old.rs"; commit_all "$d"; git -C "$d" tag -f base >/dev/null
git -C "$d" mv old.rs new.rs; sed -i '50s/.*/changed/' "$d/new.rs"; commit_all "$d"
run_case rename_counts_changes_only "$d" 0 "pr-size: +1 / -1（追加の上限 1000、削除の上限 2500）" --base base

# PR 自身が .gitattributes で自分を生成物扱いにしても、base の属性で数える。
d="$(new_repo)"; printf '* linguist-generated=true\n' >"$d/.gitattributes"; lines 1100 >"$d/a.rs"; commit_all "$d"
run_case self_exemption_ignored "$d" 1 "pr-size: +1101 / -0（追加の上限 1000、削除の上限 2500）" --base base

# base が解決できないときは 0 行で通さず、引数の誤りとして止まる。
d="$(new_repo)"; lines 1100 >"$d/a.rs"; commit_all "$d"
run_case missing_base_fails "$d" 2 "" --base origin/nope --limit 800

# --head で HEAD 以外の ref を比較先にできる（#642）。topic が +1100、HEAD（main）は +10。
d="$(new_repo)"; git -C "$d" switch -qc topic
lines 1100 >"$d/b.rs"; commit_all "$d"
git -C "$d" switch -q main; lines 10 >"$d/a.rs"; commit_all "$d"
run_case head_option "$d" 1 "pr-size: +1100 / -0（追加の上限 1000、削除の上限 2500）" --base base --head topic
run_case head_default "$d" 0 "pr-size: +10 / -0（追加の上限 1000、削除の上限 2500）" --base base
run_case missing_head_fails "$d" 2 "" --base base --head refs/heads/nope

# base・head は解決できるが共通祖先が無く差分を測れないときは、0 行で通さず専用の終了コード 3。
d="$(new_repo)"; git -C "$d" switch -q --orphan orphan; git -C "$d" rm -rfq --ignore-unmatch .
lines 5 >"$d/x.rs"; commit_all "$d"; git -C "$d" tag orphan-tip
run_case unmeasurable_diff "$d" 3 "" --base base --head orphan-tip

d="$(new_repo)"
run_case bad_args "$d" 2 "" --base base --limit abc
run_case bad_delete_limit "$d" 2 "" --base base --delete-limit abc

# check_help <name> <arg>: 使い方（usage: で始まる行）を標準出力に出し、終了コード 0 で終わる。
check_help() {
  local name="$1" arg="$2"
  local out rc
  out="$(bash "$SCRIPT" "$arg" 2>/dev/null)"
  rc=$?
  if [[ "$rc" != 0 ]]; then
    failures+=("$name: exit $rc, want 0")
    return
  fi
  if ! grep -q '^usage:' <<<"$out"; then
    failures+=("$name: stdout does not contain a 'usage:' line")
  fi
}

check_help help_long --help
check_help help_short -h

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
