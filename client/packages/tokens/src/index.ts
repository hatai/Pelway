// docs/design-system/tokens/pelway.tokens.json を CSS 変数に写す変換を出す（ADR 0014）。
export { generateThemesCss, generateThemeVariables } from "./generate";
export type { GeneratedThemeVariables, ThemeVariableSets } from "./generate";
