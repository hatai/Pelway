#!/usr/bin/env bash
# Cargo.lock の owned_ttf_parser が yank された 0.25.1 でないことを確かめる。
set -euo pipefail

python3 - <<'PY'
from pathlib import Path

entries = []
current = None
for line in Path("Cargo.lock").read_text().splitlines():
    if line == "[[package]]":
        if current and current.get("name") == "owned_ttf_parser":
            entries.append(current)
        current = {}
    elif current is not None and line.startswith("name = "):
        current["name"] = line.split('"')[1]
    elif current is not None and line.startswith("version = "):
        current["version"] = line.split('"')[1]
if current and current.get("name") == "owned_ttf_parser":
    entries.append(current)

versions = [entry["version"] for entry in entries]
if not versions:
    raise SystemExit("owned_ttf_parser が Cargo.lock に無い（yank されていない版への置き換えが必要）")
if "0.25.1" in versions:
    raise SystemExit(f"owned_ttf_parser 0.25.1 が Cargo.lock に残っている: {versions}")
print(f"ok owned_ttf_parser versions: {', '.join(versions)}")
PY
