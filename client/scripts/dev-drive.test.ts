import { afterEach, describe, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { drive } from "./dev-drive";

interface Call {
  method: string;
  params: Record<string, unknown>;
  sessionId?: string;
}

const PAGE = { targetId: "page", type: "page", url: "http://localhost:5173/" };
const axNode = (role: string, name: string, backendDOMNodeId: number, disabled = false) => ({
  ignored: false,
  role: { value: role },
  name: { value: name },
  backendDOMNodeId,
  properties: disabled ? [{ name: "disabled", value: { value: true } }] : [],
});

const cleanups: (() => void)[] = [];
afterEach(() => {
  for (const cleanup of cleanups.splice(0)) cleanup();
});

/** 開発版の代わりに、CDP の命令を記録して決まった応答を返す。 */
function fakeApp(overrides: Record<string, unknown> = {}) {
  const calls: Call[] = [];
  const connections: string[] = [];
  const results: Record<string, unknown> = {
    "Target.getTargets": { targetInfos: [PAGE, { targetId: "tools", type: "page", url: "devtools://devtools/x" }] },
    "Target.attachToTarget": { sessionId: "s1" },
    "Runtime.evaluate": { result: { value: "#案件B\nこんにちは" } },
    "Page.captureScreenshot": { data: Buffer.from("png の中身").toString("base64") },
    "Accessibility.getFullAXTree": {
      nodes: [
        axNode("button", "送信", 1),
        axNode("button", "削除", 2, true),
        axNode("button", "開く", 3),
        axNode("button", "開く", 4),
        axNode("textbox", "メッセージ", 5),
      ],
    },
    "DOM.getContentQuads": { quads: [[10, 20, 30, 20, 30, 40, 10, 40]] },
    "DOM.resolveNode": { object: { objectId: "o1" } },
    "Runtime.callFunctionOn": { result: { value: true } },
    ...overrides,
  };
  const server = Bun.serve({
    hostname: "127.0.0.1",
    port: 0,
    fetch(request, self) {
      const { pathname } = new URL(request.url);
      connections.push(pathname);
      // 知らないパスは WebSocket に切り替えない。つなぐ側には接続の失敗に見える。
      if (pathname === "/devtools/browser/id") self.upgrade(request);
      return undefined;
    },
    websocket: {
      message(socket, data) {
        const { id, ...call } = JSON.parse(String(data)) as Call & { id: number };
        calls.push(call);
        const result = results[call.method] ?? {};
        socket.send(
          JSON.stringify(result instanceof Error ? { id, error: { message: result.message } } : { id, result }),
        );
      },
    },
  });
  const dir = mkdtempSync(join(tmpdir(), "pelway-dev-drive-"));
  cleanups.push(() => {
    void server.stop(true);
    rmSync(dir, { recursive: true, force: true });
  });
  const announce = (path: string) => writeFileSync(join(dir, "DevToolsActivePort"), `${server.port}\n${path}`);
  announce("/devtools/browser/id");
  const input = () => calls.filter(({ method }) => method.startsWith("Input."));
  return { dir, calls, connections, input, announce };
}

describe("読み取り", () => {
  test("text は、開発者ツールではなくアプリの窓の文言を返す", async () => {
    const app = fakeApp();
    expect(await drive(["text"], app.dir)).toBe("#案件B\nこんにちは");
    expect(app.calls.find(({ method }) => method === "Target.attachToTarget")?.params["targetId"]).toBe("page");
    expect(app.calls.find(({ method }) => method === "Runtime.evaluate")?.sessionId).toBe("s1");
  });

  test("screenshot は指定の場所に PNG を保存する", async () => {
    const app = fakeApp();
    const file = join(app.dir, "shot.png");
    expect(await drive(["screenshot", file], app.dir)).toContain(file);
    expect(readFileSync(file, "utf8")).toBe("png の中身");
    expect(app.calls.find(({ method }) => method === "Page.captureScreenshot")?.params["format"]).toBe("png");
  });

  test("撮影に失敗したら、エラーにしてファイルを作らない", async () => {
    const app = fakeApp({ "Page.captureScreenshot": new Error("撮れない") });
    const file = join(app.dir, "shot.png");
    await expect(drive(["screenshot", file], app.dir)).rejects.toThrow("撮れない");
    expect(existsSync(file)).toBe(false);
  });
});

describe("状態を変える操作", () => {
  const click = ["click", "--role", "button", "--name", "送信"];
  const type = ["type", "--role", "textbox", "--name", "メッセージ", "--text", "やあ"];

  test("--write が無ければ、アプリにつながずに断る", async () => {
    const app = fakeApp();
    for (const args of [click, type]) await expect(drive(args, app.dir)).rejects.toThrow("--write");
    expect(app.connections).toEqual([]);
  });

  test("click は、役割と名前が合う要素の中央を押す", async () => {
    const app = fakeApp();
    await drive([...click, "--write"], app.dir);
    expect(app.input().map(({ params }) => [params["type"], params["x"], params["y"]])).toEqual([
      ["mouseMoved", 20, 30],
      ["mousePressed", 20, 30],
      ["mouseReleased", 20, 30],
    ]);
  });

  test("type は、要素にフォーカスして文字を入れる", async () => {
    const app = fakeApp();
    await drive([...type, "--write"], app.dir);
    expect(app.calls.find(({ method }) => method === "DOM.focus")?.params).toEqual({ backendNodeId: 5 });
    expect(app.input()).toEqual([{ method: "Input.insertText", params: { text: "やあ" }, sessionId: "s1" }]);
  });

  test("要素が無い・2 つ以上ある・無効・ほかの要素に隠れているときは、操作せずに失敗する", async () => {
    const cases: [string, Record<string, unknown>, string][] = [
      ["無い名前", {}, "送信"],
      ["開く", {}, "2 個"],
      ["削除", {}, "無効"],
      ["送信", { "Runtime.callFunctionOn": { result: { value: false } } }, "隠れて"],
      ["送信", { "DOM.getContentQuads": { quads: [] } }, "表示されて"],
    ];
    for (const [name, overrides, message] of cases) {
      const app = fakeApp(overrides);
      const result = drive(["click", "--role", "button", "--name", name, "--write"], app.dir);
      await expect(result).rejects.toThrow(message);
      expect(app.input()).toEqual([]);
    }
  });
});

describe("接続先", () => {
  test("デバッグポートの記録が無いか、前の起動の残りなら、起動のしかたを示して失敗する", async () => {
    const app = fakeApp();
    app.announce("/devtools/browser/old");
    await expect(drive(["text"], app.dir)).rejects.toThrow("PELWAY_CLIENT_DEBUG=1");
    rmSync(join(app.dir, "DevToolsActivePort"));
    await expect(drive(["text"], app.dir)).rejects.toThrow("PELWAY_CLIENT_DEBUG=1");
  });

  test("知らないコマンドと足りない引数は、使い方を示して失敗する", async () => {
    const app = fakeApp();
    for (const args of [
      [],
      ["reload"],
      ["screenshot"],
      ["click", "--write"],
      ["type", "--role", "textbox", "--name", "x", "--write"],
    ])
      await expect(drive(args, app.dir)).rejects.toThrow("使い方");
    expect(app.connections).toEqual([]);
  });
});
