// main のログの包み。秘密を伏せる処理をここ 1 か所に置く（ADR 0014 の「クラッシュとログ」）。
export { createFileLog } from "./file-log";
export { createRedactor, REDACTED } from "./redact";
