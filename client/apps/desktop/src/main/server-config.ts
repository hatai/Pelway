// 接続先のサーバー URL を環境変数から読み、宣言した IPC のチャンネル 1 つで画面に渡す（Issue 333）。
// electron は import しない。ipcMain は使うメソッドだけを持つ型で受け取るので、試験では偽物を渡せる。
import { SERVER_CONFIG_CHANNEL, type ServerConfigReply } from "@pelway/contracts";
import { toUserError } from "@pelway/user-errors";
import { isTrustedSender, type IpcEventLike } from "./security";

/** 接続先を読む環境変数。`mise run client:dev`（`client/scripts/dev.ts`）は、起動したサーバーのアドレスを渡す。 */
export const SERVER_URL_ENV = "PELWAY_SERVER_URL";
/**
 * 環境変数が無いときの接続先。デモ用サーバー（#590）の既定の待ち受けアドレス
 * （`crates/pelway-http/src/lib.rs` の `DEMO_SERVER_DEFAULT_BIND_ADDR`）と同じ値。
 */
export const DEFAULT_SERVER_URL = "http://127.0.0.1:8787";

/**
 * 受け付ける接続先の形: `http://127.0.0.1`、明示した 10 進のポート、末尾の `/` は任意。
 * 正規化の前に設定文字列そのものに当てる（受け入れ条件 a-2 の「`http://127.0.0.1:<port>`」の形）。
 */
const SERVER_URL_FORM = /^http:\/\/127\.0\.0\.1:([0-9]{1,5})\/?$/;
/** URL のポート番号の上限。 */
const MAX_PORT = 65535;

/**
 * 接続先として `http://127.0.0.1:<port>` だけを受け付ける（デモのサーバーは 127.0.0.1 にだけ bind する。
 * ADR 0014 の「接続先は自前の server だけ」）。URL による正規化（既定ポート `:80` の省略など）の前に
 * 設定文字列の形を検査する。`http://` の無い `host:port`、ほかの host・スキーム、パス・クエリ・フラグメント
 * （空でも）、認証情報は null。`:80` は受けて、返す値は常にポートを明示した形にそろえる。
 */
export function parseServerUrl(text: string): string | null {
  const match = SERVER_URL_FORM.exec(text.trim());
  if (match === null) return null;
  const port = Number(match[1]);
  return port <= MAX_PORT ? `http://127.0.0.1:${port}` : null;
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
  if (parsed === null) {
    throw Object.assign(new Error(`${SERVER_URL_ENV} must be http://127.0.0.1:<port>`), { code: "ERR_SERVER_URL" });
  }
  return parsed;
}

export interface IpcMainLike {
  handle(channel: string, listener: (event: unknown, ...args: unknown[]) => unknown): void;
}

/**
 * `SERVER_CONFIG_CHANNEL` のハンドラを登録する。引数は無い。
 * 送り元が信頼するオリジン（同梱の資産・開発サーバー）のフレームでなければ、値を返さず throw する
 * （チェックリスト #17）。環境変数が不正なときは、種類とキーに変えたエラーを返す（起動は止めない）。
 */
export function registerServerConfigIpc(ipcMain: IpcMainLike, trustedOrigin: string, env: EnvLike): void {
  ipcMain.handle(SERVER_CONFIG_CHANNEL, (event): ServerConfigReply => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) {
      throw new Error("untrusted IPC sender");
    }
    try {
      return { serverUrl: serverUrlFromEnv(env) };
    } catch (error) {
      return { error: toUserError(error) };
    }
  });
}
