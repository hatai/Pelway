// Vitest が画面の部品（.tsx）を Octane のコンパイラで画面用に変換するための Vite プラグインを返す。
// HMR は試験では使わないため切る。
import { octane } from "octane/compiler/vite";

export function octaneTestPlugin() {
  return octane({ hmr: false });
}
