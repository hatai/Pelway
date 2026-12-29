import { afterEach, expect, test } from "bun:test";
import { cleanup, render } from "@octanejs/testing-library";
import { MessageBody, type MessageBlock } from "./MessageBody";

afterEach(cleanup);

function html(content: readonly MessageBlock[]) {
  render(MessageBody, { props: { locale: "ja", content } });
  return document.querySelector(".pw-message-body");
}

test("本文の文字を HTML として読まず、見出しの要素も作らない", () => {
  const body = html([
    { kind: "heading", children: [{ kind: "text", text: "<h1>題</h1>" }] },
    { kind: "code", text: "<img src=x>" },
    { kind: "text", text: "<script>alert(1)</script>" },
  ]);
  expect(body?.textContent).toBe("<h1>題</h1><img src=x><script>alert(1)</script>");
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
