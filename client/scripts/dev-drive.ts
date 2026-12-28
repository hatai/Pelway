// この worktree で動いている開発版の画面を、デバッグポート（CDP）から読み、撮り、操作する。
import { readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";
import { devUserDataDir } from "./dev-instance";

const USAGE = `使い方:
  dev-drive.ts text                                                       画面の文言を出す
  dev-drive.ts screenshot <保存先.png>                                    窓の中を撮る
  dev-drive.ts click --role <役割> --name <名前> --write                  要素を押す
  dev-drive.ts type --role <役割> --name <名前> --text <文字> --write     要素に文字を入れる`;
const HOW_TO_START = "PELWAY_CLIENT_DEBUG=1 mise run client:dev で起動した開発版が、この worktree に要ります";
const TIMEOUT_MS = 10_000;

type Send = <T>(method: string, params?: Record<string, unknown>) => Promise<T>;

type Command =
  | { kind: "text" }
  | { kind: "screenshot"; file: string }
  | { kind: "click"; role: string; name: string }
  | { kind: "type"; role: string; name: string; text: string };

function parseCommand(args: string[]): Command {
  const { positionals, values } = parseArgs({
    args,
    allowPositionals: true,
    options: {
      role: { type: "string" },
      name: { type: "string" },
      text: { type: "string" },
      write: { type: "boolean", default: false },
    },
  });
  const [kind, file, ...rest] = positionals;
  const { role, name, text, write } = values;
  if (kind === "text" && file === undefined) return { kind };
  if (kind === "screenshot" && file !== undefined && rest.length === 0) return { kind, file };
  if ((kind === "click" || kind === "type") && file === undefined && role !== undefined && name !== undefined) {
    if (kind === "type" && text === undefined) throw new Error(USAGE);
    if (!write) throw new Error(`${kind} はアプリの状態を変えるので、--write を付けたときだけ行います`);
    return kind === "click" ? { kind, role, name } : { kind, role, name, text: text ?? "" };
  }
  throw new Error(USAGE);
}

/**
 * Chromium が書いた記録からつなぎ先を読む。パスには起動ごとの ID が入るので、前の起動の残りを読んで、
 * 同じポートを使うほかのプログラムにつながることは無い。
 */
function browserEndpoint(userDataDir: string): string {
  let record: string;
  try {
    record = readFileSync(join(userDataDir, "DevToolsActivePort"), "utf8");
  } catch {
    throw new Error(`デバッグポートの記録がありません。${HOW_TO_START}`);
  }
  const [port, path] = record.split("\n");
  return `ws://127.0.0.1:${port}${path}`;
}

async function connect(endpoint: string): Promise<{ send: Send; attach(sessionId: string): Send; close(): void }> {
  const socket = new WebSocket(endpoint);
  const pending = new Map<number, { resolve(value: unknown): void; reject(error: Error): void }>();
  let lastId = 0;
  const failAll = (reason: string) => {
    for (const { reject } of pending.values()) reject(new Error(reason));
    pending.clear();
  };
  socket.addEventListener("message", ({ data }) => {
    const { id, result, error } = JSON.parse(String(data)) as {
      id?: number;
      result?: unknown;
      error?: { message: string };
    };
    if (id === undefined) return;
    if (error === undefined) pending.get(id)?.resolve(result);
    else pending.get(id)?.reject(new Error(error.message));
    pending.delete(id);
  });
  await new Promise<void>((done, reject) => {
    const timer = setTimeout(() => {
      reject(
        new Error(
          `開発版が応答していません（${TIMEOUT_MS / 1000} 秒以内に接続できません）。止まっていないか確かめてください`,
        ),
      );
      socket.close();
    }, TIMEOUT_MS);
    const fail = () => {
      clearTimeout(timer);
      reject(new Error(`開発版のデバッグポートにつながりません。${HOW_TO_START}`));
    };
    socket.addEventListener("open", () => {
      clearTimeout(timer);
      done();
    });
    socket.addEventListener("error", fail);
    socket.addEventListener("close", () => {
      fail();
      failAll("開発版との接続が切れました");
    });
  });
  const sender =
    (sessionId?: string): Send =>
    <T>(method: string, params: Record<string, unknown> = {}) =>
      new Promise<T>((done, reject) => {
        const id = ++lastId;
        const timer = setTimeout(() => {
          pending.delete(id);
          reject(new Error(`${method} の応答が ${TIMEOUT_MS / 1000} 秒以内にありません`));
        }, TIMEOUT_MS);
        pending.set(id, {
          resolve: (value) => {
            clearTimeout(timer);
            done(value as T);
          },
          reject: (error) => {
            clearTimeout(timer);
            reject(error);
          },
        });
        socket.send(JSON.stringify({ id, method, params, ...(sessionId === undefined ? {} : { sessionId }) }));
      });
  return { send: sender(), attach: sender, close: () => socket.close() };
}

/** アプリの窓の ID。開発者ツールの窓は数えない。 */
async function appWindow(send: Send): Promise<string> {
  const { targetInfos } = await send<{ targetInfos: { targetId: string; type: string; url: string }[] }>(
    "Target.getTargets",
  );
  const pages = targetInfos.filter(({ type, url }) => type === "page" && !url.startsWith("devtools:"));
  if (pages.length !== 1 || pages[0] === undefined)
    throw new Error(`アプリの窓が 1 つに決まりません（${pages.length} 個）`);
  return pages[0].targetId;
}

interface AxNode {
  ignored: boolean;
  role?: { value: string };
  name?: { value: string };
  backendDOMNodeId?: number;
  properties?: { name: string; value: { value?: unknown } }[];
}

/** 役割と名前が合う要素を 1 つに決める。支援技術に見える名前で探すので、画面の内部の作りには頼らない。 */
async function findElement(send: Send, role: string, name: string): Promise<number> {
  const { nodes } = await send<{ nodes: AxNode[] }>("Accessibility.getFullAXTree");
  const sameRole = nodes.filter((node) => !node.ignored && node.role?.value === role);
  const matches = sameRole.filter((node) => node.name?.value === name);
  const [match] = matches;
  if (match?.backendDOMNodeId === undefined) {
    const names = sameRole.map((node) => `「${node.name?.value ?? ""}」`).join("、") || "なし";
    throw new Error(`${role}「${name}」がありません。画面にある ${role}: ${names}`);
  }
  if (matches.length > 1) throw new Error(`${role}「${name}」が ${matches.length} 個あり、1 つに決まりません`);
  if (match.properties?.some((property) => property.name === "disabled" && property.value.value === true))
    throw new Error(`${role}「${name}」は無効になっています`);
  return match.backendDOMNodeId;
}

async function click(send: Send, backendNodeId: number, label: string): Promise<void> {
  await send("DOM.scrollIntoViewIfNeeded", { backendNodeId });
  const { quads } = await send<{ quads: number[][] }>("DOM.getContentQuads", { backendNodeId });
  const [x1, y1, , , x3, y3] = quads[0] ?? [];
  if (x1 === undefined || y1 === undefined || x3 === undefined || y3 === undefined)
    throw new Error(`${label} は画面に表示されていません`);
  const [x, y] = [(x1 + x3) / 2, (y1 + y3) / 2];
  // 座標を押すので、ダイアログなどが上にあると、そちらを押してしまう。
  const { object } = await send<{ object: { objectId: string } }>("DOM.resolveNode", { backendNodeId });
  const { result } = await send<{ result: { value: boolean } }>("Runtime.callFunctionOn", {
    objectId: object.objectId,
    functionDeclaration: "function (x, y) { return this.contains(document.elementFromPoint(x, y)); }",
    arguments: [{ value: x }, { value: y }],
    returnByValue: true,
  });
  if (!result.value) throw new Error(`${label} はほかの要素に隠れていて押せません`);
  const mouse = { x, y, button: "left", clickCount: 1 };
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y });
  await send("Input.dispatchMouseEvent", { type: "mousePressed", ...mouse });
  await send("Input.dispatchMouseEvent", { type: "mouseReleased", ...mouse });
}

/**
 * 画面の中で動かす関数。文字を入れられる欄なら、挿入の位置を末尾へ移して true を返す。
 * Input.insertText は選択中の文字を置き換え、読み取り専用の欄では何もせずに成功するので、先に確かめる。
 */
const MOVE_CARET_TO_END = `function () {
  if (document.activeElement !== this || typeof this.setSelectionRange !== "function") return false;
  if (this.readOnly || this.disabled) return false;
  this.setSelectionRange(this.value.length, this.value.length);
  return true;
}`;

async function perform(send: Send, command: Command): Promise<string> {
  switch (command.kind) {
    case "text": {
      const { result } = await send<{ result: { value: string } }>("Runtime.evaluate", {
        expression: "document.body.innerText",
        returnByValue: true,
      });
      return result.value;
    }
    case "screenshot": {
      const { data } = await send<{ data: string }>("Page.captureScreenshot", { format: "png" });
      const file = resolve(command.file);
      // wx は既存のファイルとシンボリックリンクに書かずに失敗する。指定の間違いで別のファイルを失わせない。
      writeFileSync(file, Buffer.from(data, "base64"), { flag: "wx" });
      return `保存しました: ${file}`;
    }
    case "click": {
      const label = `${command.role}「${command.name}」`;
      await click(send, await findElement(send, command.role, command.name), label);
      return `押しました: ${label}`;
    }
    case "type": {
      const backendNodeId = await findElement(send, command.role, command.name);
      const label = `${command.role}「${command.name}」`;
      await send("DOM.focus", { backendNodeId });
      const { object } = await send<{ object: { objectId: string } }>("DOM.resolveNode", { backendNodeId });
      const { result } = await send<{ result: { value?: boolean } }>("Runtime.callFunctionOn", {
        objectId: object.objectId,
        functionDeclaration: MOVE_CARET_TO_END,
        returnByValue: true,
      });
      if (result.value !== true) throw new Error(`${label} には、いま文字を入れられません`);
      await send("Input.insertText", { text: command.text });
      return `入力しました: ${label}`;
    }
  }
}

/** デバッグポートを開いているアプリの窓につなぎ、work が終わったら切る。 */
export async function withAppWindow<T>(userDataDir: string, work: (send: Send) => Promise<T>): Promise<T> {
  const app = await connect(browserEndpoint(userDataDir));
  try {
    const targetId = await appWindow(app.send);
    const { sessionId } = await app.send<{ sessionId: string }>("Target.attachToTarget", { targetId, flatten: true });
    return await work(app.attach(sessionId));
  } finally {
    app.close();
  }
}

/** コマンドを 1 つ実行し、端末に出す文字列を返す。 */
export async function drive(args: string[], userDataDir: string): Promise<string> {
  const command = parseCommand(args);
  return withAppWindow(userDataDir, (send) => perform(send, command));
}

if (import.meta.main) {
  try {
    console.log(await drive(process.argv.slice(2), devUserDataDir(join(import.meta.dirname, "../.."))));
  } catch (error) {
    console.error(`dev-drive: ${(error as Error).message}`);
    process.exit(1);
  }
}
