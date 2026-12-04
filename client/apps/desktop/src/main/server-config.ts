// 接続先のサーバー URL を環境変数から読み、宣言した IPC のチャンネル 1 つで画面に渡す（Issue 333）。
// electron は型だけを読む。実行時には渡された物だけを使うので、試験で偽物を渡せる。
import { SERVER_CONFIG_CHANNEL, type ServerConfig } from "@pelway/contracts";
import { isTrustedSender, type IpcEventLike } from "./security";

/** 接続先を読む環境変数。デモ準備キット（#390）と `mise run client:dev`（#757）が同じ値を export する。 */
export const SERVER_URL_ENV = "PELWAY_SERVER_URL";
/**
 * 環境変数が無いときの接続先。デモ用の暫定値で、Slint 版（`crates/pelway-client-ui/src/live.rs`）と同じ値。
 * デモ用サーバー（#590）の固定ポートは未確定。確定したら同じ値に揃える。
 */
export const DEFAULT_SERVER_URL = "http://127.0.0.1:8787";

/**
 * 接続先として `http://127.0.0.1:<port>` だけを受け付ける（デモのサーバーは 127.0.0.1 にだけ bind する。
 * ADR 0014 の「接続先は自前の server だけ」）。`http://` が無い `host:port` の形も読む。
 * それ以外の形は null。パス・クエリ・認証情報が付いた形も受け付けない。
 */
export function parseServerUrl(text: string): string | null {
  const trimmed = text.trim();
  const withScheme = /^[a-z][a-z0-9+.-]*:\/\//i.test(trimmed) ? trimmed : `http://${trimmed}`;
  let url: URL;
  try {
    url = new URL(withScheme);
  } catch {
    return null;
  }
  const plain =
    url.protocol === "http:" &&
    url.hostname === "127.0.0.1" &&
    url.port !== "" &&
    url.pathname === "/" &&
    url.search === "" &&
    url.hash === "" &&
    url.username === "" &&
    url.password === "";
  return plain ? url.origin : null;
}

/** 環境変数。main は `process.env` をそのまま渡し、試験はただのオブジェクトを渡す。 */
export type EnvLike = Readonly<Record<string, string | undefined>>;

/**
 * `PELWAY_SERVER_URL`（未設定なら DEFAULT_SERVER_URL）から接続先を決める。
 * 設定があるのに形が正しくないときは、既定値に戻さずエラーにする（設定ミスを既定の接続で取りこぼさない）。
 * エラーの文に、拒否した値は書き写さない。
 */
export function serverUrlFromEnv(env: EnvLike): string {
  const value = env[SERVER_URL_ENV];
  if (value === undefined) return DEFAULT_SERVER_URL;
  const parsed = parseServerUrl(value);
  if (parsed === null) throw new Error(`${SERVER_URL_ENV} must be http://127.0.0.1:<port>`);
  return parsed;
}

export interface IpcMainLike {
  handle(channel: string, listener: (event: unknown) => unknown): void;
}

/**
 * `SERVER_CONFIG_CHANNEL` のハンドラを登録する。引数は無い。
 * 送り元が信頼するオリジン（同梱の資産・開発サーバー）のフレームでなければ、値を返さず throw する
 * （チェックリスト #17）。環境変数が不正なときもハンドラの中でエラーにする（起動は止めない）。
 */
export function registerServerConfigIpc(ipcMain: IpcMainLike, trustedOrigin: string, env: EnvLike): void {
  ipcMain.handle(SERVER_CONFIG_CHANNEL, (event) => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) {
      throw new Error("untrusted IPC sender");
    }
    const config: ServerConfig = { serverUrl: serverUrlFromEnv(env) };
    return config;
  });
}
