// bun test の前に読み込み、DOM（happy-dom）を globalThis に入れる。
import { GlobalRegistrator } from "@happy-dom/global-registrator";

GlobalRegistrator.register();

// happy-dom には popover が無い。top layer への表示は実際の Chromium で確かめ、試験では呼び出しだけを受ける。
const { HTMLElement: element } = globalThis as unknown as {
  HTMLElement: { prototype: { showPopover?: () => void } };
};
element.prototype.showPopover ??= () => undefined;
