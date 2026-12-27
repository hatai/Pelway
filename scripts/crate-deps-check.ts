#!/usr/bin/env bun
/**
 * 開発用に留める crate 間の依存が、通常・ビルドの依存に入っていないことを確かめる（Issue #1158）。
 * AEL（.ael/）はソースの import だけを見て Cargo.toml の依存の区分を見ないので、`ael-check` タスクで一緒に走らせる。
 */
import { spawnSync } from "node:child_process";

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
if (failed) process.exit(1);
console.log("crate-deps-check: ok");
