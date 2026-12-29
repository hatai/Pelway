import { readFileSync } from "node:fs";
import { join } from "node:path";
import { runInNewContext } from "node:vm";
import { BRIDGE_GLOBAL, IPC_EVENT_CHANNELS, IPC_INVOKE_CHANNELS } from "@pelway/contracts";

type Listener = (...args: unknown[]) => void;
type BridgeMethod = (...args: unknown[]) => unknown;

interface PreloadRun {
  worlds: Map<string, unknown>;
  invokes: string[];
  subscriptions: string[];
  removals: string[];
}

const UNDECLARED_CHANNEL = "pelway-test:undeclared";
const REQUIRE_CALL = /\brequire\s*\(\s*(["'])([^"']+)\1\s*\)/g;

/** ビルドした preload を偽の Electron で動かし、sandbox で読める形と公開する橋の形を確かめる。 */
export async function verifyPreloadBundle(file: string): Promise<string[]> {
  const failures: string[] = [];
  let source: string;
  try {
    source = readFileSync(file, "utf8");
  } catch (error) {
    return [`${file} を読めない: ${messageOf(error)}`];
  }

  const requires = [...source.matchAll(REQUIRE_CALL)].map((match) => match[2]);
  for (const name of requires) {
    if (name !== "electron") failures.push(`require("${name}") は sandbox の preload で読めない`);
  }
  const withoutKnownRequires = source.replace(REQUIRE_CALL, "");
  if (/\brequire\s*\(/.test(withoutKnownRequires)) failures.push("文字列ではない引数の require がある");
  if (/\bimport\s*\(/.test(source)) failures.push("import() は sandbox の preload で使えない");
  if (failures.length > 0) return failures;

  let run: PreloadRun;
  try {
    run = runPreload(source, file);
  } catch (error) {
    failures.push(`${file} の実行に失敗した: ${messageOf(error)}`);
    return failures;
  }

  const worlds = [...run.worlds.keys()];
  if (worlds.length !== 1 || worlds[0] !== BRIDGE_GLOBAL) {
    failures.push(`公開先は ${BRIDGE_GLOBAL} だけでなければならない: ${worlds.join(", ") || "(なし)"}`);
    return failures;
  }

  const bridge = run.worlds.get(BRIDGE_GLOBAL);
  if (typeof bridge !== "object" || bridge === null) {
    failures.push(`${BRIDGE_GLOBAL} がオブジェクトではない`);
    return failures;
  }
  const keys = Object.keys(bridge).sort();
  if (keys.join(",") !== "invoke,on") {
    failures.push(`橋は invoke/on だけでなければならない: ${keys.join(", ") || "(なし)"}`);
    return failures;
  }
  const invoke = (bridge as { invoke?: unknown }).invoke;
  const on = (bridge as { on?: unknown }).on;
  if (typeof invoke !== "function" || typeof on !== "function") {
    failures.push("橋の invoke/on は関数でなければならない");
    return failures;
  }

  await checkInvokeChannels(invoke as BridgeMethod, run, failures);
  checkEventChannels(on as BridgeMethod, run, failures);
  return failures;
}

async function checkInvokeChannels(invoke: BridgeMethod, run: PreloadRun, failures: string[]): Promise<void> {
  for (const channel of IPC_INVOKE_CHANNELS) {
    const before = run.invokes.length;
    try {
      await invoke(channel);
    } catch (error) {
      failures.push(`invoke(${channel}) が失敗した: ${messageOf(error)}`);
      continue;
    }
    const calls = run.invokes.slice(before);
    if (calls.length !== 1 || calls[0] !== channel) {
      failures.push(`invoke(${channel}) は ipcRenderer.invoke(${channel}) を 1 回だけ呼ばなければならない`);
    }
  }

  const before = run.invokes.length;
  if (await accepts(invoke, UNDECLARED_CHANNEL)) {
    failures.push(`宣言外のチャンネル ${UNDECLARED_CHANNEL} を invoke に通した`);
  }
  if (run.invokes.length !== before) {
    failures.push(`宣言外のチャンネル ${UNDECLARED_CHANNEL} を ipcRenderer.invoke に送った`);
  }
  if (run.invokes.join("\0") !== [...IPC_INVOKE_CHANNELS].join("\0")) {
    failures.push("起動時または宣言外の確認で、余分な ipcRenderer.invoke が呼ばれた");
  }
}

function checkEventChannels(on: BridgeMethod, run: PreloadRun, failures: string[]): void {
  for (const channel of IPC_EVENT_CHANNELS) {
    const before = run.subscriptions.length;
    let off: unknown;
    try {
      off = on(channel, () => {});
    } catch (error) {
      failures.push(`on(${channel}) が失敗した: ${messageOf(error)}`);
      continue;
    }
    if (run.subscriptions.slice(before).join("\0") !== channel) {
      failures.push(`on(${channel}) は ipcRenderer.on(${channel}) を 1 回だけ呼ばなければならない`);
    }
    if (typeof off !== "function") {
      failures.push(`on(${channel}) が解除関数を返さない`);
    } else {
      const removalsBefore = run.removals.length;
      off();
      if (run.removals.slice(removalsBefore).join("\0") !== channel) {
        failures.push(`on(${channel}) の解除は ipcRenderer.removeListener(${channel}) を呼ばなければならない`);
      }
    }
  }

  const before = run.subscriptions.length;
  let accepted = false;
  try {
    const off = on(UNDECLARED_CHANNEL, () => {});
    accepted = true;
    if (typeof off === "function") off();
  } catch {
    // 宣言外は拒否されるのが正しい。
  }
  if (accepted) failures.push(`宣言外のチャンネル ${UNDECLARED_CHANNEL} を on に通した`);
  if (run.subscriptions.length !== before) {
    failures.push(`宣言外のチャンネル ${UNDECLARED_CHANNEL} を ipcRenderer.on に送った`);
  }
  if (run.subscriptions.join("\0") !== [...IPC_EVENT_CHANNELS].join("\0")) {
    failures.push("起動時または宣言外の確認で、余分な ipcRenderer.on が呼ばれた");
  }
}

async function accepts(method: BridgeMethod, channel: string): Promise<boolean> {
  try {
    const result = method(channel);
    if (typeof result === "object" && result !== null && "then" in result) {
      await result;
    }
    return true;
  } catch {
    return false;
  }
}

function runPreload(source: string, file: string): PreloadRun {
  const run: PreloadRun = { worlds: new Map(), invokes: [], subscriptions: [], removals: [] };
  const electron = {
    contextBridge: {
      exposeInMainWorld: (name: string, api: unknown) => run.worlds.set(name, api),
    },
    ipcRenderer: {
      invoke: (channel: string) => {
        run.invokes.push(channel);
        return Promise.resolve(undefined);
      },
      on: (channel: string, _handler: Listener) => {
        run.subscriptions.push(channel);
      },
      removeListener: (channel: string, _handler: Listener) => {
        run.removals.push(channel);
      },
    },
  };
  const module = { exports: {} };
  const context = {
    require: (name: string) => {
      if (name === "electron") return electron;
      throw new Error(`偽の Electron に ${name} はない`);
    },
    module,
    exports: module.exports,
    console,
  };
  runInNewContext(source, context, { filename: file });
  return run;
}

function messageOf(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

if (import.meta.main) {
  const file = process.argv[2] ?? join(import.meta.dirname, "../apps/desktop/out/preload/index.cjs");
  const failures = await verifyPreloadBundle(file);
  if (failures.length > 0) {
    for (const failure of failures) console.error(`preload bundle: ${failure}`);
    process.exit(1);
  }
  console.log(`preload bundle: ${file} は electron だけを require し、invoke/on だけを出す`);
}
