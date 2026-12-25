#!/usr/bin/env bash
# PR の差分行数を追加行と削除行に分けて数え、どちらかの上限を超えたら失敗する。
# 目安（追加 800・削除 2000）を超えて上限以下のときは、警告だけを標準エラーに出して通す。
# base 側の .gitattributes で linguist-generated を付けたファイルとバイナリは数えない。
# 使い方: scripts/pr-size.sh [--base <ref>] [--head <ref>] [--limit <n>] [--delete-limit <n>]（既定: origin/main, HEAD, 1000, 2500）
# 終了コード: 0 = 両方とも上限以下（目安を超えた警告を含む）、1 = 上限超え、2 = 引数の誤り、3 = 差分を測れない（base・head は解決できても共通祖先が無いなど）
set -euo pipefail

base="origin/main"
head="HEAD"
target=800
delete_target=2000
limit=1000
delete_limit=2500

usage_text="usage: $0 [--base <ref>] [--head <ref>] [--limit <n>] [--delete-limit <n>]"

usage() { echo "$usage_text" >&2; exit 2; }

help() {
  cat <<EOF
$usage_text

PR の差分行数を追加行と削除行に分けて数え、どちらかの上限を超えたら失敗する。
目安（追加 $target・削除 $delete_target）を超えて上限以下のときは、警告だけを標準エラーに出して通す。
base 側の .gitattributes で linguist-generated を付けたファイルとバイナリは数えない。

options:
  --base <ref>          比較元の ref（既定: origin/main）
  --head <ref>          比較先の ref（既定: HEAD）
  --limit <n>           追加行数の上限（既定: 1000）
  --delete-limit <n>    削除行数の上限（既定: 2500）
  -h, --help            この使い方を標準出力に出して終了する

終了コード: 0 = 両方とも上限以下（目安を超えた警告を含む）、1 = 上限超え、2 = 引数の誤り、3 = 差分を測れない（共通祖先が無いなど）
EOF
  exit 0
}

while (($#)); do
  case "$1" in
    -h|--help) help ;;
    --base) (($# >= 2)) || usage; base="$2"; shift 2 ;;
    --head) (($# >= 2)) || usage; head="$2"; shift 2 ;;
    --limit) (($# >= 2)) || usage; limit="$2"; shift 2 ;;
    --delete-limit) (($# >= 2)) || usage; delete_limit="$2"; shift 2 ;;
    *) usage ;;
  esac
done
[[ "$limit" =~ ^[0-9]+$ ]] || usage
[[ "$delete_limit" =~ ^[0-9]+$ ]] || usage
if ! git rev-parse --verify --quiet "$base^{commit}" >/dev/null; then
  echo "pr-size: base $base が見つかりません（git fetch origin main を先に実行する）" >&2
  exit 2
fi
if ! git rev-parse --verify --quiet "$head^{commit}" >/dev/null; then
  echo "pr-size: head $head が見つかりません" >&2
  exit 2
fi

is_generated() {
  local value
  # 属性は base 側の .gitattributes から読む。PR 自身の .gitattributes で自分を除外させない。
  value="$(git check-attr --source "$base" linguist-generated -- "$1" | sed 's/^.*: linguist-generated: //')"
  [[ "$value" == "set" || "$value" == "true" ]]
}

added_total=0
deleted_total=0
per_file=()

# -z 形式: 通常は "add<TAB>del<TAB>path\0"、リネームは "add<TAB>del<TAB>\0old\0new\0"。
# git diff の失敗（共通祖先が無いなど）を呼び出し元に伝えるため、先にファイルへ出して
# 正常終了を確かめてから読む（プロセス置換の終了コードは親のシェルに伝わらない）。
numstat_file="$(mktemp)"
trap 'rm -f "$numstat_file"' EXIT
if ! git diff --numstat -z -M "$base...$head" >"$numstat_file"; then
  echo "pr-size: 差分を測れません（$base...$head）" >&2
  exit 3
fi
while IFS= read -r -d '' record; do
  added="${record%%$'\t'*}"
  rest="${record#*$'\t'}"
  deleted="${rest%%$'\t'*}"
  path="${rest#*$'\t'}"
  if [[ -z "$path" ]]; then
    IFS= read -r -d '' _ # rename の旧パス（数えない）
    IFS= read -r -d '' path
  fi
  [[ "$added" == "-" ]] && continue
  is_generated "$path" && continue
  added_total=$((added_total + added))
  deleted_total=$((deleted_total + deleted))
  per_file+=("$((added + deleted))"$'\t'"$path"$'\t'"+$added"$'\t'"-$deleted")
done <"$numstat_file"

echo "pr-size: +$added_total / -$deleted_total（追加の上限 $limit、削除の上限 $delete_limit）"

if ((added_total > limit || deleted_total > delete_limit)); then
  if ((added_total > limit)); then
    echo "追加行が上限（$limit）を超えています。" >&2
  fi
  if ((deleted_total > delete_limit)); then
    echo "削除行が上限（$delete_limit）を超えています。" >&2
  fi
  echo "行数の多いファイル:" >&2
  printf '%s\n' "${per_file[@]}" | sort -rn | head -n 10 | cut -f2- >&2
  exit 1
fi

if ((added_total > target || deleted_total > delete_target)); then
  echo "警告: 差分が目安（追加 $target・削除 $delete_target）を超えています。上限以下なのでこのまま進められます。" >&2
fi
