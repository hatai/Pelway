/** `mise run client:dev`（`client/scripts/dev.ts`）が worktree に割り当てたポートを渡す環境変数。 */
export const DEV_SERVER_PORT_ENV = "PELWAY_CLIENT_DEV_PORT";
export const DEFAULT_DEV_SERVER_PORT = 5173;

export function devServerPort(env: Readonly<Record<string, string | undefined>>): number {
  const value = env[DEV_SERVER_PORT_ENV];
  if (value === undefined) return DEFAULT_DEV_SERVER_PORT;
  const port = Number(value);
  if (!/^[0-9]+$/.test(value) || port < 1 || port > 65535) {
    throw new Error(`${DEV_SERVER_PORT_ENV} は 1〜65535 のポート番号にする`);
  }
  return port;
}
