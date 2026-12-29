import { expect, test } from "bun:test";
import { join } from "node:path";

/** source を client/ の filename にあるものとして lint し、終了コードと、依存の向きの規則が拒んだ件数を返す。 */
function lint(filename: string, source: string) {
  const command = ["node", "scripts/canary-bun.ts", "lint", "--format=unix", "--stdin"];
  const result = Bun.spawnSync([...command, `--stdin-filename=${filename}`], {
    cwd: join(import.meta.dir, ".."),
    stdin: Buffer.from(source),
  });
  return { exitCode: result.exitCode, rejected: result.stdout.toString().match(/no-restricted-syntax/g)?.length ?? 0 };
}

// apps/desktop/src の main・preload・renderer から、カタログだけが使うストーリー用モジュールを相対パスで読む行。
const storyModules = [
  'import "../../../../packages/ui/src/story";',
  'export { asReact } from "../../../../packages/ui/src/story.tsx";',
  'export * from "../../../../packages/ui/src/story-fixtures";',
  'export { Primary } from "../../../../packages/ui/src/Button.stories.tsx";',
  'export const story = () => import("../../../../packages/ui/src/story");',
  "export const fixtures = () => import(`../../../../packages/ui/src/story-fixtures`);",
];
const bundledProcessForbidden = [
  ...storyModules,
  "export const react = () => import(`react`);",
  "export const client = () => import(`react-dom/client`);",
  "export const required = require(`octane/react`);",
];

// 1 行に 1 つずつ違反を書く。行ごとに拒まれることを確かめるため、件数は行数と一致させる。
const forbidden: Record<string, string[]> = {
  "packages/ui/src/probe.ts": [
    'import "electron";',
    'import "@pelway/core";',
    'import "@pelway/desktop";',
    'export * from "@octanejs/electron";',
    'export { createBridge } from "../../../apps/desktop/src/preload/bridge";',
    'export const main = () => import("./../../../apps/desktop/src/main/index");',
    "export const electron = () => import(`electron`);",
    'export const required = require("electron");',
    'export type App = import("electron").App;',
    'export { fn } from "storybook/test";',
    'export { useState } from "react";',
    'export { OctaneCompat } from "octane/react";',
    'export { asReact } from "./story";',
    'export { APPROVAL_ITEM } from "./story-fixtures";',
    'export { Primary } from "./Button.stories";',
    'export { asReact as withExtension } from "./story.tsx";',
    'export { TODAY } from "./story-fixtures.ts";',
    'export { Danger } from "./features/Button.stories.tsx";',
    "export const bridge = window.__OCTANE_ELECTRON__;",
    'export const byKey = globalThis["__OCTANE_ELECTRON__"];',
    "export const { __OCTANE_ELECTRON__: destructured } = globalThis;",
  ],
  "packages/core/src/probe.ts": [
    'import "electron";',
    'import "@pelway/ui";',
    'import "@pelway/tokens/generate";',
    'import type { Locale } from "@pelway/i18n";',
    'import "@pelway/desktop";',
    'export * from "../../ui/src/index";',
    'export { createBridge } from "./../../../apps/desktop/src/preload/bridge";',
    'export const ui = () => import("@pelway/ui");',
    "export const electron = () => import(`electron`);",
    'export const required = require("electron");',
    'export type App = import("electron").App;',
  ],
  "apps/desktop/src/main/probe.ts": [
    'export { useState } from "react";',
    'export const dom = () => import("react-dom/client");',
    'export { OctaneCompat } from "octane/react";',
    ...bundledProcessForbidden,
  ],
  "apps/desktop/src/preload/probe.ts": ['import "react";', ...bundledProcessForbidden],
  "apps/desktop/src/renderer/probe.tsx": [
    'export { useState } from "react";',
    'export { OctaneCompat } from "octane/react";',
    'import "../main";',
    'import "../preload";',
    'import type { Bridge } from "../preload/bridge";',
    'export * from "../main/index.ts";',
    'export { security } from "./../main/security";',
    'export const main = () => import("../../src/main/index");',
    "export const preload = () => import(`../preload/bridge`);",
    'export const required = require("../main/security");',
    'export type Security = import("../main/security").Security;',
    'import "@pelway/desktop/src/main/index";',
    'import "@pelway/tokens";',
    'import "electron";',
    'import "../../../../packages/tokens/src/index";',
    ...storyModules,
  ],
  "apps/desktop/src/renderer/features/probe.ts": [
    'import "../../main/security";',
    'import "../../preload/bridge";',
    'export { tokens } from "../../../../../packages/tokens/src/index";',
  ],
  "packages/ui/src/probe.test.tsx": [
    'import "electron";',
    'import "@pelway/core";',
    'import "@pelway/desktop";',
    'import "../../../apps/desktop/src/preload/bridge";',
    'export const main = () => import("../../../apps/desktop/src/main/index");',
  ],
  "packages/ui/src/features/probe.stories.tsx": [
    'import "electron";',
    'import "bun:test";',
    'import "@pelway/core";',
    'import "../../../../apps/desktop/src/preload/bridge";',
    'import "../../story/../../../core/src/index";',
    "export const bridge = window.__OCTANE_ELECTRON__;",
  ],
  "packages/core/src/probe.test.ts": [
    'import "electron";',
    'import "@pelway/ui";',
    'import "@pelway/tokens";',
    'import "../../../test/../packages/ui/src/index";',
    'export const i18n = () => import("@pelway/i18n");',
  ],
  "apps/desktop/src/renderer/probe.test.tsx": [
    'import "../main";',
    'import "../preload";',
    'import "electron";',
    'export type Bridge = import("../preload/bridge").Bridge;',
    'import "../../../../packages/tokens/src/index";',
    'export { tokens } from "../../../../test/../packages/tokens/src/index";',
    'export { tokens } from "../../../../../packages/tokens/src/index";',
    ...storyModules,
  ],
};

const userErrorsForbidden = [
  'import "electron";',
  'import "@pelway/ui";',
  'export * from "../../core/src/index";',
  'export const desktop = () => import("@pelway/desktop");',
];
forbidden["packages/user-errors/src/probe.ts"] = [...userErrorsForbidden, 'import "@pelway/core";'];
forbidden["packages/user-errors/src/probe.test.ts"] = userErrorsForbidden;

const allowed: Record<string, string[]> = {
  "apps/desktop/src/main/probe.ts": [
    'export { app } from "electron";',
    'export { CHANNELS } from "@pelway/contracts";',
    'export { history } from "./history";',
    "export const view = () => import(`./story-view`);",
  ],
  "packages/ui/src/features/probe.stories.tsx": [
    'export { fn } from "storybook/test";',
    'export { useState } from "react";',
    'export { asReact } from "../../story";',
    'export { APPROVAL_ITEM } from "../../story-fixtures";',
    'export { Button } from "./Button";',
  ],
  "packages/ui/src/probe.ts": [
    'export * from "octane";',
    'export { message } from "@pelway/i18n";',
    'export const list = () => import("./List");',
    'export { history } from "./history.ts";',
  ],
  "packages/core/src/probe.ts": [
    'export type { FetchLike } from "@pelway/contracts";',
    'export * from "./approval";',
    'export const live = () => import("./live");',
  ],
  "apps/desktop/src/renderer/features/probe.ts": [
    'export { useInvokeState } from "@octanejs/electron";',
    'export { createRoot } from "octane";',
    'export type { FetchLike } from "@pelway/contracts";',
    'export { LiveSession } from "@pelway/core";',
    'export { toUserError } from "@pelway/user-errors";',
    'export { message } from "@pelway/i18n";',
    'export { ChannelView } from "@pelway/ui";',
    'export { useLiveSession } from "../useLiveSession";',
    'export * from "./main-view";',
    'export { view } from "../story-view";',
  ],
  "packages/user-errors/src/probe.ts": [
    'export type { UserError } from "@pelway/contracts";',
    'export { message } from "@pelway/i18n";',
    'export * from "./classify";',
  ],
  "packages/user-errors/src/probe.test.ts": [
    'export { expect } from "bun:test";',
    'export { LiveError } from "@pelway/core";',
  ],
  "packages/core/src/probe.test.ts": [
    'export { expect } from "bun:test";',
    'export { startFakePelwayServer } from "../../../test/fake-pelway-server";',
  ],
  "apps/desktop/src/renderer/probe.test.tsx": [
    'export { expect } from "bun:test";',
    'export { installElectronBridge } from "@octanejs/electron";',
    'export { startFakePelwayServer } from "../../../../test/fake-pelway-server";',
    'export { useLiveSession } from "../useLiveSession";',
  ],
  "apps/desktop/src/renderer/features/probe.test.tsx": [
    'export { useLiveSession } from "../useLiveSession";',
    'export { startFakePelwayServer } from "../../../../../test/fake-pelway-server";',
  ],
};

test.each(Object.entries(forbidden))("lint は %s から向きに反する依存を動的 import も含めて拒む", (filename, lines) => {
  expect(lint(filename, lines.join("\n"))).toEqual({ exitCode: 1, rejected: lines.length });
});

test.each(Object.entries(allowed))("lint は %s から決めた向きの依存を通す", (filename, lines) => {
  expect(lint(filename, lines.join("\n"))).toEqual({ exitCode: 0, rejected: 0 });
});
