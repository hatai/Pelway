import { expect, test } from "bun:test";
import type { ApproveRequest, DecisionListItem, TaskState } from "@pelway/contracts";

type Expect<T extends true> = T;
type IsNumber<T> = T extends number ? true : false;
type _CardVersionIsNumber = Expect<IsNumber<ApproveRequest["card_version"]>>;
type _WaitMillisecondsIsNumber = Expect<IsNumber<DecisionListItem["wait_ms"]>>;
type _IdempotencyKeyIsString = Expect<ApproveRequest["idempotency_key"] extends string ? true : false>;

test("@pelway/contracts から生成した契約型を import できる", () => {
  const state: TaskState = "awaiting_send_approval";
  const idempotencyKey: ApproveRequest["idempotency_key"] = "0123456789abcdef";

  expect(state).toBe("awaiting_send_approval");
  expect(idempotencyKey).toBe("0123456789abcdef");
});
