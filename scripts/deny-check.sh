#!/usr/bin/env bash
# mise run deny-check の本体（cargo-deny）。cmd.exe では動かないため bash で書く。
# 設定は deny.toml と deny-warn.toml。例外の足し方は docs/dev-environment.md の「cargo-deny」節。
set -euo pipefail

# 第1段（ゲート）: vulnerability・yanked・ライセンス・bans（wildcards）・sources は失敗。
cargo deny check

# 第2段（警告の表示）: unmaintained / unsound。deny.toml では none（ゲートを失敗させない）なので、
# deny-warn.toml で all として検出だけ行い、結果を警告として表示して終了コード 0 で終える
# （cargo-deny 0.22.3 に警告レベルの設定が無いための代替。Issue #168 の受け入れ条件）。
# deny.toml の ignore に載った既知の勧告は毎回警告に出る（依存が評価グラフに入っているものだけ。フォロー Issue で解消。deny.toml が台帳）。
# 新規のものが出たら、deny.toml の ignore に理由とフォロー Issue 番号を添えて登録するか依存を更新する。
# 警告行への組み立て（advisory の ID の抜き出しを含む）は scripts/deny-warn-extract.sh が担い、
# scripts/tests/deny-warn-extract.test.sh（script-test 経由）が cargo-deny の実際の出力を
# 写した固定サンプルで確かめる。
warn_out="$(cargo deny --config deny-warn.toml check advisories 2>&1 || true)"
printf '%s\n' "$warn_out" | bash scripts/deny-warn-extract.sh >&2
