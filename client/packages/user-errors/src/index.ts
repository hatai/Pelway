// エラーを種類に分け、利用者に見せる文（i18n のキー）と、問い合わせに使える参照番号に変える（Issue 778）。
// main は toUserError の結果だけを画面に送り、画面が userErrorMessage で訳す。
import type { UserError, UserErrorKind } from "@pelway/contracts";
import { message, type Locale, type MessageKey } from "@pelway/i18n";

export const USER_ERROR_KEYS = {
  network: "error.network",
  timeout: "error.timeout",
  auth: "error.auth",
  "rate-limit": "error.rate-limit",
  server: "error.server",
  config: "error.config",
  unknown: "error.unknown",
} as const satisfies Readonly<Record<UserErrorKind, MessageKey>>;

/**
 * 種類の分かる code の一覧。参照番号に出すのは、この一覧にある code だけにする。code には何でも入れられるので、
 * 一覧に無い値を書き写すと、秘密が混ざりうる。
 */
const KIND_BY_CODE: ReadonlyMap<unknown, UserErrorKind> = new Map(
  Object.entries({
    // Node の errno と undici
    ECONNREFUSED: "network",
    ECONNRESET: "network",
    ECONNABORTED: "network",
    EPIPE: "network",
    ENOTFOUND: "network",
    EAI_AGAIN: "network",
    ENETDOWN: "network",
    ENETUNREACH: "network",
    EHOSTDOWN: "network",
    EHOSTUNREACH: "network",
    UND_ERR_SOCKET: "network",
    ETIMEDOUT: "timeout",
    UND_ERR_CONNECT_TIMEOUT: "timeout",
    UND_ERR_HEADERS_TIMEOUT: "timeout",
    UND_ERR_BODY_TIMEOUT: "timeout",
    // Electron の net（message が `net::<code>`）
    ERR_INTERNET_DISCONNECTED: "network",
    ERR_NETWORK_CHANGED: "network",
    ERR_CONNECTION_REFUSED: "network",
    ERR_CONNECTION_RESET: "network",
    ERR_CONNECTION_CLOSED: "network",
    ERR_CONNECTION_FAILED: "network",
    ERR_NAME_NOT_RESOLVED: "network",
    ERR_ADDRESS_UNREACHABLE: "network",
    ERR_TIMED_OUT: "timeout",
    ERR_CONNECTION_TIMED_OUT: "timeout",
    // Pelway の main
    ERR_SERVER_URL: "config",
    ERR_TOKEN_STORAGE: "unknown",
  } satisfies Record<string, UserErrorKind>),
);

/** 接続できなかったときの fetch の TypeError の文（Chromium と Node）。code が無いので、文の完全一致で見分ける。 */
const FETCH_FAILURES: readonly unknown[] = ["Failed to fetch", "fetch failed"];
const NET_ERROR = /^net::(ERR_[A-Z_]+)$/;
/** cause をたどる深さの上限。循環していても終わる。 */
const MAX_CAUSES = 5;

function kindOfStatus(status: number): UserErrorKind {
  if (status === 401 || status === 403) return "auth";
  if (status === 408 || status === 504) return "timeout";
  if (status === 429) return "rate-limit";
  return status >= 500 ? "server" : "unknown";
}

interface Classified {
  kind: UserErrorKind;
  /** 参照番号に足す、安全と分かっている値。 */
  detail?: string | number;
}

function classify(error: object): Classified | null {
  const { code, status, name, message: text, kind } = error as Record<string, unknown>;
  const netCode = typeof text === "string" ? NET_ERROR.exec(text)?.[1] : undefined;
  for (const candidate of [code, netCode]) {
    const known = KIND_BY_CODE.get(candidate);
    if (known !== undefined) return { kind: known, detail: String(candidate) };
  }
  if (typeof status === "number" && Number.isInteger(status) && status >= 400 && status <= 599) {
    return { kind: kindOfStatus(status), detail: status };
  }
  if (name === "TimeoutError") return { kind: "timeout" };
  // @pelway/core の LiveError。response は、契約の形でない応答。
  if (name === "LiveError" && (kind === "network" || kind === "timeout")) return { kind };
  if (name === "LiveError" && kind === "response") return { kind: "server" };
  return null;
}

function classifyWithCauses(error: unknown): Classified {
  try {
    return walkCauses(error);
  } catch {
    // getter や Proxy が投げても、失敗の表示そのものは失敗させない。
    return { kind: "unknown" };
  }
}

function walkCauses(error: unknown): Classified {
  let isFetchFailure = false;
  let current = error;
  for (let depth = 0; depth < MAX_CAUSES && typeof current === "object" && current !== null; depth++) {
    const found = classify(current);
    if (found !== null) return found;
    if (current instanceof TypeError && FETCH_FAILURES.includes(current.message)) isFetchFailure = true;
    current = (current as { cause?: unknown }).cause;
  }
  return { kind: isFetchFailure ? "network" : "unknown" };
}

/** エラーを、IPC で送れて画面に出せる形にする。元の文・スタック・一覧に無い code は含めない。 */
export function toUserError(error: unknown): UserError {
  const { kind, detail } = classifyWithCauses(error);
  const reference = `PW-${kind.toUpperCase()}${detail === undefined ? "" : `-${detail}`}`;
  return { kind, messageKey: USER_ERROR_KEYS[kind], reference };
}

/** 画面に出す文。参照番号を添える。 */
export function userErrorMessage(locale: Locale, error: UserError): string {
  return message(locale, "error.with-reference", {
    message: message(locale, error.messageKey),
    reference: error.reference,
  });
}
