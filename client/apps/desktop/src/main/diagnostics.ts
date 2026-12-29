// 診断情報の書き出し（ADR 0014 の「クラッシュとログ」）。zip を手元に作るだけで、外へは送らない。
import { readdir, readFile, writeFile } from "node:fs/promises";
import { join, relative, sep } from "node:path";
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

async function readFiles(root: string, prefix: string, extension: string): Promise<ZipEntry[]> {
  const found = await readdir(root, { recursive: true, withFileTypes: true }).catch((error: NodeJS.ErrnoException) => {
    if (error.code === "ENOENT") return [];
    throw error;
  });
  return Promise.all(
    found
      .filter((entry) => entry.isFile() && entry.name.endsWith(extension))
      .map((entry) => join(entry.parentPath, entry.name))
      .map(async (path) => ({
        name: `${prefix}/${relative(root, path).split(sep).join("/")}`,
        data: await readFile(path),
      })),
  );
}

/** ログは書くときにも伏せているが、書いた後に登録した値があるので、ここでもう一度伏せる。 */
export async function exportDiagnostics(options: DiagnosticsOptions): Promise<void> {
  const { redactor } = options;
  const logs = await readFiles(options.logDir, "logs", ".log");
  const dumps = await readFiles(options.dumpDir, "crash-dumps", ".dmp");
  const zip = await createZip([
    { name: "about.json", data: Buffer.from(redactor.redact(JSON.stringify(options.about, null, 2))) },
    ...logs.map(({ name, data }) => ({ name, data: Buffer.from(redactor.redact(Buffer.from(data).toString("utf8"))) })),
    ...dumps.map(({ name, data }) => ({ name, data: redactor.redactBytes(data) })),
  ]);
  await writeFile(options.destination, zip, { mode: 0o600 });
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
