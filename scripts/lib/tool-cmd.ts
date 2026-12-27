// mise で入れたツールの実体（バイナリの絶対パス）を起動するコマンドの組み立て。
// mise のシムを名前で起動すると、Bun.spawn が渡す実行名を mise が読めず「not a valid shim」で
// 失敗することがあるため、`mise which` で実体を引いてそれを直接起動する。mise が無い・入っていないときは
// PATH の名前のまま起動する。Windows では mise が入れたツールが bash の PATH に載らないため、
// bash を介さず Bun から起動する。

// scripts/lib/ から 2 つ上がリポジトリのルート。mise which は上へ辿って設定を見つける。
const repoRoot = `${import.meta.dir}/../..`;

export const toolCmd = (name: string, ...args: string[]): string[] => {
  if (Bun.which("mise")) {
    const r = Bun.spawnSync(["mise", "which", name], { cwd: repoRoot, stdout: "pipe", stderr: "ignore" });
    const path = new TextDecoder().decode(r.stdout).trim();
    if (r.exitCode === 0 && path) return [path, ...args];
  }
  return [name, ...args];
};

// 子プロセスの終了コードを、そのまま process.exit に渡すための変換。シグナルで終わった子は
// 終了コードが null になり、process.exit(null) は 0（成功）になってしまう。null は失敗（1）に寄せる。
export const exitStatus = (code: number | null | undefined): number => code ?? 1;
