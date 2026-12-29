// 起動と終了の記録。きれいに終わらなかったことと、起動の失敗が続いていることを、次の起動で見分ける（ADR 0014）。
import { readFileSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";

/** 起動の失敗がこの回数続いたら、次は復旧の窓を出す。 */
const FAILURE_LIMIT = 3;

interface StartRecord {
  /** starting: 画面を出す前。running: 画面を出せた。exited: きれいに終わった。 */
  phase: "starting" | "running" | "exited";
  /** この起動より前に、続けて起動に失敗した回数。 */
  failures: number;
}

export interface StartAttempt {
  previousUnclean: boolean;
  needsRecovery: boolean;
  /** 画面を出せた。 */
  succeeded(): void;
  /** 画面を出せていない。この後 `succeeded` が来ないまま窓を閉じて終わったら、起動の失敗に数える。 */
  failed(): void;
  /** きれいに終わる。 */
  exited(): void;
}

function readRecord(path: string): StartRecord {
  try {
    const { phase, failures } = JSON.parse(readFileSync(path, "utf8")) as StartRecord;
    if (["starting", "running", "exited"].includes(phase) && Number.isInteger(failures)) return { phase, failures };
  } catch {
    // 初めての起動か、壊れた記録。
  }
  return { phase: "exited", failures: 0 };
}

export function beginStart(userDataDir: string): StartAttempt {
  const path = join(userDataDir, "start-attempts.json");
  const previous = readRecord(path);
  let record: StartRecord = {
    phase: "starting",
    failures: previous.failures + (previous.phase === "starting" ? 1 : 0),
  };
  let hasFailed = false;
  const write = (next: StartRecord) => {
    record = next;
    try {
      // 書いている途中で落ちても、前の記録か新しい記録のどちらかが残るようにする。
      writeFileSync(`${path}.tmp`, JSON.stringify(next));
      renameSync(`${path}.tmp`, path);
    } catch {
      // 記録を書けなくても、起動は止めない。
    }
  };
  write(record);
  return {
    previousUnclean: previous.phase !== "exited",
    needsRecovery: record.failures >= FAILURE_LIMIT,
    succeeded() {
      write({ phase: "running", failures: 0 });
    },
    failed() {
      hasFailed = true;
    },
    exited() {
      const isFailure = record.phase === "starting" && hasFailed;
      write({ phase: "exited", failures: record.failures + (isFailure ? 1 : 0) });
    },
  };
}
