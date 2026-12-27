// packages/ui の部品には必ずストーリーを付ける決まりの検査。どのストーリーも、エラーなく描けることまで確かめる。
// 部品を動的に集めて読むため、import の向きを文字列で検査する packages/ui の中ではなく、ここに置く。
import { afterEach, expect, spyOn, test } from "bun:test";
import { join } from "node:path";
import { cleanup, render } from "@octanejs/testing-library";
import { Glob } from "bun";
import type { Story, StoryMeta } from "../packages/ui/src/story";

const UI = join(import.meta.dirname, "../packages/ui/src");

const load = async (pattern: string, skip?: RegExp) => {
  const paths = [...new Glob(pattern).scanSync(UI)].filter((path) => skip?.test(path) !== true).sort();
  return Promise.all(
    paths.map(async (path) => ({ path, exports: (await import(join(UI, path))) as Record<string, unknown> })),
  );
};

const storyFiles = (await load("**/*.stories.tsx")).map(({ path, exports }) => {
  const { default: meta, ...stories } = exports;
  return { path, meta: meta as StoryMeta, stories: stories as Record<string, Story> };
});
// .tsx が export する、大文字で始まる名前の関数と、default export の関数を部品とみなす。
const components = (await load("**/*.tsx", /\.(?:test|stories)\.tsx$/)).flatMap(({ path, exports }) =>
  Object.entries(exports)
    .filter(([name, value]) => typeof value === "function" && /^(?:[A-Z]|default$)/.test(name))
    .map(([name, component]) => ({ label: `${path} の ${name}`, component })),
);

afterEach(cleanup);

test("packages/ui が export する部品には、必ずストーリーがある", () => {
  const shown = new Set<unknown>(
    storyFiles.filter(({ stories }) => Object.keys(stories).length > 0).map(({ meta }) => meta.component),
  );
  const missing = components.filter(({ component }) => !shown.has(component)).map(({ label }) => label);
  // 落ちたら、部品の隣に <部品の名前>.stories.tsx を足す（client/README.md の「部品のカタログ（Storybook）」）。
  expect(missing).toEqual([]);
  expect(components.length).toBeGreaterThan(0);
});

test.each(
  storyFiles.flatMap(({ path, meta, stories }) =>
    Object.entries(stories).map(([name, story]) => ({ name: `${path} の ${name}`, meta, story })),
  ),
)("ストーリーを描ける: $name", ({ meta, story }) => {
  // effect で投げた例外は render からは出ず、console.error に出るだけなので、それも失敗にする。
  using consoleError = spyOn(console, "error");
  const args = { ...meta.args, ...story.args };
  const draw = story.render ?? meta.render;
  if (draw !== undefined) render(() => draw(args, {} as Parameters<typeof draw>[1]));
  else if (meta.component !== undefined) render(meta.component, { props: args });
  else throw new Error("ストーリーの meta に component がありません");
  expect(consoleError).not.toHaveBeenCalled();
});
