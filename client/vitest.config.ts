import { defineConfig } from "vitest/config";
import { octaneTestPlugin } from "./test/octane-plugin.js";

export default defineConfig({
  plugins: [octaneTestPlugin()],
  test: {
    environment: "happy-dom",
    setupFiles: ["./test/happy-dom.ts"],
    include: [
      "apps/desktop/src/**/*.test.ts",
      "apps/desktop/src/**/*.test.tsx",
      "packages/**/*.test.ts",
      "packages/**/*.test.tsx",
      "scripts/**/*.test.ts",
    ],
    reporters: ["default", ["junit", { outputFile: "./junit.xml", addFileAttribute: true }]],
    retry: 0,
  },
});
