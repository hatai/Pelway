// 公開済み Release の配布物を読み、main の rollout.json の割合を入れた更新の manifest を手元に作る。
// Release の添付は読むだけで変えない。国内ホストが配る manifest の作り直しと同じ形を、偽の GitHub で確かめられるようにする。
import { createHash } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { basename, dirname, join } from "node:path";
import packageJson from "../package.json" with { type: "json" };

const UPDATE_MANIFESTS = ["latest.yml", "latest-linux.yml"] as const;

interface Release {
  id: number;
  draft: boolean;
  published_at: string | null;
}

interface ReleaseAsset {
  name?: unknown;
  url?: unknown;
}

interface ManifestFile {
  url: string;
  sha512: string;
  size: number;
}

interface UpdateManifest {
  version: string;
  files: ManifestFile[];
}

export interface RolloutOptions {
  apiUrl: string;
  repo: string;
  tag: string;
  configPath: string;
  outDir: string;
  token?: string | undefined;
  fetchImpl?: typeof fetch | undefined;
}

export interface RolloutResult {
  percentage: number;
  manifests: { name: string; path: string; files: ManifestFile[] }[];
}

/** 割合は main のこのファイルだけで決める。100 は electron-updater の既定と同じ全員配布。 */
export function readRolloutConfig(path: string): number {
  let parsed: unknown;
  try {
    parsed = JSON.parse(readFileSync(path, "utf8"));
  } catch (error) {
    throw new Error(`割合のファイル ${path} を読めない: ${(error as Error).message}`);
  }
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
    throw new Error(`${path} は stagingPercentage を持つ JSON にする`);
  }
  const percentage = (parsed as { stagingPercentage?: unknown }).stagingPercentage;
  if (!Number.isInteger(percentage) || (percentage as number) < 0 || (percentage as number) > 100) {
    throw new Error(`${path} の stagingPercentage は 0〜100 の整数にする`);
  }
  return percentage as number;
}

const sha512 = (bytes: Uint8Array) => createHash("sha512").update(bytes).digest("base64");

function assertInputs(repo: string, tag: string): void {
  if (!/^[^/\s]+\/[^/\s]+$/.test(repo)) throw new Error(`リポジトリは owner/repo の形にする: ${repo}`);
  if (!/^desktop-v\d+\.\d+\.\d+$/.test(tag)) throw new Error(`タグは desktop-vX.Y.Z の形にする: ${tag}`);
}

function canSendToken(url: string): boolean {
  try {
    const parsed = new URL(url);
    return parsed.origin === "https://api.github.com";
  } catch {
    return false;
  }
}

function headers(url: string, token: string | undefined, accept: string): Record<string, string> {
  return { accept, ...(token && canSendToken(url) ? { authorization: `Bearer ${token}` } : {}) };
}

async function fetchJson<T>(url: string, token: string | undefined, fetchImpl: typeof fetch): Promise<T> {
  const response = await fetchImpl(url, { headers: headers(url, token, "application/vnd.github+json") });
  if (!response.ok) throw new Error(`GitHub が ${response.status} を返した: ${url}`);
  return (await response.json()) as T;
}

function nextLink(link: string | null): string | undefined {
  return link?.match(/<([^>]+)>;\s*rel="next"/)?.[1];
}

async function listAssets(
  apiUrl: string,
  repo: string,
  release: Release,
  token: string | undefined,
  fetchImpl: typeof fetch,
) {
  const assets: { name: string; url: string }[] = [];
  let url: string | undefined = `${apiUrl}/repos/${repo}/releases/${release.id}/assets?per_page=100`;
  while (url) {
    const response = await fetchImpl(url, { headers: headers(url, token, "application/vnd.github+json") });
    if (!response.ok) throw new Error(`GitHub が ${response.status} を返した: ${url}`);
    const page = (await response.json()) as ReleaseAsset[];
    for (const asset of page) {
      if (typeof asset.name === "string" && typeof asset.url === "string")
        assets.push({ name: asset.name, url: asset.url });
    }
    url = nextLink(response.headers.get("link"));
  }
  return assets;
}

async function downloadAsset(
  asset: { name: string; url: string },
  token: string | undefined,
  fetchImpl: typeof fetch,
): Promise<Uint8Array> {
  let url = asset.url;
  for (let redirects = 0; redirects <= 10; redirects += 1) {
    const response = await fetchImpl(url, {
      headers: headers(url, token, "application/octet-stream"),
      redirect: "manual",
    });
    if (![301, 302, 303, 307, 308].includes(response.status)) {
      if (!response.ok) throw new Error(`${asset.name} を取れない: ${response.status}`);
      return new Uint8Array(await response.arrayBuffer());
    }
    const location = response.headers.get("location");
    if (!location) throw new Error(`${asset.name} のリダイレクト先が無い`);
    url = new URL(location, url).toString();
  }
  throw new Error(`${asset.name} のリダイレクトが多すぎる`);
}

function artifactName(manifestName: string, value: unknown): string {
  if (typeof value !== "string" || value.length === 0) throw new Error(`${manifestName} の files[].url は文字列にする`);
  if (value.includes("/") || value.includes("\\") || value.includes(":") || value.includes("..")) {
    throw new Error(`${manifestName} の ${value} はファイル名だけでなければならない`);
  }
  const extension = manifestName === "latest.yml" ? ".exe" : ".AppImage";
  if (!value.endsWith(extension)) throw new Error(`${manifestName} の ${value} は ${extension} でなければならない`);
  return value;
}

function parseUpdateManifest(name: string, text: string, expectedVersion: string): UpdateManifest {
  const parsed = Bun.YAML.parse(text) as { version?: unknown; files?: unknown };
  if (parsed.version !== expectedVersion)
    throw new Error(`${name} の版は ${expectedVersion} でなければならない: ${String(parsed.version)}`);
  if (!Array.isArray(parsed.files) || parsed.files.length === 0) throw new Error(`${name} に files が無い`);
  const files = parsed.files.map((entry) => {
    const file = entry as { url?: unknown; sha512?: unknown; size?: unknown };
    const url = artifactName(name, file.url);
    if (typeof file.sha512 !== "string" || file.sha512.length === 0)
      throw new Error(`${name} の ${url} に sha512 が無い`);
    if (!Number.isInteger(file.size) || (file.size as number) < 0)
      throw new Error(`${name} の ${url} の size が整数でない`);
    return { url, sha512: file.sha512, size: file.size as number };
  });
  return { version: parsed.version, files };
}

const quoted = (value: string) => JSON.stringify(value);

function renderManifest(manifest: UpdateManifest, releaseDate: string, percentage: number): string {
  const [first] = manifest.files;
  if (!first) throw new Error("manifest に files が無い");
  return [
    `version: ${quoted(manifest.version)}`,
    "files:",
    ...manifest.files.flatMap((file) => [
      `  - url: ${quoted(file.url)}`,
      `    sha512: ${quoted(file.sha512)}`,
      `    size: ${file.size}`,
    ]),
    `path: ${quoted(first.url)}`,
    `sha512: ${quoted(first.sha512)}`,
    `releaseDate: ${quoted(releaseDate)}`,
    `stagingPercentage: ${percentage}`,
    "",
  ].join("\n");
}

function writeAtomically(path: string, bytes: Uint8Array | string): void {
  // 並行実行や既存ファイルに左右されない一時領域に書き切ってから置き換える。
  const staging = mkdtempSync(join(dirname(path), `.${basename(path)}-`));
  try {
    const temporary = join(staging, basename(path));
    writeFileSync(temporary, bytes);
    renameSync(temporary, path);
  } finally {
    rmSync(staging, { recursive: true, force: true });
  }
}

/** 公開済み Release を読み、検証した配布物と同じ sha512/size だけを持つ manifest を outDir に作る。 */
export async function runRollout(options: RolloutOptions): Promise<RolloutResult> {
  const fetchImpl = options.fetchImpl ?? fetch;
  const apiUrl = options.apiUrl.replace(/\/$/, "");
  assertInputs(options.repo, options.tag);
  const percentage = readRolloutConfig(options.configPath);
  const expectedVersion = options.tag.slice("desktop-v".length);
  const release = await fetchJson<Release>(
    `${apiUrl}/repos/${options.repo}/releases/tags/${encodeURIComponent(options.tag)}`,
    options.token,
    fetchImpl,
  );
  if (release.draft) throw new Error(`${options.tag} は下書きの Release`);
  if (!release.published_at || Number.isNaN(Date.parse(release.published_at)))
    throw new Error(`${options.tag} に公開の日時が無い`);
  const assets = await listAssets(apiUrl, options.repo, release, options.token, fetchImpl);
  const byName = new Map(assets.map((asset) => [asset.name, asset]));
  const originals: { name: string; manifest: UpdateManifest }[] = [];
  const downloads = new Map<string, Uint8Array>();

  for (const name of UPDATE_MANIFESTS) {
    const asset = byName.get(name);
    if (!asset) throw new Error(`${options.tag} に ${name} が無い`);
    const text = new TextDecoder().decode(await downloadAsset(asset, options.token, fetchImpl));
    const manifest = parseUpdateManifest(name, text, expectedVersion);
    originals.push({ name, manifest });
    for (const file of manifest.files) {
      const artifact = byName.get(file.url);
      if (!artifact) throw new Error(`${options.tag} に配布物 ${file.url} が無い`);
      if (!downloads.has(file.url)) downloads.set(file.url, await downloadAsset(artifact, options.token, fetchImpl));
      const bytes = downloads.get(file.url);
      if (!bytes) throw new Error(`${file.url} を取れない`);
      const sizeMatches = bytes.length === file.size;
      const shaMatches = sha512(bytes) === file.sha512;
      if (!sizeMatches || !shaMatches) {
        const label = !sizeMatches && !shaMatches ? "大きさと sha512" : !sizeMatches ? "大きさ" : "sha512";
        throw new Error(`${file.url} が元の manifest の ${label} と違う`);
      }
    }
  }

  mkdirSync(options.outDir, { recursive: true });
  const manifests = [];
  for (const { name, manifest } of originals) {
    for (const file of manifest.files) {
      const bytes = downloads.get(file.url);
      if (!bytes) throw new Error(`${file.url} を取れない`);
      writeAtomically(join(options.outDir, file.url), bytes);
    }
    const rendered = renderManifest(manifest, release.published_at, percentage);
    const path = join(options.outDir, name);
    writeAtomically(path, rendered);
    manifests.push({ name, path, files: manifest.files });
  }
  return { percentage, manifests };
}

async function main(): Promise<void> {
  const desktop = join(import.meta.dirname, "..");
  const tag = process.env["PELWAY_DESKTOP_TAG"] ?? `desktop-v${packageJson.version}`;
  const result = await runRollout({
    apiUrl: process.env["PELWAY_DESKTOP_GITHUB_API"] ?? "https://api.github.com",
    repo: process.env["PELWAY_DESKTOP_REPOSITORY"] ?? process.env["GITHUB_REPOSITORY"] ?? "hatai/Pelway",
    tag,
    configPath: join(desktop, "rollout.json"),
    outDir: process.env["PELWAY_DESKTOP_ROLLOUT_DIR"] ?? join(desktop, "dist", "rollout", tag),
    token: process.env["GH_TOKEN"] ?? process.env["GITHUB_TOKEN"],
  });
  for (const manifest of result.manifests) {
    console.log(
      `${manifest.path}: stagingPercentage=${result.percentage}、${manifest.files.map((file) => file.url).join(", ")} の sha512 と大きさは元の manifest と同じ`,
    );
  }
  console.log("Release の添付は読み取りだけで、書き換えていない");
}

if (import.meta.main) {
  try {
    await main();
  } catch (error) {
    console.error(`desktop:rollout: ${(error as Error).message}`);
    process.exit(1);
  }
}
