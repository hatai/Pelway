// ビルド済みの pelway-demo-server を、試験ごとに空いているポートで動かす。
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";

const READY_LINE = /^pelway-demo-server ready addr=(127\.0\.0\.1:[0-9]+) (.*)$/;
// 外のサービスにも保存先にもつながない構成。違うときは、投稿を送る前に止める。
const EXPECTED_MODES = "llm=script store=memory mail=simulated";
// bun test の 1 件の期限（5 秒）より先に切れて、理由を出す。
const START_TIMEOUT_MS = 4_000;

export interface DemoServer {
  url: string;
  stop: () => Promise<void>;
}

export async function startDemoServer(binary: string): Promise<DemoServer> {
  const server = spawn(binary, [], {
    // 親の環境を継ぐと、LLM の鍵や DB の接続先が残っていたときに本物へつながる。
    env: { PELWAY_DEMO_BIND_ADDR: "127.0.0.1:0" },
    // サーバーは標準入力の EOF で終わる。試験が強制終了されても残らない。
    stdio: ["pipe", "pipe", "inherit"],
  });
  const closed = new Promise<void>((done) => server.once("close", () => done()));
  const stop = async () => {
    server.stdin.end();
    await closed;
  };

  let timer: ReturnType<typeof setTimeout> | undefined;
  const ready = new Promise<string>((resolve, reject) => {
    timer = setTimeout(() => reject(new Error("起動の行が時間内に出ない")), START_TIMEOUT_MS);
    server.once("error", reject);
    void closed.then(() => reject(new Error("起動の行を出す前に終わった")));
    createInterface({ input: server.stdout }).on("line", (line) => {
      const match = READY_LINE.exec(line);
      if (match === null) return;
      if (match[2]?.endsWith(` ${EXPECTED_MODES}`)) resolve(`http://${match[1]}`);
      else reject(new Error(`想定と違う構成で起動した: ${line}`));
    });
  });
  try {
    return { url: await ready, stop };
  } catch (error) {
    server.kill();
    throw error;
  } finally {
    clearTimeout(timer);
  }
}
