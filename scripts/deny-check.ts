// mise run deny-check の本体（cargo-deny）。bash を介さず Bun から起動する（Windows の bash は WSL に解決されるため）。
// 設定は deny.toml と deny-warn.toml。例外の足し方は docs/dev-environment.md の「cargo-deny」節。
import { exitStatus, toolCmd } from "./lib/tool-cmd";
import { extractWarnings } from "./deny-warn-extract";

// 第1段（ゲート）: vulnerability・yanked・ライセンス・bans（wildcards）・sources は失敗。
const gate = Bun.spawnSync(toolCmd("cargo", "deny", "check"), { stdout: "inherit", stderr: "inherit" });
if (gate.exitCode !== 0) process.exit(exitStatus(gate.exitCode));

// 第2段（警告の表示）: unmaintained / unsound。deny.toml では none（ゲートを失敗させない）なので、
// deny-warn.toml で all として検出だけ行い、結果を警告として表示して終了コード 0 で終える
// （cargo-deny 0.22.3 に警告レベルの設定が無いための代替。Issue #168 の受け入れ条件）。
// deny.toml の ignore に載った既知の勧告は毎回警告に出る（deny.toml が台帳）。
// 新規のものが出たら、deny.toml の ignore に理由とフォロー Issue 番号を添えて登録するか依存を更新する。
// scripts/tests/deny-warn-extract.test.sh が cargo-deny の実際の出力を写した固定サンプルで抽出を確かめる。
const warn = Bun.spawnSync(toolCmd("cargo", "deny", "--config", "deny-warn.toml", "check", "advisories"), {
  stdout: "pipe",
  stderr: "pipe",
});
const text = new TextDecoder().decode(warn.stdout) + new TextDecoder().decode(warn.stderr);
const warnings = extractWarnings(text);
if (warnings.length > 0) {
  console.error("warning: unmaintained / unsound の advisory があります（検査は失敗しません）:");
  for (const w of warnings) console.error(w);
}
