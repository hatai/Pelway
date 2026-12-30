// packages/ui の部品には必ずストーリーを付ける決まりの検査。どのストーリーも、エラーなく描けることまで確かめる。
// 部品を動的に集めて読むため、import の向きを文字列で検査する packages/ui の中ではなく、ここに置く。
import { afterEach, beforeAll, beforeEach, expect, spyOn, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { Glob } from "bun";
import { act as actOctane } from "octane";
import { act, createElement, useEffect, useState, type ComponentType, type ReactNode } from "react";
import { createRoot, type Root } from "react-dom/client";
import { composeStory, setProjectAnnotations } from "@storybook/react-vite";
import axe from "axe-core";
import { axeExceptions, incompleteAxeExceptions, withoutAxeExceptions, type AxeException } from "./axe-exceptions";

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

// 通知は、この 3 つの種類を同じ見た目で出す。
const SAME_LOOK = new Set(["toast--info", "toast--neutral", "toast--success"]);

test("同じ部品のストーリーは、画像の比較（VRT）の基準がそれぞれ違う", () => {
  const snapshots = join(UI, "../vrt/stories.e2e.ts-snapshots");
  const seen = new Map<string, string>();
  const same: string[] = [];
  for (const file of readdirSync(snapshots).sort()) {
    const id = file.replace("-chromium-linux.png", "");
    if (SAME_LOOK.has(id)) continue;
    const image = `${id.split("--")[0]} ${readFileSync(join(snapshots, file), "base64")}`;
    const other = seen.get(image);
    if (other === undefined) seen.set(image, id);
    else same.push(`${other} = ${id}`);
  }
  // 落ちたら、見せたい状態まで進んでいない。ストーリーに play を足して、その状態にしてから撮り直す。
  expect(same).toEqual([]);
  expect(seen.size).toBeGreaterThan(0);
});

/** ストーリーを document に描く。Hook を使う render も動くように、Storybook と同じく React の描画の中で render を呼ぶ。 */
async function drawStory(meta: StoryMeta, story: Story) {
  const { component } = meta;
  if (component === undefined) throw new Error("ストーリーの meta に component がありません");
  const args = { ...meta.args, ...story.args };
  const draw = story.render ?? meta.render;
  const Drawn = () => (draw === undefined ? createElement(component, args) : draw(args, {} as never));
  const container = document.body.appendChild(document.createElement("div"));
  root = createRoot(container);
  // React の act は Octane の effect を待たないので、Octane の act で包む。
  await actOctane(() => act(async () => root?.render(createElement(Drawn))));
}

test.each(
  storyFiles.flatMap(({ path, meta, stories }) =>
    Object.entries(stories).map(([name, story]) => ({ name: `${path} の ${name}`, meta, story })),
  ),
)("ストーリーを描ける: $name", async ({ meta, story }) => {
  // effect で投げた例外は render からは出ず、console.error に出るだけのことがあるので、それも失敗にする。
  using consoleError = spyOn(console, "error");
  await drawStory(meta, story);
  expect(consoleError).not.toHaveBeenCalled();
  // 何も描かれなければ、包む所が壊れている。
  expect(document.querySelector("[class^='pw-']")).not.toBeNull();
});

test("render の中で直接 React の Hook を呼ぶストーリーも描ける", async () => {
  using consoleError = spyOn(console, "error");
  const story: Story = {
    render: function Render({ first }) {
      const [text, setText] = useState(String(first));
      useEffect(() => setText("effect の後"), []);
      return createElement("p", null, text);
    },
  };
  await drawStory({ component: () => null, args: { first: "最初" } }, story);
  expect(consoleError).not.toHaveBeenCalled();
  expect(document.body.textContent).toBe("effect の後");
});

type ToolbarItem = string | { value?: unknown };
type PreviewWithGlobals = {
  globalTypes?: Record<string, { toolbar?: { items?: ToolbarItem[] } }>;
};
const previewModule = (await import("../packages/ui/.storybook/preview")) as { default?: unknown };
const preview = previewModule.default;

function toolbarValues(previewConfig: unknown, name: string): unknown[] {
  const globalTypes = (previewConfig as PreviewWithGlobals | undefined)?.globalTypes;
  return (globalTypes?.[name]?.toolbar?.items ?? []).map((item) => (typeof item === "string" ? item : item.value));
}

function requirePreview() {
  if (preview === undefined) throw new Error("packages/ui/.storybook/preview.ts に default export がありません");
  return preview as Parameters<typeof setProjectAnnotations>[0];
}

const project = requirePreview();
const projectAnnotations = setProjectAnnotations(project);
beforeAll(projectAnnotations.beforeAll);

test("カタログの言語と配色をツールバーで切り替えられる", async () => {
  expect(toolbarValues(preview, "locale")).toEqual(["ja", "en"]);
  expect(toolbarValues(preview, "theme")).toEqual(["light", "dark", "light-high-contrast", "dark-high-contrast"]);

  const { default: meta, Japanese } = await import("../packages/ui/src/DemoBanner.stories");
  const composed = composeStory(Japanese, meta);
  await actOctane(() => composed.run({ globals: { ...composed.globals, locale: "en", theme: "dark" } }));
  expect(document.documentElement.lang).toBe("en");
  expect(document.documentElement.dataset["pwTheme"]).toBe("dark");
  expect(document.body.textContent).toContain("Demo · simulated responses");
  expect(document.body.textContent).not.toContain("デモ・模擬応答");
});

test("カタログの言語と配色は、未設定なら日本語と Light にする", async () => {
  const { default: meta, Japanese } = await import("../packages/ui/src/DemoBanner.stories");
  const composed = composeStory(Japanese, meta);
  await actOctane(() => composed.run({ globals: { ...composed.globals, locale: undefined, theme: undefined } }));
  expect(document.documentElement.lang).toBe("ja");
  expect(document.documentElement.dataset["pwTheme"]).toBe("light");
});

test("カタログの言語と配色は、不正な値なら日本語と Light に戻す", async () => {
  const { default: meta, Japanese } = await import("../packages/ui/src/DemoBanner.stories");
  const composed = composeStory(Japanese, meta);
  await actOctane(() => composed.run({ globals: { ...composed.globals, locale: "xx", theme: "unknown" } }));
  expect(document.documentElement.lang).toBe("ja");
  expect(document.documentElement.dataset["pwTheme"]).toBe("light");
});

/** Storybook では Octane 部品を display: contents の host に入れる。host は React との橋だけなので、axe には本番の DOM に近い複製を見せる。 */
function productionLikeDom() {
  const originals = [...document.body.children];
  const detach = document.createDocumentFragment();
  for (const child of originals) detach.appendChild(child);
  const copy = document.createElement("div");
  for (const child of originals) copy.appendChild(child.cloneNode(true));
  for (;;) {
    const host = copy.querySelector("[data-octane-compat]");
    if (host === null) break;
    host.replaceWith(...host.childNodes);
  }
  document.body.appendChild(copy);
  return { copy, restore: () => document.body.appendChild(detach) };
}

async function runAxeOnProductionLikeDom() {
  const { copy, restore } = productionLikeDom();
  try {
    return await axe.run(document, { rules: { "page-has-heading-one": { enabled: false } } });
  } finally {
    copy.remove();
    restore();
  }
}

test("axe はページ単位のルールでも落ちる", async () => {
  document.title = "カタログ";
  document.documentElement.lang = "ja";
  const outside = document.body.appendChild(document.createElement("p"));
  outside.textContent = "landmark の外の本文";
  const results = await runAxeOnProductionLikeDom();
  expect(results.violations.map(({ id }) => id)).toContain("region");
});

const catalogStories = storyFiles.flatMap(({ path, meta, stories }) =>
  Object.entries(stories).map(([exportName, story]) => ({
    name: `${path} の ${exportName}`,
    meta,
    story,
  })),
);

test.each(catalogStories)("ストーリーを English でも進められる: $name", async ({ meta, story }) => {
  const composed = composeStory(story as never, meta as never);
  await actOctane(() => composed.run({ globals: { ...composed.globals, locale: "en" } }));
  expect(document.documentElement.lang).toBe("en");
});

test.each(catalogStories)("ストーリーの axe 違反がない: $name", async ({ name, meta, story }) => {
  const composed = composeStory(story as never, meta as never);
  await actOctane(() => composed.run());
  document.title = name;
  const results = await runAxeOnProductionLikeDom();
  const violations = withoutAxeExceptions(results.violations, name);
  expect(
    violations.map(
      ({ id, impact, nodes }) =>
        `${id}${impact === undefined ? "" : ` (${impact})`}: ${nodes.map((node) => node.target.join(" ")).join(", ")}`,
    ),
  ).toEqual([]);
});

const exampleAxeException: AxeException = {
  story: "DemoBanner.stories.tsx の Japanese",
  rule: "region",
  reason: "試験用の理由",
};
const axeViolation = (id: string) => ({ id });

test("例外の story と rule が一致した違反だけが除外され、一致しない違反は残る", () => {
  const matching = axeViolation("region");
  const anotherRule = axeViolation("button-name");

  expect(withoutAxeExceptions([matching, anotherRule], exampleAxeException.story, [exampleAxeException])).toEqual([
    anotherRule,
  ]);
  expect(withoutAxeExceptions([matching], "別の story", [exampleAxeException])).toEqual([matching]);
});

test("例外の形式検査は story・rule・reason の有無だけを確かめ、例外の件数は扱わない", () => {
  expect(incompleteAxeExceptions([exampleAxeException])).toEqual([]);

  const incomplete: AxeException[] = [
    { ...exampleAxeException, story: " " },
    { ...exampleAxeException, rule: "" },
    { ...exampleAxeException, reason: "" },
  ];
  expect(incompleteAxeExceptions(incomplete)).toEqual(incomplete);
});

test("axe の例外は 1 か所の一覧で理由付きにする", () => {
  expect(incompleteAxeExceptions(axeExceptions)).toEqual([]);
});
