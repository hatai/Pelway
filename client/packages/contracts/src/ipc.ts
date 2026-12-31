// IPC のチャンネルの一覧。preload はここに宣言したチャンネルだけを通す（ADR 0014）。
// チャンネルを足すときは、ここ・main のハンドラ・preload・画面の模擬（apps/desktop/src/renderer/preview/mock-bridge.ts）を
// 同じ変更で直す。画面を別の変更に分けるときも、模擬は宣言と同じ変更で足す（mock-bridge.test.ts が確かめる）。

/** main が環境変数から決めた接続先（Pelway サーバーの URL）を画面に渡すチャンネル（Issue 333）。 */
export const SERVER_CONFIG_CHANNEL = "app:server-config" as const;

/** 発言のリンクを OS のブラウザで開くよう main に頼むチャンネル（ADR 0020）。引数は URL。開けなければ失敗する。 */
export const OPEN_LINK_CHANNEL = "app:open-link" as const;

/** 前回きれいに終わらなかったかを、main が画面に渡すチャンネル（ADR 0014 の「クラッシュとログ」）。 */
export const PREVIOUS_EXIT_CHANNEL = "app:previous-exit" as const;

/** 自動更新の結果を、main が画面に渡すチャンネル（ADR 0014 の「自動更新」）。新しい版を取り終わるか失敗するまで応答しない。 */
export const UPDATE_CHANNEL = "app:update" as const;

/** サーバーのトークンを safeStorage で暗号化して保存するチャンネル。引数は `SaveServerTokenRequest`。 */
export const SERVER_TOKEN_SAVE_CHANNEL = "app:server-token-save" as const;

/** safeStorage で復号したサーバーのトークンを読み出すチャンネル。未保存なら null を返す。 */
export const SERVER_TOKEN_LOAD_CHANNEL = "app:server-token-load" as const;

/** 保存したサーバーのトークンを消すチャンネル。未保存でも成功する。 */
export const SERVER_TOKEN_CLEAR_CHANNEL = "app:server-token-clear" as const;

/** 画面から main へ要求を送り、応答を待つチャンネル（ipcRenderer.invoke）。 */
export const IPC_INVOKE_CHANNELS = [
  SERVER_CONFIG_CHANNEL,
  OPEN_LINK_CHANNEL,
  PREVIOUS_EXIT_CHANNEL,
  UPDATE_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
] as const satisfies readonly string[];

/** main から画面へ値を送るチャンネル（webContents.send）。 */
export const IPC_EVENT_CHANNELS = [] as const satisfies readonly string[];

/** 利用者に見せるエラーの種類。分け方と文のキーは `@pelway/user-errors` が決める。 */
export type UserErrorKind = "network" | "timeout" | "auth" | "rate-limit" | "server" | "config" | "unknown";

/** main から画面へ送るエラー。文は入れず、画面が `messageKey` で訳す。 */
export interface UserError {
  kind: UserErrorKind;
  messageKey: `error.${UserErrorKind}`;
  /** 問い合わせに使う参照番号。 */
  reference: string;
}

/** ハンドラが失敗したときの応答。throw すると、Electron がエラーの文を画面に送る。 */
export interface UserErrorReply {
  error: UserError;
}

export interface ServerConfig {
  /** `http://127.0.0.1:<port>`。main が `PELWAY_SERVER_URL`（未設定なら既定値）から決める。 */
  serverUrl: string;
}

/** `SERVER_CONFIG_CHANNEL` の応答。 */
export type ServerConfigReply = ServerConfig | UserErrorReply;

/** `PREVIOUS_EXIT_CHANNEL` の応答。 */
export interface PreviousExit {
  isUnclean: boolean;
}

/** `UPDATE_CHANNEL` の応答。`readyVersion` は、終了のときに入れ替える版。新しい版が無いか、更新を確かめない OS なら null。 */
export type UpdateReply = { readyVersion: string | null } | UserErrorReply;

/** `SERVER_TOKEN_SAVE_CHANNEL` の引数。トークンは保存の引数にだけ入れ、保存の応答には返さない。 */
export interface SaveServerTokenRequest {
  token: string;
}

/** `SERVER_TOKEN_SAVE_CHANNEL` の応答。保存した値そのものは返さない。 */
export type ServerTokenSaveReply = { saved: true } | UserErrorReply;

/** `SERVER_TOKEN_LOAD_CHANNEL` の応答。未保存なら token は null。 */
export type ServerTokenLoadReply = { token: string | null } | UserErrorReply;

/** `SERVER_TOKEN_CLEAR_CHANNEL` の応答。未保存でも消えた状態にそろったので成功にする。 */
export type ServerTokenClearReply = { cleared: true } | UserErrorReply;

export type IpcInvokeChannel = (typeof IPC_INVOKE_CHANNELS)[number];
export type IpcEventChannel = (typeof IPC_EVENT_CHANNELS)[number];

export function isInvokeChannel(channel: unknown): channel is IpcInvokeChannel {
  return (IPC_INVOKE_CHANNELS as readonly unknown[]).includes(channel);
}

export function isEventChannel(channel: unknown): channel is IpcEventChannel {
  return (IPC_EVENT_CHANNELS as readonly unknown[]).includes(channel);
}

/**
 * preload が橋を出すグローバルのキー。@octanejs/electron の画面の側のフックが既定で読むキーと同じ
 * （違うキーにするときは、画面の側で setElectronBridgeKey を呼ぶ）。
 */
export const BRIDGE_GLOBAL = "__OCTANE_ELECTRON__";
