#!/usr/bin/env bash
# workflow の Assert mise version が呼ぶ共通スクリプト（Issue #904）。
# `mise --version` の 1 つ目の項目（版）を pin と完全一致で比べる。部分一致
# （pin が 2026.12.1 で出力が 2026.12.10 のとき grep が当たる）や、不一致でも
# 正常終了する追加の処理を workflow の run に書けないよう、比較と失敗をこの
# 1 コマンドに閉じ込める。
# 使い方: bash scripts/assert-mise-version.sh <YYYY.M.P>
# 終了コード: 0 = 一致、1 = 不一致または mise --version の失敗（::error:: を出す）、2 = 引数の誤り

expected="${1:-}"
if [[ ! "$expected" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: $0 <YYYY.M.P>" >&2
  exit 2
fi
if ! out="$(mise --version)"; then
  echo "::error::mise --version failed"
  exit 1
fi
actual="$(printf '%s\n' "$out" | awk 'NR == 1 {print $1; exit}')"
if [[ "$actual" != "$expected" ]]; then
  echo "::error::mise version mismatch (expected ${expected}, got ${actual})"
  exit 1
fi
