import { afterEach, expect, test } from "bun:test";
import { cleanup, fireEvent, render, screen } from "@octanejs/testing-library";
import { MessageBody, type MessageBlock } from "./MessageBody";

afterEach(cleanup);

let opened: unknown[];
let copied: string[];

function html(content: readonly MessageBlock[]) {
  opened = [];
  copied = [];
  const onOpenLink = (link: unknown) => void opened.push(link);
  const onCopy = (text: string) => void copied.push(text);
  render(MessageBody, { props: { locale: "ja", content, onOpenLink, onCopy } });
  return document.querySelector(".pw-message-body");
}

test("本文の文字を HTML として読まず、見出しの要素も作らない", () => {
  const body = html([
    { kind: "heading", children: [{ kind: "text", text: "<h1>題</h1>" }] },
    { kind: "code", text: "<img src=x>" },
    { kind: "text", text: "<script>alert(1)</script>" },
  ]);
  expect(body?.textContent).toBe("<h1>題</h1><img src=x>コードをコピー<script>alert(1)</script>");
  expect(body?.querySelector("h1, h2, h3, h4, h5, h6, img, script")).toBeNull();
});

test("リンクは、添えたホストと開く先の URL を見せる", () => {
  const link = (label: string, host: string | null) =>
    ({ kind: "link", href: "https://example.com/a", host, children: [{ kind: "text", text: label }] }) as const;
  const body = html([
    { kind: "paragraph", children: [link("資料", "example.com"), link("https://example.com/a", null)] },
  ]);
  expect(body?.textContent).toBe("資料（example.com）https://example.com/a");
  expect(body?.querySelectorAll('[title="https://example.com/a"]')).toHaveLength(2);
});

test("番号付きリストは、書かれた番号から始める", () => {
  const body = html([{ kind: "list", start: 3, items: [[{ kind: "text", text: "三" }]] }]);
  expect(body?.querySelector("ol")?.getAttribute("start")).toBe("3");
});

test("リンクは画面を移さずに押したことだけを伝え、ダブルクリックでも 1 回にする", () => {
  html([
    {
      kind: "paragraph",
      children: [
        { kind: "link", href: "https://example.com/a", host: null, children: [{ kind: "text", text: "資料" }] },
      ],
    },
  ]);
  const link = screen.getByRole("link", { name: "資料" });
  expect(fireEvent.click(link, { detail: 1 })).toBe(false);
  expect(fireEvent.click(link, { detail: 2 })).toBe(false);
  expect(opened).toEqual([{ href: "https://example.com/a", host: "example.com" }]);
});

test("コードのコピーは、その囲みの中身だけを渡す", () => {
  html([
    { kind: "text", text: "前" },
    { kind: "code", text: "a\n  b" },
  ]);
  fireEvent.click(screen.getByRole("button", { name: "コードをコピー" }));
  expect(copied).toEqual(["a\n  b"]);
});

test("囲みの記号と同じ行に書いた文は、見せるがコードのコピーには入れない", () => {
  const body = html([{ kind: "code", info: "js:app.js", text: "a\n  b" }]);
  expect(body?.querySelector("pre")?.textContent).toBe("js:app.js\na\n  b");
  fireEvent.click(screen.getByRole("button", { name: "コードをコピー" }));
  expect(copied).toEqual(["a\n  b"]);
});
