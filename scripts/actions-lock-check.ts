// workflow の uses: と .github/workflows/actions.lock の照合（Issue #838）。
// arbitre（GitHub Actions 用 linter）の actions-lock / unpinned-uses / yaml-syntax を使う。
// --no-online で upstream への問い合わせをせず、--no-ignores で inline ignore を効かなくする。
// --config-file で repository・利用者の lint 設定を読ませず、--strict-exit で警告も失敗にする。
// 実行はカレントディレクトリの git プロジェクトが対象。bash を介さず Bun から起動する。
import { exitStatus, toolCmd } from "./lib/tool-cmd";

// 設定を読ませない空のファイル。Windows には /dev/null が無いので NUL を使う。
const nullConfig = process.platform === "win32" ? "NUL" : "/dev/null";

const r = Bun.spawnSync(
  toolCmd(
    "arbitre",
    "--select",
    "actions-lock,unpinned-uses,yaml-syntax",
    "--no-online",
    "--no-ignores",
    "--config-file",
    nullConfig,
    "--strict-exit",
    "--oneline",
  ),
  { stdout: "inherit", stderr: "inherit" },
);
process.exit(exitStatus(r.exitCode));
