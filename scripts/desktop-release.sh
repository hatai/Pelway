#!/usr/bin/env bash
# デスクトップアプリのリリースの workflow（.github/workflows/desktop-release.yml）が呼ぶ処理。
# 公開した Release には添付を足せず、同じタグ名も使い直せない（Immutable releases）ので、そろうまで公開しない。
# 使い方:
#   scripts/desktop-release.sh check                   タグと package.json の版を照らし、公開するか（publish=true|false）を出す
#   scripts/desktop-release.sh collect <入力> <出力>   OS ごとの配布物を 1 か所に集め、SHA256SUMS を 1 つにする
#   scripts/desktop-release.sh publish <dir>           タグの下書きの Release に添付してから公開する
# Release もタグも作らない。
set -euo pipefail

die() { echo "::error::desktop-release: $*" >&2; exit 1; }

check() {
  local version expected tag publish=false
  version="$(jq -r .version "$(dirname "${BASH_SOURCE[0]}")/../client/apps/desktop/package.json")"
  expected="desktop-v$version"
  if [[ "$REF_TYPE" == tag ]]; then
    [[ -z "$DRY_RUN_TAG" ]] || die "タグを ref にすると公開になる。dry_run_tag は、ブランチからの dry-run でだけ使う"
    tag="$REF_NAME" publish=true
  else
    tag="${DRY_RUN_TAG:-$expected}"
  fi
  [[ "$tag" =~ ^desktop-v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "タグ $tag が desktop-vX.Y.Z の形でない"
  [[ "$tag" == "$expected" ]] || die "タグ $tag が package.json の版 $version と合わない"
  echo "publish=$publish"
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
    cat "$dir/SHA256SUMS" >>"$out/SHA256SUMS"
  done
  for ext in exe dmg zip AppImage; do
    [[ "$(grep -c "\.$ext\$" "$out/SHA256SUMS")" == 1 ]] || die "$ext の配布物が 1 つでない"
  done
}

# タグが今も残っていて、このビルドの元のコミットを指していること。無いタグのまま公開すると、GitHub がタグを作る。
check_tag() {
  local sha
  sha="$(gh api "repos/$GITHUB_REPOSITORY/commits/tags/$TAG" --jq .sha)" || sha=""
  [[ "$sha" == "$GITHUB_SHA" ]] || die "タグ $TAG が $GITHUB_SHA を指していない（今は ${sha:-無い}）"
}

publish() {
  local dir="$1" draft names
  (cd "$dir" && sha256sum --check --strict SHA256SUMS) || die "配布物が SHA256SUMS と合わない"
  check_tag
  draft="$(gh release view "$TAG" --repo "$GITHUB_REPOSITORY" --json isDraft --jq .isDraft)" \
    || die "$TAG の下書きの Release が無い（この workflow は作らない）"
  [[ "$draft" == true ]] || die "$TAG の Release が下書きでない（公開した Release は変えられない）"
  # 途中で失敗した実行をやり直せるように、下書きに残っている同じ名前の添付は置き換える。
  gh release upload "$TAG" "$dir"/* --repo "$GITHUB_REPOSITORY" --clobber
  names="$(gh release view "$TAG" --repo "$GITHUB_REPOSITORY" --json assets --jq '.assets[].name')"
  diff <(cd "$dir" && printf '%s\n' * | sort) <(sort <<<"$names") >&2 || die "下書きの添付が、作った配布物とそろわない"
  check_tag
  gh release edit "$TAG" --repo "$GITHUB_REPOSITORY" --draft=false
}

case "${1:-}:$#" in
  check:1 | collect:3 | publish:2) "$@" ;;
  *) grep -E '^#( |$)' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
esac
