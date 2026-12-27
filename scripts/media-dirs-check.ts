#!/usr/bin/env bun
/**
 * 画像と動画が、決めた置き場所の外に無いことを確かめる（mise run media-dirs-check）。
 *
 * PR のスクリーンショットなど、一度見せれば済む画像でリポジトリを太らせないため。
 * git が管理するファイルと、未追跡で無視されていないファイルを見る。
 *
 * 使い方: bun scripts/media-dirs-check.ts [<root>]
 * 終了コード: 0 = 外に無い、1 = 外にある、2 = 検査できない
 */
import { spawnSync } from "node:child_process";
import { lstatSync } from "node:fs";
import { join } from "node:path";

/** 画像と動画を置いてよいディレクトリ。足すときは、何のための画像かを書く。 */
const ALLOWED_DIRS: { dir: string; purpose: string }[] = [
  { dir: "assets/", purpose: "ロゴなどのブランド素材" },
  { dir: "docs/design/brief-2026-11-10/refs/", purpose: "デザインの依頼書の参考画像" },
  { dir: "docs/technical/v0.7/sources/", purpose: "凍結した原本の写し" },
  { dir: "client/packages/ui/vrt/", purpose: "部品の画像の比較（mise run client:vrt）の基準の画像" },
  { dir: ".agents/skills/mutation-testing/assets/", purpose: "外部のスキルに同梱の画像" },
];
const MEDIA = /\.(png|apng|jpe?g|jfif|gif|webp|avif|jxl|heic|heif|bmp|tiff?|ico|icns|svgz?|mp4|m4v|mov|webm|mkv|avi|wmv|asf|flv|f4v|mpe?g|m2ts|ogv|3gp|3g2)$/i;

const root = process.argv[2] ?? ".";
const ls = spawnSync("git", ["-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"], { maxBuffer: 64 * 1024 * 1024 });
if (ls.status !== 0) {
  console.error(`media-dirs-check: git ls-files に失敗しました: ${ls.stderr}`);
  process.exit(2);
}
const media = [...new Set(ls.stdout.toString("utf8").split("\0"))]
  .filter((p) => MEDIA.test(p) && lstatSync(join(root, p), { throwIfNoEntry: false }));
const outside = media.filter((p) => !ALLOWED_DIRS.some(({ dir }) => p.startsWith(dir))).sort();
if (outside.length) {
  for (const p of outside) console.error(`${p}: 画像と動画の置き場所の外にあります`);
  console.error("media-dirs-check: 置いてよいディレクトリ:");
  for (const { dir, purpose } of ALLOWED_DIRS) console.error(`  ${dir}（${purpose}）`);
  console.error("PR に見せるだけの画像はコミットせず、docs/agents/pr-image-attachments.md の手順で添付してください");
  process.exit(1);
}
console.log(`media-dirs-check: 画像と動画 ${media.length} 件は、すべて決めた置き場所にあります`);
