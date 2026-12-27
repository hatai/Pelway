// packages/ui の部品には必ずストーリーを付ける決まりの検査。どのストーリーも、エラーなく描けることまで確かめる。
// 部品を動的に集めて読むため、import の向きを文字列で検査する packages/ui の中ではなく、ここに置く。
import { afterEach, beforeEach, expect, spyOn, test } from "bun:test";
import { join } from "node:path";
import { Glob } from "bun";
import { act as actOctane } from "octane";
import { act, createElement, type ComponentType, type ReactNode } from "react";
import { createRoot, type Root } from "react-dom/client";

type Args = Record<string, unknown>;
type Story = { args?: Args; render?: (args: Args, context: never) => ReactNode };
type StoryMeta = Story & { component?: ComponentType<Args> & { hosted?: unknown } };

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

let root: Root | undefined;
const globals = globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean };

beforeEach(() => {
  globals.IS_REACT_ACT_ENVIRONMENT = true;
});
afterEach(async () => {
  await act(async () => root?.unmount());
  root = undefined;
  document.body.replaceChildren();
  delete globals.IS_REACT_ACT_ENVIRONMENT;
});

test("packages/ui が export する部品には、必ずストーリーがある", () => {
  const shown = new Set<unknown>(
    storyFiles.filter(({ stories }) => Object.keys(stories).length > 0).map(({ meta }) => meta.component?.hosted),
  );
  const missing = components.filter(({ component }) => !shown.has(component)).map(({ label }) => label);
  // 落ちたら、部品の隣に <部品の名前>.stories.tsx を足す（client/README.md の「部品のカタログ（Storybook）」）。
  expect(missing).toEqual([]);
  expect(components.length).toBeGreaterThan(0);
});

test("Octane のコードは、Storybook が React のコードと見分けられるように印を付ける", async () => {
  const paths = [...new Glob("**/*.{ts,tsx}").scanSync(UI)].filter((path) => !/\.(?:test|stories)\.tsx?$/.test(path));
  const unmarked: string[] = [];
  for (const path of paths.filter((path) => path !== "story.tsx")) {
    const source = await Bun.file(join(UI, path)).text();
    const isOctane = path.endsWith(".tsx") || /^import (?!type )[^;]*? from "octane"/m.test(source);
    if (isOctane && !source.startsWith("/** @jsxImportSource octane */")) unmarked.push(path);
  }
  // 印が無いと、試験は通っても、Storybook では React の部品として変換されて動かない。
  expect(unmarked).toEqual([]);
});

test.each(
  storyFiles.flatMap(({ path, meta, stories }) =>
    Object.entries(stories).map(([name, story]) => ({ name: `${path} の ${name}`, meta, story })),
  ),
)("ストーリーを描ける: $name", async ({ meta, story }) => {
  // effect で投げた例外は render からは出ず、console.error に出るだけのことがあるので、それも失敗にする。
  using consoleError = spyOn(console, "error");
  const args = { ...meta.args, ...story.args };
  const draw = story.render ?? meta.render;
  if (meta.component === undefined) throw new Error("ストーリーの meta に component がありません");
  const node = draw === undefined ? createElement(meta.component, args) : draw(args, {} as never);
  const container = document.body.appendChild(document.createElement("div"));
  root = createRoot(container);
  // React の act は Octane の effect を待たないので、Octane の act で包む。
  await actOctane(() => act(async () => root?.render(node)));
  expect(consoleError).not.toHaveBeenCalled();
  // 何も描かれなければ、包む所が壊れている。
  expect(document.querySelector("[class^='pw-']")).not.toBeNull();
});
