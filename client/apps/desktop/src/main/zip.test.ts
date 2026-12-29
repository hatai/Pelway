import { expect, test } from "bun:test";
import { createZip } from "./zip";
import { readZip } from "./zip-reader.fixture";

test("名前と中身を読み返せる zip を作る", async () => {
  const entries = [
    { name: "logs/main.log", data: Buffer.from("記録\n".repeat(100)) },
    { name: "crash-dumps/ダンプ.dmp", data: Buffer.from([0, 1, 255]) },
    { name: "空", data: Buffer.alloc(0) },
  ];
  const zip = await createZip(entries);
  expect(readZip(zip)).toEqual(new Map(entries.map(({ name, data }) => [name, data])));
  expect(zip.length).toBeLessThan(1000);
});
