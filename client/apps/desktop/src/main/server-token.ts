// サーバーのトークンを safeStorage で暗号化してユーザーデータに保存し、宣言した IPC のチャンネルで扱う。
// electron は import しない。safeStorage と ipcMain は使うメソッドだけを持つ型で受け取り、試験では偽物を渡す。
import { randomUUID } from "node:crypto";
import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import {
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
  type SaveServerTokenRequest,
  type ServerTokenClearReply,
  type ServerTokenLoadReply,
  type ServerTokenSaveReply,
} from "@pelway/contracts";
import { toUserError } from "@pelway/user-errors";
import { isTrustedSender, type IpcEventLike } from "./security";
import type { IpcMainLike } from "./server-config";

/** ユーザーデータの直下に置く、暗号化したトークンのファイル名。中身は safeStorage が返す不透明な bytes。 */
export const SERVER_TOKEN_FILE_NAME = "server-token.enc";

/** Electron の safeStorage のうち、この保存だけが使う面。 */
export interface SafeStorageLike {
  isEncryptionAvailable(): boolean;
  encryptString(plainText: string): Buffer;
  decryptString(encrypted: Buffer): string;
}

export interface ServerTokenStore {
  save(token: string): Promise<void>;
  load(): Promise<string | null>;
  clear(): Promise<void>;
}

function storageError(): Error {
  return Object.assign(new Error("server token storage failed"), { code: "ERR_TOKEN_STORAGE" });
}

function isNotFound(error: unknown): boolean {
  return typeof error === "object" && error !== null && (error as { code?: unknown }).code === "ENOENT";
}

/** 同じディレクトリに一時ファイルを作ってから rename し、途中で止まったときに読み出す側が半分のファイルを見ないようにする。 */
async function writeFileAtomically(file: string, contents: Buffer): Promise<void> {
  await mkdir(dirname(file), { recursive: true, mode: 0o700 });
  const temporary = `${file}.${process.pid}.${randomUUID()}.tmp`;
  try {
    await writeFile(temporary, contents, { mode: 0o600, flag: "wx" });
    await rename(temporary, file);
  } finally {
    await rm(temporary, { force: true }).catch(() => {});
  }
}

/**
 * ユーザーデータの直下の `server-token.enc` を読み書きする保存場所を作る。
 * 平文は safeStorage と読み出しの返り値にだけ出し、ファイル・エラーの文・保存の返り値には書かない。
 */
export function createServerTokenStore(userDataDirectory: string, safeStorage: SafeStorageLike): ServerTokenStore {
  const file = join(userDataDirectory, SERVER_TOKEN_FILE_NAME);
  let queue = Promise.resolve();
  const enqueue = <T>(operation: () => Promise<T>): Promise<T> => {
    const result = queue.then(operation);
    queue = result.then(
      () => undefined,
      () => undefined,
    );
    return result;
  };
  return {
    async save(token) {
      await enqueue(async () => {
        if (!safeStorage.isEncryptionAvailable()) throw storageError();
        let encrypted: Buffer;
        try {
          encrypted = safeStorage.encryptString(token);
        } catch {
          throw storageError();
        }
        if (encrypted.length === 0) throw storageError();
        try {
          await writeFileAtomically(file, encrypted);
        } catch {
          throw storageError();
        }
      });
    },
    async load() {
      return enqueue(async () => {
        let encrypted: Buffer;
        try {
          encrypted = await readFile(file);
        } catch (error) {
          if (isNotFound(error)) return null;
          throw storageError();
        }
        if (encrypted.length === 0) throw storageError();
        if (!safeStorage.isEncryptionAvailable()) throw storageError();
        try {
          const token = safeStorage.decryptString(encrypted);
          if (token === "") throw storageError();
          return token;
        } catch {
          throw storageError();
        }
      });
    },
    async clear() {
      await enqueue(async () => {
        try {
          await rm(file, { force: true });
        } catch {
          throw storageError();
        }
      });
    },
  };
}

function isSaveRequest(value: unknown): value is SaveServerTokenRequest {
  return (
    typeof value === "object" &&
    value !== null &&
    typeof (value as { token?: unknown }).token === "string" &&
    (value as { token: string }).token !== ""
  );
}

type TokenRedactor = { register(secret: string): void };

/**
 * トークンの保存・読み出し・消去のハンドラに共通する決まり。
 * どのハンドラも引数を読む前に送り元を確かめ、信頼しない送り元は throw で拒む。それ以外の失敗は
 * 種類・キー・参照番号に変え、Electron が元のエラーの文（パスや OS の文）を画面へ送らないようにする。
 */
export function registerServerTokenSaveIpc(
  ipcMain: IpcMainLike,
  trustedOrigin: string,
  store: ServerTokenStore,
  redactor: TokenRedactor,
): void {
  ipcMain.handle(SERVER_TOKEN_SAVE_CHANNEL, async (event, value): Promise<ServerTokenSaveReply> => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) throw new Error("untrusted IPC sender");
    try {
      if (!isSaveRequest(value)) throw storageError();
      redactor.register(value.token);
      await store.save(value.token);
      return { saved: true };
    } catch (error) {
      return { error: toUserError(error) };
    }
  });
}

export function registerServerTokenLoadIpc(
  ipcMain: IpcMainLike,
  trustedOrigin: string,
  store: ServerTokenStore,
  redactor: TokenRedactor,
): void {
  ipcMain.handle(SERVER_TOKEN_LOAD_CHANNEL, async (event): Promise<ServerTokenLoadReply> => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) throw new Error("untrusted IPC sender");
    try {
      const token = await store.load();
      if (token !== null) redactor.register(token);
      return { token };
    } catch (error) {
      return { error: toUserError(error) };
    }
  });
}

export function registerServerTokenClearIpc(
  ipcMain: IpcMainLike,
  trustedOrigin: string,
  store: ServerTokenStore,
): void {
  ipcMain.handle(SERVER_TOKEN_CLEAR_CHANNEL, async (event): Promise<ServerTokenClearReply> => {
    if (!isTrustedSender(event as IpcEventLike, trustedOrigin)) throw new Error("untrusted IPC sender");
    try {
      await store.clear();
      return { cleared: true };
    } catch (error) {
      return { error: toUserError(error) };
    }
  });
}
