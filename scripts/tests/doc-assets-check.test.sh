#!/usr/bin/env bash
# scripts/doc-links-check.ts と scripts/media-dirs-check.ts のテスト。一時 git リポジトリに文書と画像を置き、
# 切れたリンクと置き場所の外の画像で失敗すること、正しいものを通すことを確かめる。
set -uo pipefail

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
REPO="$ROOT/repo"

reset_repo() {
  rm -rf "$REPO"
  mkdir -p "$REPO/docs/sub" "$REPO/src"
  git -C "$REPO" init -q -b main
  printf 'ignored.md\n' >"$REPO/.gitignore"
  printf 'x\n' >"$REPO/src/a.rs"
  cat >"$REPO/docs/target.md" <<'MD'
---
title: x
---
# 見出し 1：`code_x` と A/B

## Same

## Same

本文 <a id="inline-id"></a> と `<a id="in-code"></a>`

<a name="block-name"></a>

```html
<a id="in-fence"></a>
# not-a-heading
```
MD
}

# run <script> : 終了コードを RC、出力を OUT に入れる。
run() {
  RC=0
  OUT="$(bun "$SCRIPTS/$1" "$REPO" 2>&1)" || RC=$?
}

# links <name> <期待する終了コード> <出力に含まれる文字列か空> <docs/page.md の本文>
links() {
  printf '%s\n' "$4" >"$REPO/docs/page.md"
  run doc-links-check.ts
  [[ "$RC" == "$2" ]] || failures+=("$1: exit $RC, want $2: $OUT")
  [[ -z "$3" || "$OUT" == *"$3"* ]] || failures+=("$1: output lacks '$3': $OUT")
}

reset_repo
links ok_file 0 "" '[a](target.md) [d](sub/../../src) [s](../src/a.rs#L1) [r](/docs/target.md) [q](target.md?plain=1#L3)'
links ok_external 0 "" '[a](https://example.invalid/x.md#y) [m](mailto:a@example.invalid) [p](//example.invalid/x)'
links ok_heading 0 "" '[a](target.md#見出し-1code_x-と-ab) [e](target.md#%E8%A6%8B%E5%87%BA%E3%81%97-1code_x-%E3%81%A8-ab)'
links ok_duplicate_heading 0 "" '[a](target.md#same) [b](target.md#same-1)'
links ok_html_anchor 0 "" '[a](target.md#inline-id) [b](target.md#block-name)'
links ok_same_page 0 "" $'# Here\n\n[a](#here)'
links ok_top_same_page 0 "" '[a](#top)'
links ok_top_other_page 0 "" '[a](target.md#TOP)'
links bad_top_missing_file 1 "none.md" '[a](none.md#top)'
links ok_code_is_not_link 0 "" $'`[a](none.md)`\n\n```\n[a](none.md)\n```\n\n<!-- [a](none.md) <a href="none.md"> -->'
links bad_file 1 "docs/page.md:3: none.md" $'# T\n\n[a](none.md)'
links bad_line_of_longer_target 1 "docs/page.md:3: ../target.md:" $'[a](../target.md#x)\n\n[b](../target.md)'
links bad_reference 1 "none.md" $'[a][r]\n\n[r]: none.md'
links bad_image 1 "none.png" '![a](none.png)'
links bad_html 1 "none.png" '<p><img src="none.png"></p>'
links bad_html_unquoted 1 "none.md" '<a href=none.md>x</a>'
links ok_html_unquoted 0 "" $'<a name=sec></a> [a](#sec) <a href=target.md>x</a>'
links ok_href_in_attribute_value 0 "" $'<a title="例: href=none.md id=ghost" href="target.md">x</a>'
links bad_id_in_attribute_value 1 "#ghost" $'<a title="例: id=ghost" href="target.md">x</a> [a](#ghost)'
links bad_html_after_gt 1 "none.md" '<a title="a > b" href="none.md">x</a>'
links bad_between_rules 1 "docs/page.md:3: none.md" $'---\n\n[a](none.md)\n\n---'
links bad_table 1 "none.md" $'| a |\n|---|\n| [x](none.md) |'
links bad_anchor 1 "#none" '[a](target.md#none)'
links bad_same_page_anchor 1 "#none" '[a](#none)'
links bad_third_duplicate 1 "#same-2" '[a](target.md#same-2)'
links bad_anchor_in_code 1 "#in-code" '[a](target.md#in-code)'
links bad_anchor_in_fence 1 "#in-fence" '[a](target.md#in-fence)'
links bad_front_matter 1 "#title-x" '[a](target.md#title-x)'
links bad_case 1 "Target.md" '[a](Target.md)'
links bad_outside_repo 1 "../../x.md" '[a](../../x.md)'
printf 'x\n' >"$REPO/docs/ignored.md"
links bad_ignored_file 1 "ignored.md" '[a](ignored.md)'

# 追跡しているファイルを消すと、そこを指すリンクが切れる。
links before_delete 0 "" '[a](../src/a.rs)'
git -C "$REPO" add -A
rm "$REPO/src/a.rs"
links bad_deleted_file 1 "src/a.rs" '[a](../src/a.rs)'

# 例外はリンク元とリンク先の組だけに効く。切れが無くなったら例外を外すよう失敗する。
reset_repo
skill="$REPO/.agents/skills/podman/SKILL.md"
known='[a](../docker-management/) [b](../../orchestration/kubernetes-ops/) [c](../../../security/hardening/container-hardening/)'
mkdir -p "$(dirname "$skill")"
printf '%s\n' "$known" >"$skill"
links ok_exception 0 "" 'x'
printf '%s [d](none.md)\n' "$known" >"$skill"
links bad_other_link_in_exception 1 "SKILL.md:1: none.md" 'x'
printf 'x\n' >"$skill"
links bad_unused_exception 1 "KNOWN_BROKEN" 'x'

reset_repo
mkdir -p "$REPO/assets/logo"
printf 'x' >"$REPO/assets/logo/a.png"
run media-dirs-check.ts
[[ "$RC" == 0 ]] || failures+=("media_allowed: exit $RC, want 0: $OUT")
for f in docs/shot.png docs/sub/Shot.PNG src/demo.mp4 docs/demo.wmv docs/demo.mpeg docs/demo.mpg top.svg assets.gif; do
  printf 'x' >"$REPO/$f"
  run media-dirs-check.ts
  [[ "$RC" == 1 && "$OUT" == *"$f: "* ]] || failures+=("media_outside $f: exit $RC: $OUT")
  git -C "$REPO" add -A
  run media-dirs-check.ts
  [[ "$RC" == 1 ]] || failures+=("media_outside_tracked $f: exit $RC: $OUT")
  rm "$REPO/$f"
done

# git のリポジトリでなければ、通さずに 2 で終わる。
mkdir "$ROOT/plain"
REPO="$ROOT/plain"
for s in doc-links-check.ts media-dirs-check.ts; do
  GIT_CEILING_DIRECTORIES="$ROOT" run "$s"
  [[ "$RC" == 2 ]] || failures+=("not_a_repo $s: exit $RC, want 2: $OUT")
done

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "doc-assets-check: all cases passed"
