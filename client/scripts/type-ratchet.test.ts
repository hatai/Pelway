import { describe, expect, test } from "bun:test";
import { spawn, spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  applyImprovements,
  compareBaseline,
  parseDiagnostics,
  readBaselineFile,
  runTypeRatchet,
  writeBaselineFile,
  type Baseline,
  type CheckResult,
  type RatchetIo,
} from "./type-ratchet";
import { fifoTest, flockSymlinkTest, flockTest, posixTest, symlinkTest } from "../test/platform";

const TS4111 =
  "apps/desktop/src/main/index.ts(17,63): error TS4111: Property 'ELECTRON_RENDERER_URL' comes from an index signature, so it must be accessed with ['ELECTRON_RENDERER_URL'].";

function result(stdout: string, status = stdout.length === 0 ? 0 : 1, stderr = ""): CheckResult {
  return { status, stdout, stderr };
}

function io(baseline: Baseline, checks: Record<string, CheckResult>) {
  const writes: string[] = [];
  const errors: string[] = [];
  const io: RatchetIo = {
    readBaseline: () => `${JSON.stringify(baseline, null, 2)}\n`,
    writeBaseline: (text) => writes.push(text),
    check: (option) => checks[option] ?? result("", 0),
    out: () => {},
    err: (message) => errors.push(message),
  };
  return { io, writes, errors };
}

describe("parseDiagnostics", () => {
  test("stdout の診断行だけを数え、同一行は 1 件にする", () => {
    const diagnostics = parseDiagnostics(`${TS4111}\n${TS4111}\n`);
    expect(diagnostics).toHaveLength(1);
    expect(diagnostics[0]?.file).toBe("apps/desktop/src/main/index.ts");
  });

  test("Windows 形式の区切りを client/ からの相対パスに揃える", () => {
    const line =
      "apps\\desktop\\src\\main\\index.ts(17,63): error TS4111: Property 'ELECTRON_RENDERER_URL' comes from an index signature.";
    expect(parseDiagnostics(`${line}\n`)[0]?.file).toBe("apps/desktop/src/main/index.ts");
  });

  test("stderr の要約のような形式外の stdout は受け付けない", () => {
    expect(() => parseDiagnostics("Found 1 error in 1 file\n")).toThrow("bun check の stdout の形式");
  });

  test("診断に続く字下げ行は続きのメッセージとして読み飛ばす", () => {
    const multiline = `${TS4111}\n  Type 'undefined' is not assignable to type 'string'.\n`;
    expect(parseDiagnostics(multiline)).toHaveLength(1);
  });

  test("GitHub Actions の注釈行は tsc 形式の重複として読み飛ばす", () => {
    const annotation =
      "::error file=client/apps/desktop/src/main/index.ts,line=17,col=63,endLine=17,endColumn=84,title=TS4111::Property 'ELECTRON_RENDERER_URL' comes from an index signature, so it must be accessed with ['ELECTRON_RENDERER_URL'].";
    expect(parseDiagnostics(`${TS4111}\n${annotation}\n`)).toHaveLength(1);
  });

  test("GitHub Actions の注釈行だけでは診断件数にしない", () => {
    const annotation =
      "::error file=client/apps/desktop/src/main/index.ts,line=17,col=63,endLine=17,endColumn=84,title=TS4111::Property 'ELECTRON_RENDERER_URL' comes from an index signature, so it must be accessed with ['ELECTRON_RENDERER_URL'].";
    expect(parseDiagnostics(`${annotation}\n`)).toHaveLength(0);
  });
});

describe("compareBaseline", () => {
  test("基準値より増えた診断を悪化として返す", () => {
    const comparison = compareBaseline(
      { noPropertyAccessFromIndexSignature: { "a.ts": 1 } },
      { noPropertyAccessFromIndexSignature: { "a.ts": 2 } },
    );
    expect(comparison.regressions).toEqual([
      { option: "noPropertyAccessFromIndexSignature", file: "a.ts", baseline: 1, current: 2 },
    ]);
    expect(comparison.improvements).toEqual([]);
  });

  test("基準値より減った診断を改善として返す", () => {
    const comparison = compareBaseline(
      { noPropertyAccessFromIndexSignature: { "a.ts": 1 } },
      { noPropertyAccessFromIndexSignature: {} },
    );
    expect(comparison.improvements).toEqual([
      { option: "noPropertyAccessFromIndexSignature", file: "a.ts", baseline: 1, current: 0 },
    ]);
  });
});

describe("applyImprovements", () => {
  test("改善分だけを下げ、悪化した新規ファイルを書かない", () => {
    const next = applyImprovements(
      { noPropertyAccessFromIndexSignature: { "a.ts": 2, "b.ts": 1 } },
      { noPropertyAccessFromIndexSignature: { "a.ts": 1, "c.ts": 3 } },
    );
    expect(next).toEqual({ noPropertyAccessFromIndexSignature: { "a.ts": 1 } });
  });
});

describe("runTypeRatchet", () => {
  test("検査で増えていたら失敗し、基準値を書かない", () => {
    const harness = io(
      { noPropertyAccessFromIndexSignature: { "apps/desktop/src/main/index.ts": 1 } },
      { noPropertyAccessFromIndexSignature: result(`${TS4111}\n${TS4111.replace("(17,63)", "(18,63)")}\n`) },
    );
    expect(runTypeRatchet([], harness.io)).toBe(1);
    expect(harness.writes).toEqual([]);
  });

  test("検査で減っていても更新するまでは失敗し、基準値を書かない", () => {
    const harness = io(
      { noPropertyAccessFromIndexSignature: { "apps/desktop/src/main/index.ts": 1 } },
      { noPropertyAccessFromIndexSignature: result("") },
    );
    expect(runTypeRatchet([], harness.io)).toBe(1);
    expect(harness.writes).toEqual([]);
  });

  test("更新は改善分だけを書き、悪化が無ければ成功する", () => {
    const harness = io(
      { noPropertyAccessFromIndexSignature: { "apps/desktop/src/main/index.ts": 1 } },
      { noPropertyAccessFromIndexSignature: result("") },
    );
    expect(runTypeRatchet(["--write"], harness.io)).toBe(0);
    expect(JSON.parse(harness.writes[0] ?? "")).toEqual({ noPropertyAccessFromIndexSignature: {} });
  });

  test("更新は悪化分を書かず、改善を書いても悪化が残れば失敗する", () => {
    const second = TS4111.replace("apps/desktop/src/main/index.ts", "apps/desktop/src/main/other.ts");
    const harness = io(
      { noPropertyAccessFromIndexSignature: { "apps/desktop/src/main/index.ts": 2 } },
      { noPropertyAccessFromIndexSignature: result(`${TS4111}\n${second}\n`) },
    );
    expect(runTypeRatchet(["--write"], harness.io)).toBe(1);
    expect(JSON.parse(harness.writes[0] ?? "")).toEqual({
      noPropertyAccessFromIndexSignature: { "apps/desktop/src/main/index.ts": 1 },
    });
  });

  test("--add は現在 1 件以上あるオプションを現在値で追加する", () => {
    const harness = io({}, { noPropertyAccessFromIndexSignature: result(`${TS4111}\n`) });
    expect(runTypeRatchet(["--add=noPropertyAccessFromIndexSignature"], harness.io)).toBe(0);
    expect(JSON.parse(harness.writes[0] ?? "")).toEqual({
      noPropertyAccessFromIndexSignature: { "apps/desktop/src/main/index.ts": 1 },
    });
  });

  test("--add は現在 0 件のオプションを拒否し、基準値を書かない", () => {
    const harness = io({}, { noUnusedLocals: result("") });
    expect(runTypeRatchet(["--add=noUnusedLocals"], harness.io)).toBe(1);
    expect(harness.writes).toEqual([]);
    expect(harness.errors.join("\n")).toContain("0 件");
  });

  test("検査器が診断を出さずに失敗したときは fail closed にする", () => {
    const harness = io(
      { noPropertyAccessFromIndexSignature: {} },
      { noPropertyAccessFromIndexSignature: result("", 2, "unknown option") },
    );
    expect(runTypeRatchet([], harness.io)).toBe(1);
    expect(harness.writes).toEqual([]);
  });

  test.each([
    ["検査", []],
    ["更新", ["--write"]],
  ])("終了コード 1 で stdout が空のときは%sでも fail closed にする", (_label, args) => {
    const harness = io(
      { noPropertyAccessFromIndexSignature: {} },
      { noPropertyAccessFromIndexSignature: result("", 1) },
    );
    expect(runTypeRatchet(args, harness.io)).toBe(1);
    expect(harness.writes).toEqual([]);
    expect(harness.errors.join("\n")).toContain("診断を出さずに失敗");
  });

  test.each([
    ["検査", []],
    ["更新", ["--write"]],
  ])("終了コード 1 で GitHub Actions の注釈だけのときは%sでも fail closed にする", (_label, args) => {
    const annotation =
      "::error file=client/apps/desktop/src/main/index.ts,line=17,col=63,endLine=17,endColumn=84,title=TS4111::Property 'ELECTRON_RENDERER_URL' comes from an index signature.";
    const harness = io(
      { noPropertyAccessFromIndexSignature: {} },
      { noPropertyAccessFromIndexSignature: result(`${annotation}\n`, 1) },
    );
    expect(runTypeRatchet(args, harness.io)).toBe(1);
    expect(harness.writes).toEqual([]);
    expect(harness.errors.join("\n")).toContain("診断を出さずに失敗");
  });
});

function tempProject() {
  const root = mkdtempSync(join(tmpdir(), "type-ratchet-"));
  const project = join(root, "client");
  mkdirSync(project);
  return {
    root,
    project,
    baseline: join(project, "type-ratchet-baseline.json"),
    outside: join(root, "outside.json"),
  };
}

describe("baseline file IO", () => {
  function waitForOutput(child: ReturnType<typeof spawn>, text: string): Promise<void> {
    return new Promise((resolve, reject) => {
      let output = "";
      child.stdout?.setEncoding("utf8");
      child.stdout?.on("data", (chunk: string) => {
        output += chunk;
        if (output.includes(text)) resolve();
      });
      child.on("error", reject);
      child.on("exit", (code) => reject(new Error(`子プロセスが先に終わりました: ${code ?? "不明"}`)));
    });
  }

  function waitForClose(child: ReturnType<typeof spawn>): Promise<number | null> {
    if (child.exitCode !== null || child.signalCode !== null) return Promise.resolve(child.exitCode);
    return new Promise((resolve, reject) => {
      child.on("error", reject);
      child.on("close", (code) => resolve(code));
    });
  }

  async function stopChild(child: ReturnType<typeof spawn> | undefined): Promise<void> {
    if (child === undefined) return;
    if (child.exitCode === null && child.signalCode === null) child.kill("SIGKILL");
    await waitForClose(child);
  }

  flockTest("通常ファイルを読み、同じディレクトリの一時ファイルから置き換える", () => {
    const paths = tempProject();
    try {
      writeFileSync(paths.baseline, '{\n  "old": {}\n}\n');
      expect(readBaselineFile(paths.baseline)).toBe('{\n  "old": {}\n}\n');
      writeBaselineFile(paths.baseline, '{\n  "new": {}\n}\n', '{\n  "old": {}\n}\n');
      expect(readFileSync(paths.baseline, "utf8")).toBe('{\n  "new": {}\n}\n');
      expect(lstatSync(paths.baseline).isFile()).toBe(true);
      expect(readdirSync(paths.project).sort()).toEqual([
        "type-ratchet-baseline.json",
        "type-ratchet-baseline.json.lock",
      ]);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  symlinkTest("読み取りはシンボリックリンクを拒否し、リンク先を読まない", () => {
    const paths = tempProject();
    try {
      const original = '{\n  "outside": {}\n}\n';
      writeFileSync(paths.outside, original);
      symlinkSync(paths.outside, paths.baseline);
      expect(() => readBaselineFile(paths.baseline)).toThrow("通常ファイル");
      expect(readFileSync(paths.outside, "utf8")).toBe(original);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  symlinkTest("O_NOFOLLOW がない環境（Windows）では lstat で確かめてから読み、シンボリックリンクは拒否する", () => {
    const paths = tempProject();
    try {
      writeFileSync(paths.outside, '{\n  "outside": {}\n}\n');
      writeFileSync(paths.baseline, '{\n  "old": {}\n}\n');
      const script = `
        import { constants } from "node:fs";
        import { readBaselineFile } from "./type-ratchet.ts";
        constants.O_NOFOLLOW = undefined;
        const regular = readBaselineFile(${JSON.stringify(paths.baseline)});
        if (!regular.includes('"old"')) process.exit(1);
        rmSync(${JSON.stringify(paths.baseline)});
        symlinkSync(${JSON.stringify(paths.outside)}, ${JSON.stringify(paths.baseline)});
        try {
          readBaselineFile(${JSON.stringify(paths.baseline)});
          process.exit(2);
        } catch (error) {
          process.exit(String(error).includes("通常ファイル") ? 0 : 3);
        }
      `;
      const child = spawnSync("bun", ["-e", `import { rmSync, symlinkSync } from "node:fs";\n${script}`], {
        cwd: import.meta.dirname,
        encoding: "utf8",
      });
      expect(child.stderr).toBe("");
      expect(child.status).toBe(0);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  fifoTest("読み取りは名前付きパイプを拒否する", () => {
    const paths = tempProject();
    try {
      const mkfifo = spawnSync("mkfifo", [paths.baseline]);
      expect(mkfifo.status).toBe(0);
      const script = `
        import { readBaselineFile } from "./type-ratchet.ts";
        try {
          readBaselineFile(${JSON.stringify(paths.baseline)});
          process.exit(1);
        } catch (error) {
          process.exit(String(error).includes("通常ファイル") ? 0 : 2);
        }
      `;
      const child = spawnSync("bun", ["-e", script], {
        cwd: import.meta.dirname,
        encoding: "utf8",
        timeout: 1000,
      });
      expect(child.status).toBe(0);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  fifoTest("通常ファイルの確認後に名前付きパイプへ変わっても待たずに拒否する", () => {
    const paths = tempProject();
    try {
      writeFileSync(paths.baseline, '{\n  "old": {}\n}\n');
      const script = `
        import { spawnSync } from "node:child_process";
        import { rmSync } from "node:fs";
        import { readBaselineFile } from "./type-ratchet.ts";
        try {
          readBaselineFile(${JSON.stringify(paths.baseline)}, () => {
            rmSync(${JSON.stringify(paths.baseline)}, { force: true });
            spawnSync("mkfifo", [${JSON.stringify(paths.baseline)}]);
          });
          process.exit(1);
        } catch (error) {
          process.exit(String(error).includes("通常ファイル") ? 0 : 2);
        }
      `;
      const child = spawnSync("bun", ["-e", script], {
        cwd: import.meta.dirname,
        encoding: "utf8",
        timeout: 1000,
      });
      expect(child.status).toBe(0);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  flockTest("読み取り後に基準値が変わった書き込みは上書きせず、先の変更を残す", () => {
    const paths = tempProject();
    try {
      const original = '{\n  "old": {}\n}\n';
      const first = '{\n  "first": {}\n}\n';
      const second = '{\n  "second": {}\n}\n';
      writeFileSync(paths.baseline, original);
      writeBaselineFile(paths.baseline, first, original);
      expect(() => writeBaselineFile(paths.baseline, second, original)).toThrow("もう一度実行");
      expect(readFileSync(paths.baseline, "utf8")).toBe(first);
      expect(readdirSync(paths.project).sort()).toEqual([
        "type-ratchet-baseline.json",
        "type-ratchet-baseline.json.lock",
      ]);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  flockTest("書き込みは flock の解除を待ってから進む", async () => {
    const paths = tempProject();
    const original = '{\n  "old": {}\n}\n';
    const next = '{\n  "new": {}\n}\n';
    const lockPath = `${paths.baseline}.lock`;
    const heldPath = `${paths.baseline}.held`;
    const releasePath = `${paths.baseline}.release`;
    const script = `
      import { writeBaselineFile } from "./type-ratchet.ts";
      console.log("ready");
      writeBaselineFile(${JSON.stringify(paths.baseline)}, ${JSON.stringify(next)}, ${JSON.stringify(original)});
    `;
    let child: ReturnType<typeof spawn> | undefined;
    let holder: ReturnType<typeof spawn> | undefined;
    try {
      writeFileSync(paths.baseline, original);
      holder = spawn("flock", ["-F", lockPath, "-c", `touch "$HELD"; while [ ! -e "$RELEASE" ]; do sleep 0.05; done`], {
        env: { ...process.env, HELD: heldPath, RELEASE: releasePath },
        stdio: "ignore",
      });
      for (let i = 0; i < 100 && !existsSync(heldPath); i++) {
        await new Promise((resolve) => setTimeout(resolve, 10));
      }
      expect(existsSync(heldPath)).toBe(true);
      child = spawn("bun", ["-e", script], { cwd: import.meta.dirname, stdio: ["ignore", "pipe", "pipe"] });
      await waitForOutput(child, "ready");
      await new Promise((resolve) => setTimeout(resolve, 150));
      expect(child.exitCode).toBeNull();
      expect(readFileSync(paths.baseline, "utf8")).toBe(original);
      const childClosed = waitForClose(child);
      const holderClosed = waitForClose(holder);
      writeFileSync(releasePath, "");
      expect(await childClosed).toBe(0);
      expect(await holderClosed).toBe(0);
      expect(readFileSync(paths.baseline, "utf8")).toBe(next);
    } finally {
      writeFileSync(releasePath, "");
      await stopChild(holder);
      await stopChild(child);
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  flockTest("照合から置き換えまで flock を保持し、先に確定した変更を残す", async () => {
    const paths = tempProject();
    const original = '{\n  "old": {}\n}\n';
    const first = '{\n  "first": {}\n}\n';
    const second = '{\n  "second": {}\n}\n';
    const insidePath = `${paths.baseline}.inside`;
    const releasePath = `${paths.baseline}.release`;
    const firstScript = `
      import { existsSync, writeFileSync } from "node:fs";
      import { writeBaselineFile } from "./type-ratchet.ts";
      writeBaselineFile(${JSON.stringify(paths.baseline)}, ${JSON.stringify(first)}, ${JSON.stringify(original)}, () => {
        writeFileSync(${JSON.stringify(insidePath)}, "");
        while (!existsSync(${JSON.stringify(releasePath)})) {
          Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 10);
        }
      });
    `;
    const secondScript = `
      import { writeBaselineFile } from "./type-ratchet.ts";
      console.log("ready");
      writeBaselineFile(${JSON.stringify(paths.baseline)}, ${JSON.stringify(second)}, ${JSON.stringify(original)});
    `;
    let firstChild: ReturnType<typeof spawn> | undefined;
    let secondChild: ReturnType<typeof spawn> | undefined;
    try {
      writeFileSync(paths.baseline, original);
      firstChild = spawn("bun", ["-e", firstScript], { cwd: import.meta.dirname, stdio: ["ignore", "pipe", "pipe"] });
      for (let i = 0; i < 100 && !existsSync(insidePath); i++) {
        await new Promise((resolve) => setTimeout(resolve, 10));
      }
      expect(existsSync(insidePath)).toBe(true);
      const probe = spawnSync("flock", ["-n", `${paths.baseline}.lock`, "-c", "true"]);
      expect(probe.status).not.toBe(0);
      secondChild = spawn("bun", ["-e", secondScript], { cwd: import.meta.dirname, stdio: ["ignore", "pipe", "pipe"] });
      await waitForOutput(secondChild, "ready");
      await new Promise((resolve) => setTimeout(resolve, 300));
      expect(secondChild.exitCode).toBeNull();
      expect(readFileSync(paths.baseline, "utf8")).toBe(original);
      const firstClosed = waitForClose(firstChild);
      const secondClosed = waitForClose(secondChild);
      writeFileSync(releasePath, "");
      expect(await firstClosed).toBe(0);
      expect(await secondClosed).toBe(1);
      expect(readFileSync(paths.baseline, "utf8")).toBe(first);
    } finally {
      writeFileSync(releasePath, "");
      await stopChild(firstChild);
      await stopChild(secondChild);
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  flockTest("ロックファイルが残っていても flock されていなければ書き込める", () => {
    const paths = tempProject();
    try {
      const original = '{\n  "old": {}\n}\n';
      writeFileSync(paths.baseline, original);
      writeFileSync(`${paths.baseline}.lock`, "interrupted\n");
      writeBaselineFile(paths.baseline, '{\n  "new": {}\n}\n', original);
      expect(readFileSync(paths.baseline, "utf8")).toBe('{\n  "new": {}\n}\n');
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  test("Windows では symlink がなくても書き込みを拒否し、ロックファイルを作らない", () => {
    const paths = tempProject();
    try {
      const original = '{\n  "old": {}\n}\n';
      const replacement = '{\n  "new": {}\n}\n';
      writeFileSync(paths.baseline, original);
      const script = `
        import { writeBaselineFile } from "./type-ratchet.ts";
        Object.defineProperty(process, "platform", { value: "win32" });
        try {
          writeBaselineFile(${JSON.stringify(paths.baseline)}, ${JSON.stringify(replacement)}, ${JSON.stringify(original)});
          process.exit(1);
        } catch (error) {
          process.exit(String(error).includes("Windows では基準値を書き込めません") ? 0 : 2);
        }
      `;
      const child = spawnSync("bun", ["-e", script], {
        cwd: import.meta.dirname,
        encoding: "utf8",
      });
      expect(child.stderr).toBe("");
      expect(child.status).toBe(0);
      expect(readFileSync(paths.baseline, "utf8")).toBe(original);
      expect(readdirSync(paths.project).sort()).toEqual(["type-ratchet-baseline.json"]);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });

  flockSymlinkTest("書き込みはシンボリックリンクを拒否し、リンク先と一時ファイルを残さない", () => {
    const paths = tempProject();
    try {
      const original = '{\n  "outside": {}\n}\n';
      writeFileSync(paths.outside, original);
      symlinkSync(paths.outside, paths.baseline);
      expect(() => writeBaselineFile(paths.baseline, '{\n  "new": {}\n}\n', original)).toThrow("通常ファイル");
      expect(readFileSync(paths.outside, "utf8")).toBe(original);
      expect(lstatSync(paths.baseline).isSymbolicLink()).toBe(true);
      expect(readdirSync(paths.project).sort()).toEqual([
        "type-ratchet-baseline.json",
        "type-ratchet-baseline.json.lock",
      ]);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });
});

describe("bun check の出力形式", () => {
  posixTest("エージェント環境でも --no-pretty を付けて tsc 形式を使う", () => {
    const paths = tempProject();
    try {
      const bin = join(paths.root, "bin");
      const scripts = join(paths.project, "scripts");
      const logPath = join(paths.root, "bun-args.log");
      mkdirSync(bin);
      mkdirSync(scripts);
      writeFileSync(
        join(bin, "bun"),
        `#!/bin/sh
printf '%s\n' "$@" > "$LOG"
case " $* " in
  *" --no-pretty "*) exit 0 ;;
  *) printf '<error kind="pretty">agent output</error>\n'; exit 1 ;;
esac
`,
      );
      chmodSync(join(bin, "bun"), 0o755);
      writeFileSync(
        join(scripts, "type-ratchet.ts"),
        readFileSync(join(import.meta.dirname, "type-ratchet.ts"), "utf8"),
      );
      writeFileSync(paths.baseline, '{\n  "noPropertyAccessFromIndexSignature": {}\n}\n');
      for (const key of ["AGENT", "CLAUDECODE", "REPL_ID"]) {
        const child = spawnSync("node", [join(scripts, "type-ratchet.ts")], {
          encoding: "utf8",
          env: { ...process.env, PATH: `${bin}:${process.env["PATH"] ?? ""}`, LOG: logPath, [key]: "1" },
        });
        expect(child.status).toBe(0);
      }
      expect(readFileSync(logPath, "utf8").trim().split("\n")).toEqual([
        "check",
        "--no-pretty",
        "--noPropertyAccessFromIndexSignature",
      ]);
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });
});

describe("import.meta.main の無い処理系", () => {
  test("直接動かすと検査をせずに成功で終わらず、原因を示して失敗する", () => {
    const paths = tempProject();
    try {
      const script = join(paths.project, "type-ratchet.ts");
      // import.meta.main を持たない処理系を、本体の先頭で消して再現する（import は巻き上げられるので先頭に足せる）。
      const source = readFileSync(join(import.meta.dirname, "type-ratchet.ts"), "utf8");
      writeFileSync(script, `delete (import.meta as { main?: boolean }).main;\n${source}`);
      const child = spawnSync("node", [script], { encoding: "utf8" });
      expect(child.error).toBeUndefined();
      expect(child.status).toBe(1);
      expect(child.stderr).toContain("には import.meta.main が無い");
    } finally {
      rmSync(paths.root, { recursive: true, force: true });
    }
  });
});

describe("mise の依存構造", () => {
  test("client:type-ratchet が bootstrap と client:verify の間に入り、verify-static から回る", () => {
    const mise = readFileSync(join(import.meta.dirname, "..", "..", "mise.toml"), "utf8");
    const ratchet =
      mise.match(/\[tasks\."client:type-ratchet"\]\n(?<body>[\s\S]*?)(?=\n\[tasks\.)/)?.groups?.["body"] ?? "";
    const verify = mise.match(/\[tasks\."client:verify"\]\n(?<body>[\s\S]*?)(?=\n\[tasks\.)/)?.groups?.["body"] ?? "";
    const verifyStatic =
      mise.match(/\[tasks\.verify-static\]\n(?<body>[\s\S]*?)(?=\n\[tasks\.)/)?.groups?.["body"] ?? "";
    expect(ratchet).toContain('depends = ["client:bootstrap"]');
    expect(verify).toContain('depends = ["client:type-ratchet"]');
    expect(verify).not.toContain("bun install --frozen-lockfile");
    expect(verifyStatic).toContain('"client:verify"');
  });
});
