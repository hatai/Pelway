import { appendFileSync, mkdirSync, renameSync, statSync } from "node:fs";
import { join } from "node:path";
import { inspect } from "node:util";
import type { Redactor } from "./redact";

export type Log = (level: "info" | "warn" | "error", message: string, detail?: unknown) => void;

export interface FileLogOptions {
  dir: string;
  redactor: Redactor;
  maxBytes?: number;
  /** 書いている `main.log` を含む数。 */
  maxFiles?: number;
  /** 伏せた後の行を、ファイルのほかにも出す先。 */
  echo?: (line: string) => void;
}

/** ヘッダーの名前と値を同じ行に置く。伏せる処理は、名前から行の終わりまでを伏せるため。 */
const SINGLE_LINE = { compact: true, breakLength: Number.POSITIVE_INFINITY };

/** 秘密を伏せてから `main.log` に書く。古いものは `main.1.log`・`main.2.log`… と番号を送る。 */
export function createFileLog({ dir, redactor, maxBytes = 1024 * 1024, maxFiles = 5, echo }: FileLogOptions): Log {
  const file = (index: number) => join(dir, index === 0 ? "main.log" : `main.${index}.log`);
  return (level, message, detail) => {
    const text = detail === undefined ? message : `${message} ${inspect(detail, SINGLE_LINE)}`;
    // 続きの行を字下げし、ログの中身が別の記録の行に見えないようにする。
    const line = `${new Date().toISOString()} [${level}] ${redactor.redact(text).replace(/\r?\n/g, "\n  ")}\n`;
    echo?.(line.trimEnd());
    try {
      mkdirSync(dir, { recursive: true });
      const size = statSync(file(0), { throwIfNoEntry: false })?.size ?? 0;
      if (size > 0 && size + Buffer.byteLength(line) > maxBytes) {
        for (let index = maxFiles - 1; index > 0; index--) {
          if (statSync(file(index - 1), { throwIfNoEntry: false })) renameSync(file(index - 1), file(index));
        }
      }
      appendFileSync(file(0), line, { mode: 0o600 });
    } catch {
      // ディスクの不足などでログを書けなくても、アプリは動かし続ける。
    }
  };
}
