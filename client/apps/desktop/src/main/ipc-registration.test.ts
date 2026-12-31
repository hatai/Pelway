import { expect, test } from "bun:test";
import {
  IPC_INVOKE_CHANNELS,
  OPEN_LINK_CHANNEL,
  PREVIOUS_EXIT_CHANNEL,
  SERVER_CONFIG_CHANNEL,
  SERVER_TOKEN_CLEAR_CHANNEL,
  SERVER_TOKEN_LOAD_CHANNEL,
  SERVER_TOKEN_SAVE_CHANNEL,
  UPDATE_CHANNEL,
} from "@pelway/contracts";
import { registerDeclaredIpcHandlers } from "./ipc-registration";

test("宣言した invoke チャンネルの登録を宣言どおりの順に 1 回ずつ呼ぶ", () => {
  const called: string[] = [];
  const remember = (channel: string) => () => called.push(channel);

  registerDeclaredIpcHandlers({
    [SERVER_CONFIG_CHANNEL]: remember(SERVER_CONFIG_CHANNEL),
    [OPEN_LINK_CHANNEL]: remember(OPEN_LINK_CHANNEL),
    [PREVIOUS_EXIT_CHANNEL]: remember(PREVIOUS_EXIT_CHANNEL),
    [UPDATE_CHANNEL]: remember(UPDATE_CHANNEL),
    [SERVER_TOKEN_SAVE_CHANNEL]: remember(SERVER_TOKEN_SAVE_CHANNEL),
    [SERVER_TOKEN_LOAD_CHANNEL]: remember(SERVER_TOKEN_LOAD_CHANNEL),
    [SERVER_TOKEN_CLEAR_CHANNEL]: remember(SERVER_TOKEN_CLEAR_CHANNEL),
  });

  expect(called).toEqual([...IPC_INVOKE_CHANNELS]);
});
