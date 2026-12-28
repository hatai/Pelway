import { expect, test } from "bun:test";
import { applyDebugPort } from "./debug-port";

/** 起動引数の代わり。Electron と同じく、名前ごとに値を 1 つ持つ。 */
function commandLine(initial: Record<string, string> = {}) {
  const switches = new Map(Object.entries(initial));
  return {
    switches,
    appendSwitch: (name: string, value = "") => void switches.set(name, value),
    removeSwitch: (name: string) => void switches.delete(name),
  };
}

test("開発版は PELWAY_CLIENT_DEBUG=1 のときだけ、空いているポートでデバッグポートを開く", () => {
  const on = commandLine();
  applyDebugPort(on, { PELWAY_CLIENT_DEBUG: "1" }, false);
  expect([...on.switches]).toEqual([["remote-debugging-port", "0"]]);

  for (const env of [{}, { PELWAY_CLIENT_DEBUG: "" }, { PELWAY_CLIENT_DEBUG: "0" }]) {
    const off = commandLine({ "remote-debugging-port": "9222", "remote-debugging-pipe": "" });
    applyDebugPort(off, env, false);
    expect(off.switches.size).toBe(0);
  }
});

test("パッケージにしていない版は PELWAY_CLIENT_DEBUG=pipe のとき、起動引数のパイプだけを残す", () => {
  const line = commandLine({ "remote-debugging-port": "9222", "remote-debugging-pipe": "" });
  applyDebugPort(line, { PELWAY_CLIENT_DEBUG: "pipe" }, false);
  expect([...line.switches]).toEqual([["remote-debugging-pipe", ""]]);
});

test("パッケージにした版は、環境変数でも起動引数でもデバッグポートを開かない", () => {
  for (const debug of ["1", "pipe"]) {
    const line = commandLine({ "remote-debugging-port": "9222", "remote-debugging-pipe": "", lang: "ja" });
    applyDebugPort(line, { PELWAY_CLIENT_DEBUG: debug }, true);
    expect([...line.switches]).toEqual([["lang", "ja"]]);
  }
});
