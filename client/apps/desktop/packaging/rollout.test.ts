import { afterEach, beforeEach, expect, test } from "bun:test";
import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { createServer } from "node:http";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { readRolloutConfig, runRollout } from "./rollout";

const VERSION = "1.2.3";
const TAG = `desktop-v${VERSION}`;
const REPO = "hatai/Pelway";
const PUBLISHED_AT = "2026-12-31T00:00:00.000Z";
const windows = { name: "pelway-1.2.3-win-x86_64.exe", bytes: new TextEncoder().encode("windows artifact") };
const linux = { name: "pelway-1.2.3-linux-x86_64.AppImage", bytes: new TextEncoder().encode("linux artifact") };
const sha512 = (bytes: Uint8Array) => createHash("sha512").update(bytes).digest("base64");

type GeneratedManifest = {
  version: string;
  files: { url: string; sha512: string; size: number }[];
  path: string;
  sha512: string;
  releaseDate: string;
  stagingPercentage: number;
  releaseNotes?: string;
};

let root: string;
beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), "pelway-rollout-"));
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

function originalManifest(artifact: typeof windows, url = artifact.name, size = artifact.bytes.length): string {
  return [
    `version: ${VERSION}`,
    "files:",
    `  - url: ${url}`,
    `    sha512: ${sha512(artifact.bytes)}`,
    `    size: ${size}`,
    `path: ${artifact.name}`,
    `sha512: ${sha512(artifact.bytes)}`,
    "releaseDate: 2026-01-01T00:00:00.000Z",
    "releaseNotes: 元の manifest だけにある項目",
    "",
  ].join("\n");
}

/** GitHub Releases の読み取りだけを真似るサーバー。変更のメソッドは 405 で失敗させ、記録に残す。 */
async function fakeGitHub({
  draft = false,
  artifactBytes = {},
  windowsUrl = windows.name,
  linuxSize = linux.bytes.length,
  redirectAssets = false,
}: {
  draft?: boolean;
  artifactBytes?: Record<string, Uint8Array>;
  windowsUrl?: string;
  linuxSize?: number;
  redirectAssets?: boolean;
} = {}) {
  const requests: string[] = [];
  const authorizations: (string | undefined)[] = [];
  const payloads = new Map<string, Uint8Array>([
    ["1", new TextEncoder().encode(originalManifest(windows, windowsUrl))],
    ["2", new TextEncoder().encode(originalManifest(linux, linux.name, linuxSize))],
    ["3", artifactBytes[windows.name] ?? windows.bytes],
    ["4", artifactBytes[linux.name] ?? linux.bytes],
  ]);
  const server = createServer((request, response) => {
    const url = new URL(request.url ?? "/", "http://fake.invalid");
    requests.push(`${request.method} ${url.pathname}`);
    authorizations.push(request.headers.authorization);
    if (request.method !== "GET") {
      response.writeHead(405).end("mutation");
      return;
    }
    if (url.pathname === `/repos/${REPO}/releases/tags/${TAG}`) {
      response
        .writeHead(200, { "content-type": "application/json" })
        .end(JSON.stringify({ id: 42, draft, published_at: PUBLISHED_AT }));
      return;
    }
    if (url.pathname === `/repos/${REPO}/releases/42/assets`) {
      const asset = (id: string, name: string) => ({ id, name, url: `http://${request.headers.host}/assets/${id}` });
      response
        .writeHead(200, { "content-type": "application/json" })
        .end(
          JSON.stringify([
            asset("1", "latest.yml"),
            asset("2", "latest-linux.yml"),
            asset("3", windows.name),
            asset("4", linux.name),
          ]),
        );
      return;
    }
    const download = url.pathname.match(/^\/download\/(\d+)$/)?.[1];
    const id = url.pathname.match(/^\/assets\/(\d+)$/)?.[1] ?? download;
    const payload = id ? payloads.get(id) : undefined;
    if (payload && redirectAssets && !download && (id === "3" || id === "4")) {
      response.writeHead(302, { location: `/download/${id}` }).end();
    } else if (payload) response.writeHead(200).end(payload);
    else response.writeHead(404).end();
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  if (typeof address !== "object" || !address) throw new Error("偽の GitHub のポートを取れない");
  return {
    apiUrl: `http://127.0.0.1:${address.port}`,
    requests,
    authorizations,
    stop: () => new Promise<void>((resolve) => server.close(() => resolve())),
  };
}

function configFile(percentage: unknown): string {
  const file = join(root, "rollout.json");
  writeFileSync(file, JSON.stringify({ stagingPercentage: percentage }));
  return file;
}

function rolloutOptions(apiUrl: string, configPath: string) {
  return { apiUrl, repo: REPO, tag: TAG, configPath, outDir: join(root, "out"), fetchImpl: Bun.fetch };
}

async function runCli(apiUrl: string, outDir: string): Promise<{ status: unknown; stdout: string; stderr: string }> {
  const child = spawn("bun", [join(import.meta.dirname, "rollout.ts")], {
    env: {
      ...process.env,
      PELWAY_DESKTOP_GITHUB_API: apiUrl,
      PELWAY_DESKTOP_REPOSITORY: REPO,
      PELWAY_DESKTOP_TAG: TAG,
      PELWAY_DESKTOP_ROLLOUT_DIR: outDir,
    },
  });
  let stdout = "";
  let stderr = "";
  child.stdout.on("data", (chunk) => (stdout += String(chunk)));
  child.stderr.on("data", (chunk) => (stderr += String(chunk)));
  const status = await new Promise((resolve) => child.once("close", resolve));
  return { status, stdout, stderr };
}

function readGenerated(name: string): GeneratedManifest {
  return Bun.YAML.parse(readFileSync(join(root, "out", name), "utf8")) as GeneratedManifest;
}

test("main のファイルの割合を読み、検証した値だけから手元の manifest を作る", async () => {
  const github = await fakeGitHub();
  try {
    await runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)) });
    for (const [name, artifact] of [
      ["latest.yml", windows],
      ["latest-linux.yml", linux],
    ] as const) {
      const manifest = readGenerated(name);
      expect(manifest).toMatchObject({
        version: VERSION,
        path: artifact.name,
        sha512: sha512(artifact.bytes),
        releaseDate: PUBLISHED_AT,
        stagingPercentage: 20,
      });
      expect(manifest.files).toEqual([
        { url: artifact.name, sha512: sha512(artifact.bytes), size: artifact.bytes.length },
      ]);
      expect(manifest.releaseNotes).toBeUndefined();
      expect(readFileSync(join(root, "out", artifact.name))).toEqual(Buffer.from(artifact.bytes));
    }
    expect(github.requests.some((line) => line.startsWith("GET /repos/"))).toBe(true);
  } finally {
    await github.stop();
  }
});

test("割合を変えても、配布物の sha512 と大きさが変わらない", async () => {
  const github = await fakeGitHub();
  try {
    const config = configFile(10);
    await runRollout({ ...rolloutOptions(github.apiUrl, config) });
    const before = readGenerated("latest-linux.yml");
    writeFileSync(config, JSON.stringify({ stagingPercentage: 80 }));
    await runRollout({ ...rolloutOptions(github.apiUrl, config) });
    const after = readGenerated("latest-linux.yml");
    expect(after.stagingPercentage).toBe(80);
    expect(after.files).toEqual(before.files);
    expect(after.sha512).toBe(before.sha512);
  } finally {
    await github.stop();
  }
});

test("本体が元の sha512 と違うときは manifest を作らない", async () => {
  const changed = new TextEncoder().encode("WINDOWS ARTIFACT");
  const github = await fakeGitHub({ artifactBytes: { [windows.name]: changed } });
  try {
    await expect(runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)) })).rejects.toThrow("sha512");
  } finally {
    await github.stop();
  }
});

test("本体が元の大きさと違うときは manifest を作らない", async () => {
  const github = await fakeGitHub({ linuxSize: linux.bytes.length + 1 });
  try {
    await expect(runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)) })).rejects.toThrow("大きさ");
  } finally {
    await github.stop();
  }
});

test("公開した Release の添付を書き換えない", async () => {
  const github = await fakeGitHub();
  try {
    await runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)) });
    expect(github.requests.filter((line) => !line.startsWith("GET "))).toEqual([]);
  } finally {
    await github.stop();
  }
});

test("配布物の asset のリダイレクトをたどって manifest を作る", async () => {
  const github = await fakeGitHub({ redirectAssets: true });
  try {
    await runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)) });
    expect(readGenerated("latest-linux.yml").stagingPercentage).toBe(20);
  } finally {
    await github.stop();
  }
});

test("試験用の API には GitHub の token を送らない", async () => {
  const github = await fakeGitHub();
  try {
    await runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)), token: "secret-token" });
    expect(github.authorizations.length).toBeGreaterThan(0);
    expect(github.authorizations.every((value) => value === undefined)).toBe(true);
  } finally {
    await github.stop();
  }
});

test("出力先に残った固定名の一時ファイルを巻き込まない", async () => {
  const github = await fakeGitHub();
  try {
    const options = rolloutOptions(github.apiUrl, configFile(20));
    mkdirSync(options.outDir, { recursive: true });
    const stale = join(options.outDir, "latest.yml.tmp");
    writeFileSync(stale, "残った一時ファイル");
    await runRollout(options);
    expect(readFileSync(stale, "utf8")).toBe("残った一時ファイル");
  } finally {
    await github.stop();
  }
});

test("manifest のファイル名が配布物の置き場所の外を指すときは断る", async () => {
  const github = await fakeGitHub({ windowsUrl: "../evil.exe" });
  try {
    await expect(runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)) })).rejects.toThrow("ファイル名だけ");
  } finally {
    await github.stop();
  }
});

test("下書きの Release は対象にしない", async () => {
  const github = await fakeGitHub({ draft: true });
  try {
    await expect(runRollout({ ...rolloutOptions(github.apiUrl, configFile(20)) })).rejects.toThrow("下書き");
  } finally {
    await github.stop();
  }
});

test.each([0, 25, 100])("割合のファイルは 0〜100 の整数を読む: %d", (percentage) => {
  expect(readRolloutConfig(configFile(percentage))).toBe(percentage);
});

test.each([-1, 101, 12.5, "20", null, undefined])("割合のファイルは 0〜100 の整数以外を断る: %s", (percentage) => {
  expect(() => readRolloutConfig(configFile(percentage))).toThrow("stagingPercentage");
});

test("CLI は main のファイルの割合を手元の manifest に書く", async () => {
  const github = await fakeGitHub();
  try {
    const result = await runCli(github.apiUrl, join(root, "cli-out"));
    const expected = readRolloutConfig(join(import.meta.dirname, "..", "rollout.json"));
    expect(result.status).toBe(0);
    expect(result.stdout).toContain(`stagingPercentage=${expected}`);
    expect(result.stdout).toContain("書き換えていない");
    const manifest = Bun.YAML.parse(
      readFileSync(join(root, "cli-out", "latest-linux.yml"), "utf8"),
    ) as GeneratedManifest;
    expect(manifest.stagingPercentage).toBe(expected);
  } finally {
    await github.stop();
  }
});

test("CLI は本体を変えたときは 0 以外で終わる", async () => {
  const github = await fakeGitHub({ artifactBytes: { [linux.name]: new TextEncoder().encode("broken artifact") } });
  try {
    const result = await runCli(github.apiUrl, join(root, "cli-out"));
    expect(result.status).not.toBe(0);
    expect(result.stderr).toContain("desktop:rollout");
  } finally {
    await github.stop();
  }
});

test("CLI は大きさだけが元と違うときも 0 以外で終わり、出力を作らない", async () => {
  const github = await fakeGitHub({ linuxSize: linux.bytes.length + 1 });
  const outDir = join(root, "cli-size-out");
  try {
    const result = await runCli(github.apiUrl, outDir);
    expect(result.status).not.toBe(0);
    expect(result.stderr).toContain("大きさ");
    expect(result.stderr).not.toContain("sha512 と違う");
    expect(existsSync(join(outDir, "latest-linux.yml"))).toBe(false);
  } finally {
    await github.stop();
  }
});
