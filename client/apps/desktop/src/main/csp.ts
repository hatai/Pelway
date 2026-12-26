// 画面の通信先を、main が決めたサーバー 1 つに絞る CSP（ADR 0014 のチェックリスト #7）。
// index.html の <meta> は、ポートが起動ごとに決まるので 127.0.0.1 の全ポートを許す。main は応答のヘッダーで
// もう 1 つの CSP を重ねる。ブラウザは両方を満たす通信だけを通すので、実際に通るのはここで許した接続先だけになる。
import { type EnvLike, serverUrlFromEnv } from "./server-config";

const CSP_HEADER = "Content-Security-Policy";

/** 接続先の設定が不正なときは、どのサーバーも許さない（画面には IPC のエラーが出る）。 */
export function serverConnectPolicy(env: EnvLike): string {
  try {
    return `connect-src 'self' ${serverUrlFromEnv(env)}`;
  } catch {
    return "connect-src 'self'";
  }
}

/** 同梱の資産（pelway://）の応答に付ける。独自のスキームの応答は webRequest を通るとは限らないので直接付ける。 */
export function withCsp(response: Response, policy: string): Response {
  const headers = new Headers(response.headers);
  headers.set(CSP_HEADER, policy);
  return new Response(response.body, { status: response.status, headers });
}

type ResponseHeaders = Record<string, string | string[]>;
export type HeadersReceivedListener = (
  details: { responseHeaders?: ResponseHeaders },
  callback: (response: { responseHeaders: ResponseHeaders }) => void,
) => void;

/** 開発サーバー（electron-vite）の応答に付ける。 */
export function applyDevServerCsp(
  session: { webRequest: { onHeadersReceived(filter: { urls: string[] }, listener: HeadersReceivedListener): void } },
  devServerOrigin: string,
  policy: string,
): void {
  session.webRequest.onHeadersReceived({ urls: [`${devServerOrigin}/*`] }, (details, callback) =>
    callback({ responseHeaders: { ...details.responseHeaders, [CSP_HEADER]: [policy] } }),
  );
}
