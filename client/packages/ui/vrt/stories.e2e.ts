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
  const font = FONTS[name];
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

for (const { id } of stories) {
  test(id, async ({ app, browser, catalog, screen }) => {
    await app.open(`${catalog}/iframe.html?viewMode=story&id=${id}`);
    await expect
      .poll(() =>
        browser.evaluate(async () => {
          // 文字の部分ごとに分かれた書体が、使う分だけ届くのを待つ。
          await document.fonts.ready;
          return document.body.classList.contains("sb-show-main") && document.querySelector("[class^='pw-']") !== null;
        }),
      )
      .toBe(true);
    // 既定の許容では、薄い色の変更を見逃す。1 画素でも違えば落とす。
    await expect(screen).toHaveScreenshot(`${id}.png`, { threshold: 0 });
  });
}

test("ストーリーの無い基準の画像が残っていない", () => {
  const known = new Set(stories.map(({ id }) => `${id}-chromium-linux.png`));
  // 落ちたら、ストーリーを消したか名前を変えた分の画像を消す。
  expect(readdirSync(SNAPSHOTS).filter((name) => !known.has(name))).toEqual([]);
});
