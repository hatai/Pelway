[package]
name = "pelway"
edition = "v0.13.3"
version = "0.1.0"

[dependencies]
ael = { path = ".gen/ael" }
packs = { path = ".gen/packs" }

[ael]
# crates/ の外は対象にしない。crate の tests/ と examples/ は AEL の既定で対象から外れるので、
# src/ で禁じた依存を dev-dependencies として使える。
# ここに足すと境界の検査から外れる。変えるときは docs/dev-environment.md の「境界の検査（AEL）」に従う。
ignore = [
    ".pelway-review/**",
    "client/**",
    "scripts/**",
]
