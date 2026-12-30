import { describe, expect, mock, spyOn, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  IPC_INVOKE_CHANNELS,
  OPEN_LINK_CHANNEL,
  PREVIOUS_EXIT_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
} from "@pelway/contracts";
import {
  createServerTokenStore,
  registerServerTokenClearIpc,
  registerServerTokenLoadIpc,
  registerServerTokenSaveIpc,
  SERVER_TOKEN_FILE_NAME,
  type ServerTokenStore,
} from "./server-token";

const trusted = { senderFrame: { url: "pelway://app/index.html" } };
const untrusted = { senderFrame: { url: "https://evil.example/" } };

function fakeSafeStorage(available = true) {
  let encryptionAvailable = available;
  const encrypted: string[] = [];
  return {
    encrypted,
    setAvailable(value: boolean) {
      encryptionAvailable = value;
    },
    isEncryptionAvailable: () => encryptionAvailable,
    encryptString(text: string) {
      encrypted.push(text);
      return Buffer.from(text, "utf8").reverse();
    },
    decryptString(encryptedBuffer: Buffer) {
      return Buffer.from(encryptedBuffer).reverse().toString("utf8");
    },
  };
}

function temporaryDirectory() {
  const directory = mkdtempSync(join(tmpdir(), "pelway-server-token-test-"));
  return {
    directory,
    [Symbol.dispose]() {
      rmSync(directory, { recursive: true, force: true });
    },
  };
}

describe("トークンの保存ファイル", () => {
  test("safeStorage で暗号化して保存し、平文をファイルに残さない", async () => {
    using scratch = temporaryDirectory();
    const safeStorage = fakeSafeStorage();
    const store = createServerTokenStore(scratch.directory, safeStorage);
    const secret = "test-token-canary";
    const file = join(scratch.directory, SERVER_TOKEN_FILE_NAME);

    await store.save(secret);

    expect(safeStorage.encrypted).toEqual([secret]);
    expect(existsSync(file)).toBe(true);
    const bytes = readFileSync(file);
    expect(bytes.length).toBeGreaterThan(0);
    expect(bytes.toString("utf8")).not.toContain(secret);
    expect(bytes.equals(Buffer.from(secret, "utf8").reverse())).toBe(true);
  });

  test.skipIf(process.platform === "win32")("POSIX では保存ファイルの権限は owner だけにする", async () => {
    using scratch = temporaryDirectory();
    const store = createServerTokenStore(scratch.directory, fakeSafeStorage());

    await store.save("test-token-canary");

    expect(statSync(join(scratch.directory, SERVER_TOKEN_FILE_NAME)).mode & 0o777).toBe(0o600);
  });

  test("保存・読み出し・消去が往復する", async () => {
    using scratch = temporaryDirectory();
    const store = createServerTokenStore(scratch.directory, fakeSafeStorage());
    const secret = "test-token-roundtrip";
    const file = join(scratch.directory, SERVER_TOKEN_FILE_NAME);

    expect(await store.load()).toBeNull();
    await store.save(secret);
    expect(await store.load()).toBe(secret);
    await store.clear();
    expect(existsSync(file)).toBe(false);
    expect(await store.load()).toBeNull();
  });

  test("safeStorage.encryptString の失敗は、トークンの入った元の文を外へ出さない", async () => {
    using scratch = temporaryDirectory();
    const safeStorage = fakeSafeStorage();
    const secret = "test-token-canary";
    safeStorage.encryptString = () => {
      throw new Error(`cannot encrypt ${secret}`);
    };
    const store = createServerTokenStore(scratch.directory, safeStorage);

    await expect(store.save(secret)).rejects.toThrow(/^server token storage failed$/);
    expect(existsSync(join(scratch.directory, SERVER_TOKEN_FILE_NAME))).toBe(false);
  });

  test("safeStorage.isEncryptionAvailable() が偽なら保存を拒み、ファイルを作らない", async () => {
    using scratch = temporaryDirectory();
    const safeStorage = fakeSafeStorage(false);
    const store = createServerTokenStore(scratch.directory, safeStorage);

    await expect(store.save("test-token-canary")).rejects.toThrow();
    expect(safeStorage.encrypted).toEqual([]);
    expect(existsSync(join(scratch.directory, SERVER_TOKEN_FILE_NAME))).toBe(false);
  });

  test("暗号化に使えない状態では読み出しも拒み、壊れたファイルは不明な失敗にする", async () => {
    using scratch = temporaryDirectory();
    const safeStorage = fakeSafeStorage();
    const store = createServerTokenStore(scratch.directory, safeStorage);
    const file = join(scratch.directory, SERVER_TOKEN_FILE_NAME);
    await store.save("test-token-canary");

    safeStorage.setAvailable(false);
    await expect(store.load()).rejects.toThrow(/^server token storage failed$/);

    safeStorage.setAvailable(true);
    writeFileSync(file, Buffer.from("not encrypted by the test double"));
    safeStorage.decryptString = () => {
      throw new Error("backend cannot decrypt test-token-canary");
    };
    await expect(store.load()).rejects.toThrow(/^server token storage failed$/);
  });

  test("暗号化の結果が空なら保存せず不明な失敗にする", async () => {
    using scratch = temporaryDirectory();
    const safeStorage = fakeSafeStorage();
    const store = createServerTokenStore(scratch.directory, safeStorage);
    safeStorage.encryptString = () => Buffer.alloc(0);

    await expect(store.save("test-token-canary")).rejects.toThrow(/^server token storage failed$/);

    expect(existsSync(join(scratch.directory, SERVER_TOKEN_FILE_NAME))).toBe(false);
  });

  test("0 バイトや空文字へ復号されるファイルは不明な失敗にする", async () => {
    using scratch = temporaryDirectory();
    const safeStorage = fakeSafeStorage();
    const store = createServerTokenStore(scratch.directory, safeStorage);
    const file = join(scratch.directory, SERVER_TOKEN_FILE_NAME);

    writeFileSync(file, Buffer.alloc(0));
    await expect(store.load()).rejects.toThrow(/^server token storage failed$/);

    writeFileSync(file, Buffer.from("encrypted-bytes"));
    safeStorage.decryptString = () => "";
    await expect(store.load()).rejects.toThrow(/^server token storage failed$/);
  });

  test("保存のあとに受け付けた消去は、保存の残りを待ってからファイルを消す", async () => {
    using scratch = temporaryDirectory();
    const store = createServerTokenStore(scratch.directory, fakeSafeStorage());
    const file = join(scratch.directory, SERVER_TOKEN_FILE_NAME);

    const saving = store.save("test-token-roundtrip");
    const clearing = store.clear();
    await Promise.all([saving, clearing]);

    expect(existsSync(file)).toBe(false);
    expect(await store.load()).toBeNull();
  });
});

describe("トークンの IPC ハンドラ", () => {
  type Handler = (event: unknown, ...args: unknown[]) => Promise<unknown>;
  function register(store: ServerTokenStore, redactor: { register(secret: string): void } = { register() {} }) {
    const handlers = new Map<string, Handler>();
    const ipcMain = {
      handle: (channel: string, listener: (event: unknown, ...args: unknown[]) => unknown) =>
        void handlers.set(channel, listener as Handler),
    };
    registerServerTokenSaveIpc(ipcMain, "pelway://app", store, redactor);
    registerServerTokenLoadIpc(ipcMain, "pelway://app", store, redactor);
    registerServerTokenClearIpc(ipcMain, "pelway://app", store);
    return handlers;
  }
  function fakeStore() {
    return {
      save: mock(async (_token: string) => {}),
      load: mock(async () => null as string | null),
      clear: mock(async () => {}),
    };
  }

  test("宣言した 3 つのチャンネルで、保存・読み出し・消去を登録する", () => {
    const store = fakeStore();
    const handlers = register(store);

    expect(IPC_INVOKE_CHANNELS).toEqual([
      SERVER_CONFIG_CHANNEL,
      OPEN_LINK_CHANNEL,
      PREVIOUS_EXIT_CHANNEL,
      SERVER_TOKEN_SAVE_CHANNEL,
      SERVER_TOKEN_LOAD_CHANNEL,
      SERVER_TOKEN_CLEAR_CHANNEL,
    ]);
    expect([...handlers.keys()]).toEqual([
      SERVER_TOKEN_SAVE_CHANNEL,
      SERVER_TOKEN_LOAD_CHANNEL,
      SERVER_TOKEN_CLEAR_CHANNEL,
    ]);
  });

  test("信頼する送り元から、保存・読み出し・消去を実行する", async () => {
    const store = fakeStore();
    store.load.mockResolvedValue("test-token-roundtrip");
    const handlers = register(store);

    await expect(handlers.get(SERVER_TOKEN_SAVE_CHANNEL)!(trusted, { token: "test-token-roundtrip" })).resolves.toEqual(
      {
        saved: true,
      },
    );
    expect(store.save).toHaveBeenCalledWith("test-token-roundtrip");
    await expect(handlers.get(SERVER_TOKEN_LOAD_CHANNEL)!(trusted)).resolves.toEqual({ token: "test-token-roundtrip" });
    await expect(handlers.get(SERVER_TOKEN_CLEAR_CHANNEL)!(trusted)).resolves.toEqual({ cleared: true });
    expect(store.clear).toHaveBeenCalledTimes(1);
  });

  test("保存と読み出しで使うトークンを伏せ字の登録へ渡す", async () => {
    const store = fakeStore();
    store.load.mockResolvedValue("test-token-load");
    const registered: string[] = [];
    const handlers = register(store, { register: (secret) => void registered.push(secret) });

    await handlers.get(SERVER_TOKEN_SAVE_CHANNEL)!(trusted, { token: "test-token-save" });
    await handlers.get(SERVER_TOKEN_LOAD_CHANNEL)!(trusted);

    expect(registered).toEqual(["test-token-save", "test-token-load"]);
  });

  test("信頼しない送り元は拒み、store も引数も読まない", async () => {
    const store = fakeStore();
    const handlers = register(store);
    let readArgument = false;
    const guarded = {
      get token() {
        readArgument = true;
        throw new Error("argument was read");
      },
    };

    for (const channel of [SERVER_TOKEN_SAVE_CHANNEL, SERVER_TOKEN_LOAD_CHANNEL, SERVER_TOKEN_CLEAR_CHANNEL]) {
      await expect(handlers.get(channel)!(untrusted, guarded)).rejects.toThrow("untrusted IPC sender");
    }

    expect(readArgument).toBe(false);
    expect(store.save).not.toHaveBeenCalled();
    expect(store.load).not.toHaveBeenCalled();
    expect(store.clear).not.toHaveBeenCalled();
  });

  test("保存の引数が空文字列や文字列以外なら store に渡さず、構造化したエラーを返す", async () => {
    const store = fakeStore();
    const handlers = register(store);
    const save = handlers.get(SERVER_TOKEN_SAVE_CHANNEL)!;

    for (const argument of [undefined, null, {}, { token: "" }, { token: 42 }, "test-token-canary"]) {
      const reply = (await save(trusted, argument)) as { error?: { kind: string } };
      expect(reply.error?.kind).toBe("unknown");
    }
    expect(store.save).not.toHaveBeenCalled();
  });

  test("保存 IPC の成功と失敗で、ログにトークンを出さない", async () => {
    using scratch = temporaryDirectory();
    const safeStorage = fakeSafeStorage();
    const store = createServerTokenStore(scratch.directory, safeStorage);
    const handlers = register(store);
    const save = handlers.get(SERVER_TOKEN_SAVE_CHANNEL)!;
    const secret = "test-token-canary";
    const methods = ["log", "info", "warn", "error", "debug"] as const;
    const spies = methods.map((method) => spyOn(console, method).mockImplementation(() => undefined));

    try {
      await expect(save(trusted, { token: secret })).resolves.toEqual({ saved: true });
      safeStorage.encryptString = () => {
        throw new Error(`cannot encrypt ${secret}`);
      };
      await expect(save(trusted, { token: secret })).resolves.toEqual({
        error: { kind: "unknown", messageKey: "error.unknown", reference: "PW-UNKNOWN-ERR_TOKEN_STORAGE" },
      });

      const written = spies
        .flatMap((spy) => spy.mock.calls)
        .map((call) => Bun.inspect(call))
        .join("\n");
      expect(written).not.toContain(secret);
    } finally {
      for (const spy of spies) spy.mockRestore();
    }
  });

  test("保存の結果とエラーにトークンを出さない", async () => {
    const secret = "test-token-canary";
    const store = fakeStore();
    store.save.mockImplementation(async () => {
      throw Object.assign(new Error(`cannot write ${secret}`), { code: secret, status: secret });
    });
    const handlers = register(store);

    const reply = await handlers.get(SERVER_TOKEN_SAVE_CHANNEL)!(trusted, { token: secret });

    expect(JSON.stringify(reply)).not.toContain(secret);
    expect(reply).toEqual({
      error: { kind: "unknown", messageKey: "error.unknown", reference: "PW-UNKNOWN" },
    });
  });
});
