#!/usr/bin/env bash
# mise run ael-check の本体（AEL で crate の境界を検査する）。cmd.exe では
# `VAR=1 cmd` や `${VAR:+...}` が解釈できず Windows の mise run で失敗するため、
# 環境変数の扱いは bash に任せる。
# AEL_NO_DAEMON=1: 検査のたびに常駐プロセスを残さない。
# PELWAY_AEL_SPEC_APPROVED: コミットしていない仕様の変更を、承認を得たあとだけ通す（mise.toml の ael-check 参照）。
set -euo pipefail

export AEL_NO_DAEMON=1
if [[ -n "${PELWAY_AEL_SPEC_APPROVED:-}" ]]; then
  exec ael check --strict --allow-spec-edit
fi
exec ael check --strict
