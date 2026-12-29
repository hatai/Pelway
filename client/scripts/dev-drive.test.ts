import { afterEach, describe, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { drive } from "./dev-drive";
import { symlinkTest } from "../test/platform";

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

/** 試験の前に読む happy-dom のうち、ここで使う分の型。scripts の型検査には DOM の型が入らない。 */
interface TextArea {
  value: string;
  readOnly: boolean;
  selectionStart: number;
  selectionEnd: number;
  focus(): void;
  select(): void;
  remove(): void;
  setRangeText(text: string, start: number, end: number): void;
}
const page = (
  globalThis as unknown as {
    document: { body: { append(field: TextArea): void }; createElement(tag: "textarea"): TextArea };
  }
).document;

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
        const planned = results[call.method] ?? {};
        const result = typeof planned === "function" ? planned(call.params) : planned;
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

  symlinkTest("screenshot は、既存のファイルにもシンボリックリンクの先にも書かずに失敗する", async () => {
    const app = fakeApp();
    const existing = join(app.dir, "existing.png");
    const link = join(app.dir, "link.png");
    writeFileSync(existing, "元の中身");
    symlinkSync(existing, link);
    for (const file of [existing, link]) await expect(drive(["screenshot", file], app.dir)).rejects.toThrow("EEXIST");
    expect(readFileSync(existing, "utf8")).toBe("元の中身");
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

  /** 渡された関数を、画面の代わりに happy-dom の欄で動かす。 */
  function fakeField(field: TextArea) {
    page.body.append(field);
    cleanups.push(() => field.remove());
    return fakeApp({
      "DOM.focus": () => (field.focus(), {}),
      "Runtime.callFunctionOn": ({ functionDeclaration }: { functionDeclaration: string }) => ({
        result: { value: (new Function(`return (${functionDeclaration})`)() as () => unknown).call(field) },
      }),
      "Input.insertText": ({ text }: { text: string }) => (
        field.setRangeText(text, field.selectionStart, field.selectionEnd),
        {}
      ),
    });
  }

  test("type は、選択中の下書きも消さずに末尾へ文字を足す", async () => {
    const field = page.createElement("textarea");
    field.value = "下書き";
    const app = fakeField(field);
    field.select();
    await drive([...type, "--write"], app.dir);
    expect(app.calls.find(({ method }) => method === "DOM.focus")?.params).toEqual({ backendNodeId: 5 });
    expect(field.value).toBe("下書きやあ");
  });

  test("type は、読み取り専用の欄では入力せずに失敗する", async () => {
    const field = page.createElement("textarea");
    field.readOnly = true;
    const app = fakeField(field);
    await expect(drive([...type, "--write"], app.dir)).rejects.toThrow("いま文字を入れられません");
    expect(app.input()).toEqual([]);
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

  test("接続を受けるだけで応答しない相手には、期限で失敗する", async () => {
    let received = "";
    const silent = Bun.listen({
      hostname: "127.0.0.1",
      port: 0,
      socket: { data: (_socket, data) => void (received += data.toString()) },
    });
    cleanups.push(() => silent.stop(true));
    const { dir } = fakeApp();
    writeFileSync(join(dir, "DevToolsActivePort"), `${silent.port}\n/devtools/browser/id`);
    const started = performance.now();
    await expect(drive(["text"], dir)).rejects.toThrow("開発版が応答していません");
    expect(performance.now() - started).toBeGreaterThan(9_000);
    expect(received).toContain("GET /devtools/browser/id");
  }, 15_000);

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
