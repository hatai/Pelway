// main のログの包み。秘密を伏せる処理をここ 1 か所に置く（ADR 0014 の「クラッシュとログ」）。
export { createFileLog, type Log } from "./file-log";
export { createRedactor, REDACTED, type Redactor } from "./redact";
