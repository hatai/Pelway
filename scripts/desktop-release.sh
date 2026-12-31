#!/usr/bin/env bash
# デスクトップアプリのリリースの workflow（.github/workflows/desktop-release.yml）が呼ぶ処理。
# 公開した Release には添付を足せず、同じタグ名も使い直せない（Immutable releases）ので、そろうまで公開しない。
# 使い方:
#   scripts/desktop-release.sh check                   タグと package.json の版を照らす
#   scripts/desktop-release.sh collect <入力> <出力>   OS ごとの配布物を 1 か所に集め、SHA256SUMS を 1 つにする
#   scripts/desktop-release.sh publish <dir>           タグの下書きの Release に添付してから公開する
# Release もタグも作らない。
set -euo pipefail

die() { echo "::error::desktop-release: $*" >&2; exit 1; }

check() {
  local version expected tag
  version="$(jq -r .version "$(dirname "${BASH_SOURCE[0]}")/../client/apps/desktop/package.json")"
  expected="desktop-v$version"
  if [[ "$REF_TYPE" == tag ]]; then
    [[ -z "$DRY_RUN_TAG" ]] || die "タグを ref にすると公開になる。dry_run_tag は、ブランチからの dry-run でだけ使う"
    tag="$REF_NAME"
  else
    tag="${DRY_RUN_TAG:-$expected}"
  fi
  [[ "$tag" =~ ^desktop-v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "タグ $tag が desktop-vX.Y.Z の形でない"
  [[ "$tag" == "$expected" ]] || die "タグ $tag が package.json の版 $version と合わない"
  echo "$tag は package.json の版と合う"
}

collect() {
  local in="$1" out="$2" dir file ext
  mkdir -p "$out"
  for dir in "$in"/*/; do
    (cd "$dir" && sha256sum --check --strict SHA256SUMS >&2) || die "$dir の配布物が SHA256SUMS と合わない"
    while read -r _ file; do
      [[ -f "$dir/$file.cdx.json" ]] || die "SBOM の $file.cdx.json が無い"
      cp --no-clobber "$dir/$file" "$dir/$file.cdx.json" "$out/"
    done <"$dir/SHA256SUMS"
    for manifest in "$dir"/latest*.yml; do
      [[ -e "$manifest" ]] || continue
      local base
      base="$(basename "$manifest")"
      [[ "$base" == latest.yml || "$base" == latest-linux.yml ]] || die "更新の manifest $base は知らない名前"
      [[ ! -e "$out/$base" ]] || die "更新の manifest $base が重なっている"
      cp "$manifest" "$out/"
    done
    cat "$dir/SHA256SUMS" >>"$out/SHA256SUMS"
  done
  for ext in exe dmg zip AppImage; do
    [[ "$(grep -c "\.$ext\$" "$out/SHA256SUMS")" == 1 ]] || die "$ext の配布物が 1 つでない"
  done
  for manifest in latest.yml latest-linux.yml; do
    [[ -f "$out/$manifest" ]] || die "更新の manifest $manifest が無い"
  done
}

# タグが今も残っていて、このビルドの元のコミットを指していること。無いタグのまま公開すると、GitHub がタグを作る。
check_tag() {
  local sha
  sha="$(gh api "repos/$GITHUB_REPOSITORY/commits/tags/$TAG" --jq .sha)" || sha=""
  [[ "$sha" == "$GITHUB_SHA" ]] || die "タグ $TAG が $GITHUB_SHA を指していない（今は ${sha:-無い}）"
}

publish() {
  local dir="$1" draft id api
  (cd "$dir" && sha256sum --check --strict SHA256SUMS) || die "配布物が SHA256SUMS と合わない"
  check_tag
  read -r draft id < <(gh release view "$TAG" --repo "$GITHUB_REPOSITORY" --json isDraft,databaseId --jq '"\(.isDraft) \(.databaseId)"') \
    || die "$TAG の下書きの Release が無い（この workflow は作らない）"
  [[ "$draft" == true ]] || die "$TAG の Release が下書きでない（公開した Release は変えられない）"
  # 途中で失敗した実行をやり直せるように、下書きに残っている同じ名前の添付は置き換える。
  gh release upload "$TAG" "$dir"/* --repo "$GITHUB_REPOSITORY" --clobber
  # タグ名で引き直すと、作り直された別の下書きに当たりうる。ここからは、初めに見た Release の ID だけを使う。
  api="repos/$GITHUB_REPOSITORY/releases/$id"
  diff <(cd "$dir" && sha256sum -- * | awk '{print $2, "sha256:" $1}' | sort) \
    <(gh api --paginate "$api/assets" --jq '.[] | "\(.name) \(.digest)"' | sort) >&2 \
    || die "下書きの添付が、作った配布物とそろわない"
  check_tag
  gh api --method PATCH "$api" -F draft=false --jq .html_url
}

case "${1:-}:$#" in
  check:1 | collect:3 | publish:2) "$@" ;;
  *) grep -E '^#( |$)' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
esac
