// mise run ael-check の本体（AEL で crate の境界を検査する）。
// Bun から ael を起動する。bash 経由だと、mise が入れた ael が bash の PATH に載らない
// Windows の環境があるため。ael が PATH に無ければ mise exec 経由で起動する（verify-plan.ts の cargo と同じ扱い）。
// AEL_NO_DAEMON=1: 検査のたびに常駐プロセスを残さない。
// PELWAY_AEL_SPEC_APPROVED: コミットしていない仕様の変更を、承認を得たあとだけ通す（mise.toml の ael-check 参照）。

const args = ["check", "--strict", ...(process.env.PELWAY_AEL_SPEC_APPROVED ? ["--allow-spec-edit"] : [])];
const env = { ...process.env, AEL_NO_DAEMON: "1" };
import { exitStatus } from "./lib/tool-cmd";

const cmd = Bun.which("ael") ? ["ael", ...args] : ["mise", "exec", "--", "ael", ...args];

try {
  const proc = Bun.spawn(cmd, { env, stdio: ["inherit", "inherit", "inherit"] });
  process.exit(exitStatus(await proc.exited));
} catch (err) {
  console.error(`ael を起動できない（${cmd.join(" ")}）: ${err}`);
  console.error("確かめ方: mise where github:0xff-ai/ael で導入先を見る（mise install で入らないときは mise.lock の windows-x64 を確認）");
  process.exit(1);
}
