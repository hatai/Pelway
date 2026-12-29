// 診断情報の書き出し（ADR 0014 の「クラッシュとログ」）。zip を手元に作るだけで、外へは送らない。
import { randomUUID } from "node:crypto";
import { existsSync, readdirSync, readFileSync, type Dirent } from "node:fs";
import { rename, rm, writeFile } from "node:fs/promises";
import { dirname, join, relative, sep } from "node:path";
import { message, type Locale } from "@pelway/i18n";
import type { Log, Redactor } from "@pelway/logging";
import { toUserError, userErrorMessage } from "@pelway/user-errors";
import type { Dialog } from "electron";
import { createZip, type ZipEntry } from "./zip";

export interface DiagnosticsOptions {
  logDir: string;
  dumpDir: string;
  destination: string;
  redactor: Redactor;
  /** 版や OS など、調べるときに要る情報。 */
  about: Readonly<Record<string, string>>;
}

const isMissing = (error: unknown) => (error as NodeJS.ErrnoException).code === "ENOENT";

function listFiles(root: string): Dirent[] {
  try {
    return readdirSync(root, { recursive: true, withFileTypes: true });
  } catch (error) {
    if (!isMissing(error)) throw error;
    // フォルダがまだ無いか、列挙の途中で中のフォルダが移された。
    return existsSync(root) ? readdirSync(root, { recursive: true, withFileTypes: true }) : [];
  }
}

/** 列挙してから読むまでに、Crashpad や 2 つ目のプロセスがファイルを移すことがある。そのときは数え直す。 */
function readFiles(root: string, prefix: string, extension: string, attempts = 3): ZipEntry[] {
  const entries: ZipEntry[] = [];
  let hasMissed = false;
  for (const entry of listFiles(root)) {
    if (!entry.isFile() || !entry.name.endsWith(extension)) continue;
    const path = join(entry.parentPath, entry.name);
    try {
      entries.push({ name: `${prefix}/${relative(root, path).split(sep).join("/")}`, data: readFileSync(path) });
    } catch (error) {
      if (!isMissing(error)) throw error;
      hasMissed = true;
    }
  }
  return hasMissed && attempts > 1 ? readFiles(root, prefix, extension, attempts - 1) : entries;
}

/** 書き終えてから置き換える。途中で失敗しても前の zip は残る。前の zip の緩い権限も引き継がない（Windows では 0600 が効かず、
 * 保存先のフォルダの権限になる）。 */
async function replaceFile(destination: string, data: Uint8Array): Promise<void> {
  const temporary = join(dirname(destination), `.${randomUUID()}.tmp`);
  try {
    await writeFile(temporary, data, { mode: 0o600, flag: "wx" });
    await rename(temporary, destination);
  } catch (error) {
    await rm(temporary, { force: true });
    throw error;
  }
}

/** ログは書くときにも伏せているが、書いた後に登録した値があるので、ここでもう一度伏せる。 */
export async function exportDiagnostics(options: DiagnosticsOptions): Promise<void> {
  const { redactor } = options;
  const logs = readFiles(options.logDir, "logs", ".log");
  const dumps = readFiles(options.dumpDir, "crash-dumps", ".dmp");
  const zip = await createZip([
    { name: "about.json", data: Buffer.from(redactor.redact(JSON.stringify(options.about, null, 2))) },
    ...logs.map(({ name, data }) => ({ name, data: Buffer.from(redactor.redact(Buffer.from(data).toString("utf8"))) })),
    ...dumps.map(({ name, data }) => ({ name, data: redactor.redactBytes(data) })),
  ]);
  await replaceFile(options.destination, zip);
}

export interface SaveDiagnosticsOptions extends Omit<DiagnosticsOptions, "destination"> {
  dialog: Pick<Dialog, "showSaveDialog" | "showMessageBox">;
  locale: Locale;
  log: Log;
}

/** 保存先を聞いて書き出し、結果を伝える。取り消されたら何もしない。 */
export async function saveDiagnostics({ dialog, locale, log, ...options }: SaveDiagnosticsOptions): Promise<void> {
  const { canceled, filePath } = await dialog.showSaveDialog({
    title: message(locale, "diagnostics-export"),
    defaultPath: `pelway-diagnostics-${new Date().toISOString().slice(0, 10)}.zip`,
    filters: [{ name: "zip", extensions: ["zip"] }],
  });
  if (canceled) return;
  try {
    await exportDiagnostics({ ...options, destination: filePath });
    const text = message(locale, "diagnostics-exported");
    await dialog.showMessageBox({
      type: "info",
      message: text,
      detail: message(locale, "diagnostics-exported-detail"),
    });
  } catch (error) {
    log("error", "診断情報を書き出せませんでした", error);
    const text = message(locale, "diagnostics-failed");
    await dialog.showMessageBox({ type: "error", message: text, detail: userErrorMessage(locale, toUserError(error)) });
  }
}
