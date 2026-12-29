// mise run shellcheck の本体（Issue #265・#621）。<root>/scripts 以下で 1 行目が #! で
// 始まり bash か sh を含むファイルを全部検査する。bash を介さず Bun から shellcheck を起動する
// （Windows の bash は WSL に解決されるため）。
//   - scripts/demo-check/*.sh: severity 既定（style 以上の指摘で失敗）。shebang の無いもの
//     （source される lib.sh）も含める
//   - それ以外: --severity=warning（info・style 級は対象にしない）。4 つずつに分けて並列に検査する
//     （並列数は CPU 数、最大 4）。--external-sources を付け、分け方で指摘が変わらないようにする
// 使い方: bun scripts/shellcheck.ts [<root>]（既定: カレントディレクトリ）
// 終了コード: 0 = 指摘 0 件、1 = 指摘あり、2 = 検査対象が無い
import { availableParallelism } from "node:os";
import { toolCmd } from "./lib/tool-cmd";

const root = process.argv[2] ?? ".";
process.chdir(root);

const DEMO = "scripts/demo-check/";
const SHEBANG = /^#!.*\b(bash|sh)\b/;
// SC2337 (pipefail 下で grep -q が早期終了し上流が SIGPIPE を受けるレース) は対象外。
// 0.12.0 で追加された指摘だが、対象パイプはいずれも小出力で、既存の意図的なイディオムとして残す。
const EXCLUDE = "--exclude=SC2337";

// dot: true で . 始まりのファイルも拾う（旧 find と同じ）。
const files = Array.from(new Bun.Glob("scripts/**/*").scanSync({ cwd: ".", onlyFiles: true, dot: true })).sort();

const demo: string[] = [];
const rest: string[] = [];
let demoNoShebang = 0;
for (const f of files) {
  const isDemo = f.startsWith(DEMO) && f.endsWith(".sh") && !f.slice(DEMO.length).includes("/");
  const first = (await Bun.file(f).text()).split("\n", 1)[0].replace(/\r$/, "");
  if (SHEBANG.test(first)) {
    (isDemo ? demo : rest).push(f);
  } else if (isDemo) {
    demo.push(f);
    demoNoShebang++;
  }
}

// shebang で拾った数（find の数え方と一致させる数）
const total = demo.length - demoNoShebang + rest.length;
if (total === 0) {
  console.error(`shellcheck: no bash/sh scripts found under ${root}/scripts`);
  process.exit(2);
}

const sc = toolCmd("shellcheck");
let rc = 0;

if (demo.length > 0) {
  const r = Bun.spawnSync([...sc, EXCLUDE, ...demo], { stdout: "inherit", stderr: "inherit" });
  if (r.exitCode !== 0) rc = 1;
}

if (rest.length > 0) {
  const chunks: string[][] = [];
  for (let i = 0; i < rest.length; i += 4) chunks.push(rest.slice(i, i + 4));
  const jobs = Math.min(availableParallelism(), 4);
  let next = 0;
  // 指摘は束ごとにまとめて出す（並列の出力を行の途中で混ぜない）。
  await Promise.all(
    Array.from({ length: jobs }, async () => {
      while (next < chunks.length) {
        const chunk = chunks[next++];
        const p = Bun.spawn([...sc, "--severity=warning", "--external-sources", EXCLUDE, ...chunk], {
          stdout: "pipe",
          stderr: "pipe",
        });
        const [out, err, code] = await Promise.all([
          new Response(p.stdout).text(),
          new Response(p.stderr).text(),
          p.exited,
        ]);
        const text = out + err;
        if (text.length > 0) process.stdout.write(text.endsWith("\n") ? text : `${text}\n`);
        if (code !== 0) rc = 1;
      }
    }),
  );
}

if (rc !== 0) {
  console.error(`shellcheck: findings above (${total} files checked)`);
  process.exit(1);
}
console.log(
  `shellcheck: ${total} files checked (bash/sh shebang; scripts/demo-check/*.sh: ${demo.length - demoNoShebang} at default severity, others: ${rest.length} at --severity=warning) + ${demoNoShebang} scripts/demo-check/*.sh without shebang at default severity, 0 findings`,
);
