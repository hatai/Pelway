// この worktree の開発版を止める（`mise run client:stop`）。
import { join } from "node:path";
import { openRegistry, registryPath, stopInstance } from "./dev-instance";

const worktree = join(import.meta.dirname, "../..");
try {
  const pids = await stopInstance(openRegistry(registryPath(process.env)), worktree);
  console.log(
    pids.length === 0
      ? "client:stop: この worktree の開発版は動いていません"
      : `client:stop: 止めました（PID ${pids.join(", ")}）`,
  );
} catch (error) {
  console.error(`client:stop: ${(error as Error).message}`);
  process.exit(1);
}
