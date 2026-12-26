import { afterEach, describe, expect, test } from "bun:test";
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";
import { currentTarget, findCanaryBinary, probeLintSupport } from "./canary-bun";

const TARGET = "linux-x64";
const roots: string[] = [];

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

// client/node_modules/bun と、本体の包み @oven/bun-<OS> を置いた木を作る。
function makeTree() {
  const root = mkdtempSync(join(tmpdir(), "canary-bun-"));
  roots.push(root);
  const client = join(root, "client");
  mkdirSync(join(client, "node_modules", "bun"), { recursive: true });
  writeFileSync(join(client, "node_modules", "bun", "package.json"), '{"name":"bun"}');
  return { root, client };
}

function makeBinaryPackageIn(dir: string, target: string) {
  mkdirSync(join(dir, "bin"), { recursive: true });
  writeFileSync(join(dir, "package.json"), `{"name":"@oven/bun-${target}"}`);
  writeFileSync(join(dir, "bin", "bun"), "");
  return join(dir, "bin", "bun");
}

function copyWrapper(client: string) {
  mkdirSync(join(client, "scripts"), { recursive: true });
  const wrapper = join(client, "scripts", "canary-bun.ts");
  copyFileSync(join(import.meta.dirname, "canary-bun.ts"), wrapper);
  return wrapper;
}

function writeRecursiveFakeBinary(client: string, target: string, supportsLint: boolean, honorsNoScript: boolean) {
  const dir = join(client, "node_modules", "@oven", `bun-${target}`);
  mkdirSync(join(dir, "bin"), { recursive: true });
  writeFileSync(join(dir, "package.json"), `{"name":"@oven/bun-${target}"}`);
  const binary = join(dir, "bin", "bun");
  const countFile = join(client, "fake-count");
  const help = supportsLint ? 'echo "bun lint help"\n  exit 0' : `echo 'error: Script not found "lint"' >&2\n  exit 1`;
  const noScript = honorsNoScript ? 'echo "fake lint ok"\n  exit 0' : ":";
  writeFileSync(
    binary,
    `#!/bin/sh
if [ "$1" = "lint" ] && { [ "$2" = "--help" ] || [ "$3" = "--help" ]; }; then
  ${help}
fi
if [ "$1" = "lint" ] && [ "$2" = "--no-script" ]; then
  ${noScript}
fi
if [ "$1" = "lint" ]; then
  count=0
  if [ -f "$FAKE_COUNT" ]; then count=$(cat "$FAKE_COUNT"); fi
  count=$((count + 1))
  echo "$count" > "$FAKE_COUNT"
  if [ "$count" -lt 2 ]; then
    "$FAKE_NODE" "$FAKE_WRAPPER" lint
  fi
  exit 42
fi
exit 0
`,
    { mode: 0o755 },
  );
  return { binary, countFile };
}

function writeLintBehaviorBinary(client: string, target: string, lintCommands: string) {
  const dir = join(client, "node_modules", "@oven", `bun-${target}`);
  mkdirSync(join(dir, "bin"), { recursive: true });
  writeFileSync(join(dir, "package.json"), `{"name":"@oven/bun-${target}"}`);
  const binary = join(dir, "bin", "bun");
  writeFileSync(
    binary,
    `#!/bin/sh
if [ "$1" = "lint" ] && { [ "$2" = "--help" ] || [ "$3" = "--help" ]; }; then
  echo "bun lint help"
  exit 0
fi
if [ "$1" = "lint" ] && [ "$2" = "--no-script" ]; then
${lintCommands}
fi
exit 0
`,
    { mode: 0o755 },
  );
}

function runCopiedWrapper(client: string, wrapper: string, countFile: string) {
  return spawnSync("node", [wrapper, "lint"], {
    cwd: client,
    encoding: "utf8",
    env: {
      PATH: process.env["PATH"] ?? "",
      FAKE_COUNT: countFile,
      FAKE_NODE: "node",
      FAKE_WRAPPER: wrapper,
    },
    timeout: 10000,
    maxBuffer: 20 * 1024 * 1024,
  });
}

function readCount(path: string) {
  return existsSync(path) ? Number(readFileSync(path, "utf8").trim()) : 0;
}

function makeBinaryPackage(dir: string) {
  return makeBinaryPackageIn(dir, TARGET);
}

describe("findCanaryBinary", () => {
  test("client/node_modules の中の本体を返す", () => {
    const { client } = makeTree();
    makeBinaryPackage(join(client, "node_modules", "@oven", `bun-${TARGET}`));
    expect(findCanaryBinary(client, TARGET, "linux")).toEndWith(join("@oven", `bun-${TARGET}`, "bin", "bun"));
  });

  test("本体が client/node_modules の外（親の node_modules）にしか無いときは返さない", () => {
    const { root, client } = makeTree();
    makeBinaryPackage(join(root, "node_modules", "@oven", `bun-${TARGET}`));
    expect(findCanaryBinary(client, TARGET, "linux")).toBeUndefined();
  });

  test("client/node_modules の中の包みの bin が外を指すときは返さない", () => {
    const { root, client } = makeTree();
    // 包みは中に実体で置き（解決は中で成功する）、bin だけを外へ向ける。
    // Windows でも権限の要らないジャンクションで作る（POSIX では type は無視されシンボリックリンクになる）。
    const outsideBin = join(root, "outside", "bin");
    mkdirSync(outsideBin, { recursive: true });
    writeFileSync(join(outsideBin, "bun"), "");
    const pkg = join(client, "node_modules", "@oven", `bun-${TARGET}`);
    mkdirSync(pkg, { recursive: true });
    writeFileSync(join(pkg, "package.json"), `{"name":"@oven/bun-${TARGET}"}`);
    symlinkSync(outsideBin, join(pkg, "bin"), "junction");
    expect(findCanaryBinary(client, TARGET, "linux")).toBeUndefined();
  });

  test("client/node_modules が無いときは返さない", () => {
    const root = mkdtempSync(join(tmpdir(), "canary-bun-"));
    roots.push(root);
    expect(findCanaryBinary(join(root, "client"), TARGET, "linux")).toBeUndefined();
  });

  test("本体の包みがあっても bun の包みが無いときは返さない", () => {
    const { client } = makeTree();
    rmSync(join(client, "node_modules", "bun"), { recursive: true });
    makeBinaryPackage(join(client, "node_modules", "@oven", `bun-${TARGET}`));
    // bun の包みもある同じ形の木で本体が返ることは「client/node_modules の中の本体を返す」が確かめる。
    // 解決の結果はパスごとに覚えられるので、1 つの木で包みを足し引きして比べない。
    expect(existsSync(join(client, "node_modules", "@oven", `bun-${TARGET}`, "bin", "bun"))).toBe(true);
    expect(findCanaryBinary(client, TARGET, "linux")).toBeUndefined();
  });
});

describe("import.meta.main の無い処理系", () => {
  test("直接動かすと lint をせずに成功で終わらず、原因を示して失敗する", () => {
    const { client } = makeTree();
    const wrapper = copyWrapper(client);
    // import.meta.main を持たない処理系を、本体の先頭で消して再現する（import は巻き上げられるので先頭に足せる）。
    writeFileSync(wrapper, `delete (import.meta as { main?: boolean }).main;\n${readFileSync(wrapper, "utf8")}`);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("import.meta.main");
  });
});

describe("lint の再帰防止", () => {
  test("lint --no-script --help が失敗する本体では再帰させず、原因を示して exit 1 になる", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    const { countFile } = writeRecursiveFakeBinary(client, target, false, true);
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, countFile);

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("bun lint");
    expect(result.stderr).toContain("持たない");
    expect(readCount(countFile)).toBe(0);
  });

  test("lint を持つ本体では --no-script で script へ戻らず lint する", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    const { countFile } = writeRecursiveFakeBinary(client, target, true, true);
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, countFile);

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(0);
    expect(result.stdout).toContain("fake lint ok");
    expect(readCount(countFile)).toBe(0);
  });

  test("lint --no-script --help が通っても本体が script へ戻すときは再帰を止める", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    const { countFile } = writeRecursiveFakeBinary(client, target, true, false);
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, countFile);

    expect(result.error).toBeUndefined();
    expect(result.status).not.toBe(0);
    expect(result.stderr).toContain("package.json");
    expect(result.stderr).toContain("lint");
    expect(readCount(countFile)).toBe(1);
  });

  test("posix_spawn を含む script の起動失敗を exit 0 で返すときは exit 1 にする", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    writeLintBehaviorBinary(
      client,
      target,
      `  echo '$ echo child-ran' >&2
  echo 'error: Failed to run script lint:' >&2
  echo 'E2BIG: /usr/bin/bash: Argument list too long (posix_spawn())' >&2
  exit 0`,
    );
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("posix_spawn()");
    expect(result.stderr).toContain("script の起動失敗");
  });

  test("色付きの script の起動失敗を exit 0 で返すときは exit 1 にする", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    writeLintBehaviorBinary(
      client,
      target,
      `  printf '\\033[31merror\\033[0m: Failed to run script \\033[1mlint\\033[0m:\\n' >&2
  printf 'E2BIG: /usr/bin/bash: Argument list too long (posix_spawn())\\n' >&2
  exit 0`,
    );
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("\u001b[31merror");
    expect(result.stderr).toContain("script の起動失敗");
  });

  test("posix_spawn を含まない script の起動失敗を exit 0 で返すときは exit 1 にする", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    writeLintBehaviorBinary(
      client,
      target,
      `  echo 'error: Failed to run script lint: ENOENT: no such file or directory' >&2
  exit 0`,
    );
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("error: Failed to run script lint");
    expect(result.stderr).toContain("script の起動失敗");
  });

  test("無関係な stderr を出して成功するときは exit 0 のままにする", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    writeLintBehaviorBinary(
      client,
      target,
      `  echo 'warning: unrelated stderr (posix_spawn())' >&2
  echo 'fake lint ok'
  exit 0`,
    );
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(0);
    expect(result.stdout).toContain("fake lint ok");
    expect(result.stderr).toContain("warning: unrelated stderr (posix_spawn())");
    expect(result.stderr).not.toContain("script の起動失敗");
  });

  test("lint-extra の起動失敗の文言では成功を exit 0 のままにする", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    writeLintBehaviorBinary(
      client,
      target,
      `  echo 'error: Failed to run script lint-extra: ENOENT: no such file or directory' >&2
  echo 'fake lint ok'
  exit 0`,
    );
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(0);
    expect(result.stdout).toContain("fake lint ok");
    expect(result.stderr).toContain("lint-extra");
    expect(result.stderr).not.toContain("script の起動失敗");
  });

  test("1 MiB を超える無関係な stderr でも成功を exit 0 のままにする", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    writeLintBehaviorBinary(
      client,
      target,
      `  python3 -c 'import sys; sys.stderr.write("x" * (1024 * 1024 + 16) + "\\n")'
  echo 'fake lint ok'
  exit 0`,
    );
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(0);
    expect(result.stdout).toContain("fake lint ok");
    expect(result.stderr.length).toBeGreaterThan(1024 * 1024);
  });

  test("16 MiB を超える stderr で捕捉に失敗するときは成功でも exit 1 にする", () => {
    if (process.platform === "win32") return;
    const target = currentTarget();
    if (target === undefined) return;
    const { client } = makeTree();
    writeLintBehaviorBinary(
      client,
      target,
      `  python3 -c 'import sys; sys.stderr.write("x" * (16 * 1024 * 1024 + 16))'
  echo 'fake lint ok'
  exit 0`,
    );
    const wrapper = copyWrapper(client);

    const result = runCopiedWrapper(client, wrapper, join(client, "fake-count"));

    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    expect(result.stderr).toContain("canary-bun:");
    expect(result.stderr).toContain("実行に失敗した");
  });
});

describe("probeLintSupport", () => {
  test("timeout は lint が無い失敗と区別する", () => {
    if (process.platform === "win32") return;
    const root = mkdtempSync(join(tmpdir(), "canary-bun-probe-"));
    roots.push(root);
    const binary = join(root, "bun");
    writeFileSync(binary, "#!/bin/sh\nsleep 2\n", { mode: 0o755 });

    const probe = probeLintSupport(binary, root, 100);

    expect(probe.supported).toBe(false);
    expect(probe.timedOut).toBe(true);
  });
});
