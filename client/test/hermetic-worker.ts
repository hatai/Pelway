// 試験が作る Worker の中で、入口より先に動く前処理。process.env は受け取ったまま変えない。
import { tmpdir } from "node:os";
import { isolateRuntime } from "./hermetic-runtime";

// env を明示して HOME を省いた Worker には一時 HOME が伝わらないので、開発者のホームの代わりに一時ディレクトリの親を使う。
isolateRuntime(process.env["HOME"] ?? process.env["USERPROFILE"] ?? tmpdir());
