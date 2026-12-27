#!/usr/bin/env bun
/**
 * AEL（.ael/）が見ない 2 つを確かめ、`ael-check` タスクで一緒に走らせる（Issue #1158・#1688）。
 * - 開発用に留める crate 間の依存が、通常・ビルドの依存に入っていないこと。AEL は Cargo.toml の依存の区分を見ない。
 * - src/ に `extern crate … as …` が無いこと。AEL は extern crate で付けた別名を追えず、別名越しの参照を通してしまう。
 */
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { join } from "node:path";

// [依存する側, dev-dependencies に留める相手]。理由は .ael/system.k の同じ境界の reason にある。
const DEV_ONLY: [string, string][] = [
  ["pelway-http", "pelway-llm"],
  ["pelway-client-ui", "pelway-http"],
];

type Dep = { name: string; kind: "dev" | "build" | null };
const root = process.argv[2] ?? ".";
const r = spawnSync("cargo", ["metadata", "--no-deps", "--format-version", "1"], { cwd: root, maxBuffer: 64 * 1024 * 1024 });
if (r.status !== 0) {
  console.error(`crate-deps-check: cargo metadata に失敗\n${r.stderr ?? r.error}`);
  process.exit(2);
}
const packages: { name: string; dependencies: Dep[] }[] = JSON.parse(r.stdout.toString("utf8")).packages;
let failed = false;
for (const [from, to] of DEV_ONLY) {
  const pkg = packages.find((p) => p.name === from);
  if (!pkg) {
    console.error(`crate-deps-check: ${from} がワークスペースに無い。消したなら DEV_ONLY からも外す`);
    failed = true;
  } else if (pkg.dependencies.some((d) => d.name === to && d.kind !== "dev")) {
    console.error(`crate-deps-check: ${from} の ${to} への依存は dev-dependencies に留める（理由は .ael/system.k）`);
    failed = true;
  }
}
for (const file of new Bun.Glob("crates/*/src/**/*.rs").scanSync({ cwd: root })) {
  const source = readFileSync(join(root, file), "utf8").replace(/\/\/.*/g, "");
  if (/\bextern\s+crate\s+(r#)?\w+\s+as\b/.test(source)) {
    console.error(`crate-deps-check: ${file.replaceAll("\\", "/")}: extern crate に別名を付けない（AEL が参照を追えない。use … as を使う）`);
    failed = true;
  }
}
if (failed) process.exit(1);
console.log("crate-deps-check: ok");
