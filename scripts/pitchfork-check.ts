// mise run pitchfork-check の本体。pitchfork.toml に見張り役 agent-watch（起動時に自動で起動する
// boot_start = true つき）と agent-worktree-prune が定義されていることを確かめる。
// TOML は bun の import で読む。/usr/bin/python3 に頼らないので Windows でも動く。
import config from "../pitchfork.toml";

const daemons = (config as { daemons?: Record<string, { boot_start?: unknown }> }).daemons ?? {};
let failed = false;
for (const name of ["agent-watch", "agent-worktree-prune"]) {
  if (!daemons[name]) {
    console.error(`pitchfork.toml に [daemons.${name}] がありません（docs/dev-environment.md 参照）`);
    failed = true;
  }
}
if (!failed && daemons["agent-watch"]?.boot_start !== true) {
  console.error("pitchfork.toml の [daemons.agent-watch] に boot_start = true がありません（docs/dev-environment.md の「pitchfork について」参照）");
  failed = true;
}
process.exit(failed ? 1 : 0);
