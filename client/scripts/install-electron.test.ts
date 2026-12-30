import { expect, test } from "bun:test";
import { retryTransient } from "./install-electron";

/** @electron/get が投げる HTTPError と同じ形。 */
const httpError = (status: number) => Object.assign(new Error(`Response code ${status}`), { response: { status } });

/** 失敗を順に投げ、尽きたら成功する処理。 */
function failing(errors: Error[]) {
  const waits: number[] = [];
  let calls = 0;
  const run = () =>
    retryTransient(
      async () => {
        const error = errors[calls++];
        if (error) throw error;
        return "取れた";
      },
      async (ms) => void waits.push(ms),
    );
  return { run, waits, calls: () => calls };
}

test.each([429, 500, 503])("%d はやり直す", async (status) => {
  const target = failing([httpError(status), httpError(status)]);
  expect(await target.run()).toBe("取れた");
  expect(target.calls()).toBe(3);
  expect(target.waits[1]).toBeGreaterThan(target.waits[0] ?? Infinity);
});

test("一時的な失敗が続いても、限られた回数で失敗する", async () => {
  const target = failing(Array.from({ length: 100 }, () => httpError(503)));
  await expect(target.run()).rejects.toThrow("503");
  expect(target.calls()).toBe(4);
});

test.each([
  ["404", httpError(404)],
  ["403", httpError(403)],
  ["sha256 の不一致", new Error("Generated checksum did not match")],
])("%s はやり直さずに失敗する", async (_name, error) => {
  const target = failing([error]);
  await expect(target.run()).rejects.toBe(error);
  expect(target.calls()).toBe(1);
  expect(target.waits).toEqual([]);
});
