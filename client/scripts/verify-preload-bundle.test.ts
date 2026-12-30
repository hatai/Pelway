import { describe, expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { BRIDGE_GLOBAL, IPC_EVENT_CHANNELS, IPC_INVOKE_CHANNELS } from "@pelway/contracts";
import { verifyPreloadBundle } from "./verify-preload-bundle";

const UNDECLARED_CHANNEL = "pelway-test:undeclared";

function validBundle(): string {
  return `
const electron = require("electron");
const invokeChannels = ${JSON.stringify([...IPC_INVOKE_CHANNELS])};
const eventChannels = ${JSON.stringify([...IPC_EVENT_CHANNELS])};
const bridge = {
  invoke(channel, ...args) {
    if (!invokeChannels.includes(channel)) return Promise.reject(new Error("undeclared channel"));
    return electron.ipcRenderer.invoke(channel, ...args);
  },
  on(channel, listener) {
    if (!eventChannels.includes(channel)) throw new Error("undeclared channel");
    const handler = (_event, ...args) => listener(...args);
    electron.ipcRenderer.on(channel, handler);
    return () => electron.ipcRenderer.removeListener(channel, handler);
  },
};
electron.contextBridge.exposeInMainWorld(${JSON.stringify(BRIDGE_GLOBAL)}, bridge);
`;
}

async function verifySource(source: string): Promise<string[]> {
  const dir = mkdtempSync(join(tmpdir(), "pelway-preload-verify-"));
  try {
    const file = join(dir, "index.cjs");
    writeFileSync(file, source);
    return await verifyPreloadBundle(file);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

describe("verifyPreloadBundle", () => {
  test("electron だけを require し、宣言どおりの invoke/on だけを出す bundle を通す", async () => {
    await expect(verifySource(validBundle())).resolves.toEqual([]);
  });

  test("electron 以外の require と動的 import を拒否する", async () => {
    const withRequire = await verifySource(`${validBundle()}\nrequire("node:fs");\n`);
    expect(withRequire.join("\n")).toContain("node:fs");

    const withImport = await verifySource(`${validBundle()}\nimport("electron");\n`);
    expect(withImport.join("\n")).toContain("import()");
  });

  test("invoke/on 以外の橋、欠けた橋、宣言したグローバル以外への公開を拒否する", async () => {
    const extra = await verifySource(
      validBundle().replace(
        "electron.contextBridge.exposeInMainWorld",
        "bridge.send = () => {};\nelectron.contextBridge.exposeInMainWorld",
      ),
    );
    expect(extra.join("\n")).toContain("send");

    const missingOn = await verifySource(
      validBundle().replace(/\n {2}on\(channel, listener\) \{[\s\S]*?\n {2}\},\n/, "\n"),
    );
    expect(missingOn.join("\n")).toContain("on");

    const wrongWorld = await verifySource(
      validBundle().replace(JSON.stringify(BRIDGE_GLOBAL), JSON.stringify("wrong-world")),
    );
    expect(wrongWorld.join("\n")).toContain(BRIDGE_GLOBAL);
  });

  test("client:verify は desktop をビルドし、ビルドした preload を検査する", () => {
    const mise = readFileSync(join(import.meta.dirname, "..", "..", "mise.toml"), "utf8");
    const verify = mise.match(/\[tasks\."client:verify"\]\n(?<body>[\s\S]*?)(?=\n\[tasks\.)/)?.groups?.["body"] ?? "";
    const build = verify.indexOf("(cd apps/desktop && node node_modules/electron-vite/bin/electron-vite.js build)");
    const check = verify.indexOf("bun scripts/verify-preload-bundle.ts");
    expect(build).toBeGreaterThanOrEqual(0);
    expect(check).toBeGreaterThan(build);
  });

  test("宣言したチャンネルを通さない橋と、宣言外のチャンネルを通す橋を拒否する", async () => {
    const missing = await verifySource(validBundle().replace(`${JSON.stringify(IPC_INVOKE_CHANNELS[0])},`, ""));
    expect(missing.join("\n")).toContain(IPC_INVOKE_CHANNELS[0]);

    const extra = await verifySource(validBundle().replace("];", `, ${JSON.stringify(UNDECLARED_CHANNEL)}];`));
    expect(extra.join("\n")).toContain(UNDECLARED_CHANNEL);
  });
});
