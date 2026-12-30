// ビルドしたカタログ（out/storybook）の全ストーリーを撮り、コミットした基準の画像と比べる。
import { once } from "node:events";
import { readdirSync, readFileSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { dirname, extname, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { test as base, expect } from "e2e";
import type config from "../e2e.config";

const CATALOG = resolve(import.meta.dirname, "../../../out/storybook");
const SNAPSHOTS = `${import.meta.filename}-snapshots`;

/** デザインのトークンが指す書体。機械に入っている書体で画像が変わらないように、固定した版を配る。 */
const FONTS: Readonly<Record<string, string>> = {
  geist: import.meta.resolve("@fontsource-variable/geist/index.css"),
  "geist-mono": import.meta.resolve("@fontsource-variable/geist-mono/index.css"),
  "noto-emoji": import.meta.resolve("@fontsource-variable/noto-emoji/index.css"),
  "noto-sans-jp": import.meta.resolve("@fontsource-variable/noto-sans-jp/index.css"),
};
const FONT_LINKS = Object.keys(FONTS)
  .map((name) => `<link rel="stylesheet" href="/vrt-fonts/${name}/index.css">`)
  .join("");

const CONTENT_TYPES: Readonly<Record<string, string>> = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json",
  ".svg": "image/svg+xml",
  ".woff2": "font/woff2",
};

async function readAsset(pathname: string) {
  const [, name = "", rest = ""] = /^\/vrt-fonts\/([^/]+)\/(.+)$/.exec(pathname) ?? [];
  const font = Object.hasOwn(FONTS, name) ? FONTS[name] : undefined;
  const root = font === undefined ? CATALOG : dirname(fileURLToPath(font));
  const file = resolve(root, font === undefined ? `.${pathname}` : rest);
  if (!file.startsWith(root + sep)) return null;
  const body = await readFile(file).catch(() => null);
  if (body === null) return null;
  if (font !== undefined && file.endsWith(".css")) {
    // 配布元の書体の名前（"Geist Variable" など）を、トークンが指す名前にそろえる。
    // 絵文字は Noto Sans JP の一部として出す。太さの範囲までそろえないと、ブラウザが 1 つの書体にまとめない。
    const css = body.toString().replaceAll(" Variable'", "'");
    return {
      file,
      body: css.replaceAll("'Noto Emoji'", "'Noto Sans JP'").replaceAll("font-weight: 300 700", "font-weight: 100 900"),
    };
  }
  if (pathname === "/iframe.html") return { file, body: body.toString().replace("</head>", `${FONT_LINKS}</head>`) };
  return { file, body };
}

const test = base.extend<{ catalog: string }, {}, typeof config>({
  catalog: async ({}, use) => {
    const server = createServer(async (request, response) => {
      const asset = await readAsset(new URL(request.url ?? "/", "http://127.0.0.1").pathname);
      if (asset === null) response.writeHead(404).end();
      else {
        const type = CONTENT_TYPES[extname(asset.file)] ?? "application/octet-stream";
        response.writeHead(200, { "content-type": type }).end(asset.body);
      }
    });
    server.listen(0, "127.0.0.1");
    await once(server, "listening");
    try {
      await use(`http://127.0.0.1:${(server.address() as AddressInfo).port}`);
    } finally {
      server.close();
      server.closeAllConnections();
    }
  },
});

const { entries } = JSON.parse(readFileSync(resolve(CATALOG, "index.json"), "utf8")) as {
  entries: Record<string, { id: string; type: string }>;
};
const stories = Object.values(entries).filter(({ type }) => type === "story");

type EnglishTarget = { storyId: string; args?: string };
/** toolbar の English で撮る状態。基準の画像の名前をキーにし、写すストーリーと必要な args の上書きを値に持つ。 */
const ENGLISH_TARGETS: Readonly<Record<string, EnglishTarget>> = {
  "demobanner--english": { storyId: "demobanner--japanese" },
  "demobanner--script-mode-english": { storyId: "demobanner--script-mode" },
  "features-conversation-infopanel--english": {
    storyId: "features-conversation-infopanel--default",
    args: "aiStatuses[0].memberId:agent;aiStatuses[0].working:1;aiStatuses[0].waiting:1",
  },
  "features-decision-decisioncard--waiting-english": { storyId: "features-decision-decisioncard--waiting" },
  "features-decision-decisionmark--english": { storyId: "features-decision-decisionmark--default" },
  "features-handover-handovercard--assignee-english": { storyId: "features-handover-handovercard--assignee" },
};

type Capture = { name: string; storyId: string; globals?: string; args?: string };
const captures: Capture[] = [
  ...stories.map(({ id }) => ({ name: id, storyId: id })),
  ...Object.entries(ENGLISH_TARGETS).map(([name, { storyId, args }]) => ({
    name,
    storyId,
    globals: "locale:en",
    args,
  })),
];

test("英語の基準名はストーリーと重なっていない", () => {
  const ids = new Set(stories.map(({ id }) => id));
  // 重なると同じ名前の基準画像を 2 つの状態で比べる。言語だけが違うストーリーは足さず、ENGLISH_TARGETS に写す。
  expect(Object.keys(ENGLISH_TARGETS).filter((name) => ids.has(name))).toEqual([]);
});

for (const capture of captures) {
  test(capture.name, async ({ app, browser, catalog, screen }) => {
    const query = new URLSearchParams({ viewMode: "story", id: capture.storyId });
    if (capture.globals !== undefined) query.set("globals", capture.globals);
    if (capture.args !== undefined) query.set("args", capture.args);
    await app.open(`${catalog}/iframe.html?${query}`);
    await expect
      .poll(() =>
        browser.evaluate(async () => {
          // 描き終え、play の操作も済むのを待つ。play が失敗しても storyFinished は "success" になるので、別に見る。
          const channel = Reflect.get(window, "__STORYBOOK_ADDONS_CHANNEL__") as
            { last(event: string): [{ status?: string; message?: string }] | undefined } | undefined;
          const playError = channel?.last("playFunctionThrewException")?.[0].message;
          const status = playError ?? channel?.last("storyFinished")?.[0].status ?? "pending";
          // 文字の部分ごとに分かれた書体が、使う分だけ届くのを待つ。
          await document.fonts.ready;
          return document.querySelector("[class^='pw-']") === null ? "empty" : status;
        }),
      )
      .toBe("success");
    // 既定の許容では、薄い色の変更を見逃すので 0 にする。それでも、道具が文字や角の縁のぼかしとみなした違いは数えられず、
    // 角の丸みの 1px の違いなどは見逃すことがある。
    await expect(screen).toHaveScreenshot(`${capture.name}.png`, { threshold: 0 });
  });
}

test("配る書体は、トークンが指す名前と、そろった太さの範囲で出る", async () => {
  const faces = new Set<string>();
  for (const name of Object.keys(FONTS)) {
    const css = String((await readAsset(`/vrt-fonts/${name}/index.css`))?.body);
    for (const face of css.matchAll(/font-family: (.+);[^}]*font-weight: (.+);/g)) faces.add(`${face[1]} ${face[2]}`);
  }
  // 落ちたら、書体の配布元の書き方が変わっている。readAsset の置き換えを合わせる。
  expect([...faces].sort()).toEqual(["'Geist Mono' 100 900", "'Geist' 100 900", "'Noto Sans JP' 100 900"]);
});

test("ストーリーの無い基準の画像が残っていない", () => {
  const known = new Set(captures.map(({ name }) => `${name}-chromium-linux.png`));
  // 落ちたら、ストーリーを消したか名前を変えた分の画像を消す。English の対象から外れた画像も消す。
  expect(readdirSync(SNAPSHOTS).filter((name) => !known.has(name))).toEqual([]);
});
