import { afterEach, beforeEach, expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { beginStart } from "./start-attempts";

let dir: string;
beforeEach(() => (dir = mkdtempSync(join(tmpdir(), "pelway-start-"))));
afterEach(() => rmSync(dir, { recursive: true, force: true }));
const begin = () => beginStart(dir);

test("最初の起動と、きれいに終わった次の起動では、何も知らせない", () => {
  const first = begin();
  expect(first).toMatchObject({ previousUnclean: false, needsRecovery: false });
  first.succeeded();
  first.exited();
  expect(begin()).toMatchObject({ previousUnclean: false, needsRecovery: false });
});

test("起動できた後にきれいに終わらなければ次の起動で見分け、起動の失敗には数えない", () => {
  for (let index = 0; index < 4; index++) {
    const start = begin();
    expect(start).toMatchObject({ previousUnclean: index > 0, needsRecovery: false });
    start.succeeded();
  }
});

test("起動できる前に 3 回続けて終わると復旧を求め、一度起動できれば数え直す", () => {
  for (let index = 0; index < 3; index++) expect(begin().needsRecovery).toBe(false);
  const recovery = begin();
  expect(recovery).toMatchObject({ previousUnclean: true, needsRecovery: true });
  recovery.succeeded();
  expect(begin().needsRecovery).toBe(false);
});

test("画面を出せなかった起動は、窓を閉じて終わっても失敗に数え、異常終了とは知らせない", () => {
  for (let index = 0; index < 3; index++) {
    const start = begin();
    expect(start).toMatchObject({ previousUnclean: false, needsRecovery: false });
    start.failed();
    start.exited();
  }
  expect(begin()).toMatchObject({ previousUnclean: false, needsRecovery: true });
});

test("一度失敗しても、その後に画面を出せれば成功とし、成功した後の失敗は数えない", () => {
  for (let index = 0; index < 3; index++) begin();
  const start = begin();
  start.failed();
  start.succeeded();
  start.failed();
  start.exited();
  expect(begin()).toMatchObject({ previousUnclean: false, needsRecovery: false });
});

test("起動が終わる前に利用者が閉じても失敗に数えず、それまでの失敗の数も消さない", () => {
  for (let index = 0; index < 3; index++) begin().exited();
  expect(begin().needsRecovery).toBe(false);
  for (let index = 0; index < 2; index++) begin();
  begin().exited();
  expect(begin()).toMatchObject({ previousUnclean: false, needsRecovery: true });
});

test.each(["", "{", "null", '{"phase":"starting","failures":"many"}'])(
  "壊れた記録 %p では、初めての起動として扱う",
  (text) => {
    writeFileSync(join(dir, "start-attempts.json"), text);
    expect(begin()).toMatchObject({ previousUnclean: false, needsRecovery: false });
  },
);

test("記録を書けなくても起動を止めない", () => {
  expect(() => beginStart(join(dir, "無いフォルダ")).succeeded()).not.toThrow();
});
