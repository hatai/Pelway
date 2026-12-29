import { BRIDGE_GLOBAL, OPEN_LINK_CHANNEL } from "@pelway/contracts";

type Invoke = (channel: string, ...args: unknown[]) => Promise<unknown>;

/** main に、リンクを OS のブラウザで開くよう頼む。押したときに呼ぶので、描画中に読むフック（`useInvoke`）は使わない。 */
export async function openLink(href: string): Promise<void> {
  const bridge = (globalThis as { [BRIDGE_GLOBAL]?: { invoke: Invoke } })[BRIDGE_GLOBAL];
  if (bridge === undefined) throw new Error("Electron bridge is not available");
  await bridge.invoke(OPEN_LINK_CHANNEL, href);
}
