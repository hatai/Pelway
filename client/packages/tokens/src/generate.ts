type JsonObject = Record<string, unknown>;
type VariableMap = Record<string, string>;

export interface ThemeVariableSets {
  base: VariableMap;
  mobile: VariableMap;
}

export interface GeneratedThemeVariables {
  global: VariableMap;
  themes: Record<string, ThemeVariableSets>;
}

interface TokenLeaf {
  path: string[];
  value: unknown;
  pelway: JsonObject;
}

interface TokenInfo extends TokenLeaf {
  name: string;
  scope: { kind: "global" } | { kind: "theme"; theme: string; platform: "base" | "mobile" };
}

interface TokenModel {
  themes: string[];
  cssPrefix: string;
  leaves: TokenLeaf[];
}

const GENERIC_FONT_FAMILIES = new Set(
  "serif sans-serif monospace cursive fantasy system-ui ui-serif ui-sans-serif ui-monospace ui-rounded emoji math fangsong".split(
    " ",
  ),
);

function isObject(value: unknown): value is JsonObject {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function requireObject(value: unknown, label: string): JsonObject {
  if (!isObject(value)) throw new Error(`tokens JSON の ${label} がオブジェクトではありません`);
  return value;
}

function childObject(parent: JsonObject, key: string): JsonObject | undefined {
  const value = parent[key];
  return isObject(value) ? value : undefined;
}

function pathKey(path: readonly string[]): string {
  return path.join(".");
}

function collectLeaves(node: JsonObject, path: string[] = []): TokenLeaf[] {
  const leaves: TokenLeaf[] = [];
  for (const [key, child] of Object.entries(node)) {
    if (key.startsWith("$") || !isObject(child)) continue;
    const nextPath = [...path, key];
    if ("$value" in child) {
      const extensions = childObject(child, "$extensions");
      const pelway = extensions === undefined ? {} : (childObject(extensions, "pelway") ?? {});
      leaves.push({ path: nextPath, value: child["$value"], pelway });
    } else {
      leaves.push(...collectLeaves(child, nextPath));
    }
  }
  return leaves;
}

function parseTokens(tokensText: string): TokenModel {
  const parsed: unknown = JSON.parse(tokensText);
  const root = requireObject(parsed, "ルート");
  const extensions = requireObject(root["$extensions"], "$extensions");
  const pelway = requireObject(extensions["pelway"], "$extensions.pelway");
  const rawThemes = pelway["themes"];
  if (
    !Array.isArray(rawThemes) ||
    rawThemes.length === 0 ||
    !rawThemes.every((theme): theme is string => typeof theme === "string")
  ) {
    throw new Error("tokens JSON の $extensions.pelway.themes が空でない文字列の配列ではありません");
  }
  if (typeof pelway["cssPrefix"] !== "string" || !pelway["cssPrefix"].startsWith("--")) {
    throw new Error("tokens JSON の $extensions.pelway.cssPrefix が CSS 変数の接頭辞ではありません");
  }
  return { themes: rawThemes, cssPrefix: pelway["cssPrefix"], leaves: collectLeaves(root) };
}

function scopeOf(path: readonly string[], themes: readonly string[]): { scope: TokenInfo["scope"]; rest: string[] } {
  const [group, theme, maybeMobile, ...rest] = path;
  if ((group === "color" || group === "themed") && theme !== undefined && themes.includes(theme)) {
    if (maybeMobile === "mobile") return { scope: { kind: "theme", theme, platform: "mobile" }, rest };
    const baseRest = [maybeMobile, ...rest].filter((part): part is string => part !== undefined);
    return { scope: { kind: "theme", theme, platform: "base" }, rest: baseRest };
  }
  return { scope: { kind: "global" }, rest: [...path] };
}

function tokenInfo(model: TokenModel): TokenInfo[] {
  return model.leaves.map((leaf) => {
    const { scope, rest } = scopeOf(leaf.path, model.themes);
    if (rest.length === 0) throw new Error(`CSS 変数にできないトークンのパスです: ${pathKey(leaf.path)}`);
    const css = leaf.pelway["css"];
    const name = typeof css === "string" && css.startsWith("--") ? css : `${model.cssPrefix}${rest.join("-")}`;
    return { ...leaf, scope, name };
  });
}

function numberText(value: unknown, label: string): string {
  if (typeof value !== "number" || !Number.isFinite(value)) throw new Error(`${label} が有限の数値ではありません`);
  return String(value);
}

function dimensionText(value: unknown): string {
  const object = requireObject(value, "dimension");
  if (typeof object["unit"] !== "string") throw new Error("dimension の unit が文字列ではありません");
  return `${numberText(object["value"], "dimension の value")}${object["unit"]}`;
}

function fontFamilyPartText(value: unknown): string {
  if (typeof value !== "string") throw new Error("font family の要素が文字列ではありません");
  return GENERIC_FONT_FAMILIES.has(value) || /^[a-zA-Z-]+$/.test(value) ? value : JSON.stringify(value);
}

function colorText(value: unknown): string {
  const object = requireObject(value, "color");
  if (typeof object["colorSpace"] !== "string") throw new Error("color の colorSpace が文字列ではありません");
  if (typeof object["alpha"] !== "number" || !Number.isFinite(object["alpha"]))
    throw new Error("color の alpha が有限の数値ではありません");
  if (
    !Array.isArray(object["components"]) ||
    object["components"].length !== 3 ||
    !object["components"].every((part) => typeof part === "number")
  ) {
    throw new Error("color の components が 3 要素の数値配列ではありません");
  }
  if (object["alpha"] === 1) {
    if (typeof object["hex"] !== "string") throw new Error("alpha が 1 の color に hex がありません");
    return object["hex"];
  }
  const components = object["components"].map((part) => numberText(part, "color の component")).join(" ");
  return `color(${object["colorSpace"]} ${components} / ${object["alpha"]})`;
}

function hasKeys(value: unknown, keys: readonly string[]): boolean {
  return isObject(value) && keys.every((key) => key in value);
}

function isColor(value: unknown): boolean {
  return hasKeys(value, ["colorSpace", "components", "alpha"]);
}

function isDimension(value: unknown): boolean {
  return isObject(value) && typeof value["value"] === "number" && typeof value["unit"] === "string";
}

function isTypography(value: unknown): boolean {
  return hasKeys(value, ["fontFamily", "fontSize", "fontWeight", "lineHeight"]);
}

function isBorder(value: unknown): boolean {
  return hasKeys(value, ["color", "style", "width"]);
}

function isShadow(value: unknown): boolean {
  return hasKeys(value, ["color", "offsetX", "offsetY", "blur", "spread"]);
}

function isTransition(value: unknown): boolean {
  return hasKeys(value, ["duration", "delay", "timingFunction"]);
}

function canUseVarReference(current: TokenInfo, target: TokenInfo): boolean {
  if (target.scope.kind === "global") return true;
  if (current.scope.kind === "global") return false;
  if (target.scope.theme !== current.scope.theme) return false;
  return current.scope.platform === "mobile" || target.scope.platform === "base";
}

function serializeLeaf(token: TokenInfo, tokens: Map<string, TokenInfo>, stack: string[] = []): string {
  const key = pathKey(token.path);
  if (stack.includes(key)) throw new Error(`トークン参照が循環しています: ${key}`);
  const cssValue = token.pelway["cssValue"];
  if (typeof cssValue === "string") return cssValue;
  return serializeValue(token["value"], token, tokens, [...stack, key]);
}

function serializeValue(value: unknown, current: TokenInfo, tokens: Map<string, TokenInfo>, stack: string[]): string {
  if (typeof value === "string") {
    const reference = /^\{([^{}]+)\}$/.exec(value)?.[1];
    if (reference === undefined) return JSON.stringify(value);
    const target = tokens.get(reference);
    if (target === undefined) throw new Error(`トークンの参照先がありません: ${reference}`);
    if (!canUseVarReference(current, target)) {
      throw new Error(`参照先の scope から参照できない変数です: ${pathKey(current.path)} -> ${reference}`);
    }
    if (target.name === current.name) {
      if (pathKey(target.path) === pathKey(current.path))
        throw new Error(`トークンが自分自身を参照しています: ${reference}`);
      return serializeLeaf(target, tokens, stack);
    }
    return `var(${target.name})`;
  }
  if (typeof value === "number") return numberText(value, "トークン値");
  if (Array.isArray(value)) {
    if (value.length === 4 && value.every((part) => typeof part === "number")) {
      return `cubic-bezier(${value.map((part) => numberText(part, "cubic-bezier の要素")).join(", ")})`;
    }
    if (value.every((part) => typeof part === "string")) return value.map(fontFamilyPartText).join(", ");
    return value.map((part) => serializeValue(part, current, tokens, stack)).join(", ");
  }
  if (isColor(value)) return colorText(value);
  if (isDimension(value)) return dimensionText(value);
  if (isTypography(value)) {
    const object = requireObject(value, "typography");
    const fontFamily = serializeValue(object["fontFamily"], current, tokens, stack);
    return `${numberText(object["fontWeight"], "typography の fontWeight")} ${dimensionText(object["fontSize"])}/${numberText(object["lineHeight"], "typography の lineHeight")} ${fontFamily}`;
  }
  if (isShadow(value)) {
    const object = requireObject(value, "shadow");
    const inset = object["inset"] === true ? "inset " : "";
    return `${inset}${dimensionText(object["offsetX"])} ${dimensionText(object["offsetY"])} ${dimensionText(object["blur"])} ${dimensionText(object["spread"])} ${serializeValue(object["color"], current, tokens, stack)}`;
  }
  if (isBorder(value)) {
    const object = requireObject(value, "border");
    if (typeof object["style"] !== "string") throw new Error("border の style が文字列ではありません");
    return `${dimensionText(object["width"])} ${object["style"]} ${serializeValue(object["color"], current, tokens, stack)}`;
  }
  if (isTransition(value)) {
    const object = requireObject(value, "transition");
    const property = current.pelway["property"];
    if (typeof property !== "string")
      throw new Error(`transition の CSS property 指定がありません: ${pathKey(current.path)}`);
    return `${property} ${dimensionText(object["duration"])} ${serializeValue(object["timingFunction"], current, tokens, stack)} ${dimensionText(object["delay"])}`;
  }
  throw new Error(`未対応のトークン値です: ${pathKey(current.path)}`);
}

function targetMap(result: GeneratedThemeVariables, scope: TokenInfo["scope"]): VariableMap {
  if (scope.kind === "global") return result.global;
  const theme = result.themes[scope.theme];
  if (theme === undefined) throw new Error(`テーマの変数表がありません: ${scope.theme}`);
  return scope.platform === "mobile" ? theme.mobile : theme.base;
}

function validateReferences(variables: VariableMap, available: VariableMap, label: string): void {
  for (const [name, value] of Object.entries(variables)) {
    for (const match of value.matchAll(/var\((--[\w-]+)\)/g)) {
      const reference = match[1];
      if (reference !== undefined && available[reference] === undefined) {
        throw new Error(`${label} から参照できない変数を参照しています: ${name} -> ${reference}`);
      }
    }
  }
}

function validateThemeReferences(result: GeneratedThemeVariables): void {
  validateReferences(result.global, result.global, "global");
  for (const [theme, sets] of Object.entries(result.themes)) {
    validateReferences(sets.base, { ...result.global, ...sets.base }, `${theme} base`);
    validateReferences(sets.mobile, { ...result.global, ...sets.base, ...sets.mobile }, `${theme} mobile`);
  }
}

function buildThemeVariables(model: TokenModel): GeneratedThemeVariables {
  const infos = tokenInfo(model);
  const byPath = new Map(infos.map((info) => [pathKey(info.path), info]));
  const result: GeneratedThemeVariables = { global: {}, themes: {} };
  for (const theme of model.themes) result.themes[theme] = { base: {}, mobile: {} };

  for (const info of infos) {
    const target = targetMap(result, info.scope);
    if (target[info.name] !== undefined) throw new Error(`同じ変数名が同じ scope にあります: ${info.name}`);
    target[info.name] = serializeLeaf(info, byPath);
    if (isTypography(info.value)) {
      const typography = requireObject(info.value, "typography");
      const letterSpacingName = `${info.name}-letter-spacing`;
      if (target[letterSpacingName] !== undefined)
        throw new Error(`letter-spacing の変数名が重なっています: ${letterSpacingName}`);
      const letterSpacingCss = info.pelway["letterSpacingCss"];
      if (letterSpacingCss !== undefined && typeof letterSpacingCss !== "string") {
        throw new Error(`letterSpacingCss が文字列ではありません: ${pathKey(info.path)}`);
      }
      target[letterSpacingName] = letterSpacingCss ?? dimensionText(typography["letterSpacing"]);
    }
  }
  validateThemeReferences(result);
  return result;
}

/**
 * tokens JSON の全 leaf を CSS 変数の名前と値に写す。
 * typography は CSS の font shorthand に対応する変数と、font shorthand に入らない letter-spacing の変数に分ける。
 */
export function generateThemeVariables(tokensText: string): GeneratedThemeVariables {
  return buildThemeVariables(parseTokens(tokensText));
}

function formatBlock(selector: string, variables: VariableMap): string {
  const declarations = Object.entries(variables)
    .map(([name, value]) => `  ${name}: ${value};`)
    .join("\n");
  return `${selector} {\n${declarations}\n}`;
}

/** tokens JSON から、テーマ属性で切り替える CSS 本文を作る。 */
export function generateThemesCss(tokensText: string): string {
  const model = parseTokens(tokensText);
  const variables = buildThemeVariables(model);
  const blocks = [formatBlock(":root", variables.global)];
  for (const theme of model.themes) {
    const sets = variables.themes[theme];
    if (sets === undefined) throw new Error(`テーマの変数表がありません: ${theme}`);
    if (Object.keys(sets.base).length > 0) blocks.push(formatBlock(`[data-pw-theme="${theme}"]`, sets.base));
    if (Object.keys(sets.mobile).length > 0) {
      blocks.push(formatBlock(`[data-pw-theme="${theme}"][data-pw-platform="mobile"]`, sets.mobile));
    }
  }
  return `/* docs/design-system/tokens/pelway.tokens.json から生成。直接編集しない。 */\n${blocks.join("\n\n")}\n`;
}
