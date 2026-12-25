type JsonObject = Record<string, unknown>;
type VariableMap = Record<string, string>;
type Scope = { theme: string | undefined; mobile: boolean };

export type ThemeVariableSets = { base: VariableMap; mobile: VariableMap };
export type GeneratedThemeVariables = { global: VariableMap; themes: Record<string, ThemeVariableSets> };
type TokenLeaf = { path: string[]; value: unknown; pelway: JsonObject };
type TokenInfo = TokenLeaf & { name: string; scope: Scope };
type Declaration = { name: string; scope: Scope };
type TokenModel = { themes: string[]; cssPrefix: string; leaves: TokenLeaf[] };
type SerializeContext = { tokens: Map<string, TokenInfo>; emitScope: Scope; declarations: Declaration[] };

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
  const root = requireObject(JSON.parse(tokensText), "ルート");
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

function scopeOf(path: readonly string[], themes: readonly string[]): { scope: Scope; rest: string[] } {
  const [group, theme, maybeMobile, ...rest] = path;
  if ((group === "color" || group === "themed") && theme !== undefined && themes.includes(theme)) {
    if (maybeMobile === "mobile") return { scope: { theme, mobile: true }, rest };
    return {
      scope: { theme, mobile: false },
      rest: [maybeMobile, ...rest].filter((part): part is string => part !== undefined),
    };
  }
  return { scope: { theme: undefined, mobile: false }, rest: [...path] };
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

/** `{group.name}` の形の参照なら中のパスを返す。形が違う文字列は参照として扱わない。 */
function referencePath(value: string): string | undefined {
  return /^\{([^{}]+)\}$/.exec(value)?.[1];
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

function hasKeys(value: unknown, keys: readonly string[]): value is JsonObject {
  return isObject(value) && keys.every((key) => key in value);
}

function isTypography(value: unknown): value is JsonObject {
  return hasKeys(value, ["fontFamily", "fontSize", "fontWeight", "lineHeight"]);
}

function canUseVarReference(current: TokenInfo, target: TokenInfo): boolean {
  if (target.scope.theme === undefined) return true;
  if (current.scope.theme === undefined) return false;
  if (target.scope.theme !== current.scope.theme) return false;
  return current.scope.mobile || !target.scope.mobile;
}

function scopeTouchesTheme(scope: Scope, theme: string): boolean {
  return scope.theme === undefined || scope.theme === theme;
}

function varResolvesToTarget(target: TokenInfo, emitScope: Scope, declarations: Declaration[]): boolean {
  for (const other of declarations) {
    if (other.name !== target.name || other.scope.theme === undefined) continue;
    if (other.scope.theme === target.scope.theme && other.scope.mobile === target.scope.mobile) continue;
    if (target.scope.theme === undefined && scopeTouchesTheme(emitScope, other.scope.theme)) return false;
    if (
      target.scope.theme !== undefined &&
      !target.scope.mobile &&
      other.scope.theme === target.scope.theme &&
      other.scope.mobile &&
      scopeTouchesTheme(emitScope, target.scope.theme)
    ) {
      return false;
    }
  }
  return true;
}

function serializeLeaf(token: TokenInfo, context: SerializeContext, stack: string[] = []): string {
  const key = pathKey(token.path);
  if (stack.includes(key)) throw new Error(`トークン参照が循環しています: ${key}`);
  const cssValue = token.pelway["cssValue"];
  if (typeof cssValue === "string") return cssValue;
  return serializeValue(token["value"], token, context, [...stack, key]);
}

/** 参照鎖の終点が border の幅に使える長さであることを確かめてから、scope に沿った参照か実値を返す。 */
function borderWidthText(width: unknown, current: TokenInfo, context: SerializeContext, stack: string[]): string {
  const text = typeof width === "string" ? serializeValue(width, current, context, stack) : dimensionText(width);
  let end = width;
  // 参照先の欠落は上の serializeValue が、循環は assertNoReferenceCycles が先に拒否する。
  while (typeof end === "string") {
    const reference = referencePath(end);
    const target = reference === undefined ? undefined : context.tokens.get(reference);
    // cssValue は値の代わりにそのまま出るので、長さかどうかを確かめられない。
    end = typeof target?.pelway["cssValue"] === "string" ? undefined : target?.value;
  }
  if (
    !hasKeys(end, ["value", "unit"]) ||
    typeof end["value"] !== "number" ||
    end["value"] < 0 ||
    (end["unit"] !== "px" && end["unit"] !== "rem")
  ) {
    throw new Error(`border の width が長さではありません: ${pathKey(current.path)}`);
  }
  return text;
}

function serializeValue(value: unknown, current: TokenInfo, context: SerializeContext, stack: string[]): string {
  if (typeof value === "string") {
    const reference = referencePath(value);
    if (reference === undefined) return JSON.stringify(value);
    const target = context.tokens.get(reference);
    if (target === undefined) throw new Error(`トークンの参照先がありません: ${reference}`);
    if (!canUseVarReference(current, target)) {
      throw new Error(`参照先の scope から参照できない変数です: ${pathKey(current.path)} -> ${reference}`);
    }
    if (target.name === current.name) {
      if (pathKey(target.path) === pathKey(current.path))
        throw new Error(`トークンが自分自身を参照しています: ${reference}`);
      return serializeLeaf(target, context, stack);
    }
    if (!varResolvesToTarget(target, context.emitScope, context.declarations))
      return serializeLeaf(target, context, stack);
    return `var(${target.name})`;
  }
  if (typeof value === "number") return numberText(value, "トークン値");
  if (Array.isArray(value)) {
    if (value.length === 4 && value.every((part) => typeof part === "number")) {
      return `cubic-bezier(${value.map((part) => numberText(part, "cubic-bezier の要素")).join(", ")})`;
    }
    if (value.every((part) => typeof part === "string")) return value.map(fontFamilyPartText).join(", ");
    return value.map((part) => serializeValue(part, current, context, stack)).join(", ");
  }
  if (hasKeys(value, ["colorSpace", "components", "alpha"])) return colorText(value);
  if (hasKeys(value, ["value", "unit"]) && typeof value["value"] === "number" && typeof value["unit"] === "string") {
    return dimensionText(value);
  }
  if (isTypography(value)) {
    const fontFamily = serializeValue(value["fontFamily"], current, context, stack);
    return `${numberText(value["fontWeight"], "typography の fontWeight")} ${dimensionText(value["fontSize"])}/${numberText(value["lineHeight"], "typography の lineHeight")} ${fontFamily}`;
  }
  if (hasKeys(value, ["color", "offsetX", "offsetY", "blur", "spread"])) {
    const inset = value["inset"] === true ? "inset " : "";
    return `${inset}${dimensionText(value["offsetX"])} ${dimensionText(value["offsetY"])} ${dimensionText(value["blur"])} ${dimensionText(value["spread"])} ${serializeValue(value["color"], current, context, stack)}`;
  }
  if (hasKeys(value, ["color", "style", "width"])) {
    if (typeof value["style"] !== "string") throw new Error("border の style が文字列ではありません");
    return `${borderWidthText(value["width"], current, context, stack)} ${value["style"]} ${serializeValue(value["color"], current, context, stack)}`;
  }
  if (hasKeys(value, ["duration", "delay", "timingFunction"])) {
    const property = current.pelway["property"];
    if (typeof property !== "string")
      throw new Error(`transition の CSS property 指定がありません: ${pathKey(current.path)}`);
    const properties = property.split(",").map((part) => part.trim());
    if (properties.includes("")) throw new Error(`transition の CSS property 指定が空です: ${pathKey(current.path)}`);
    const timing = `${dimensionText(value["duration"])} ${serializeValue(value["timingFunction"], current, context, stack)} ${dimensionText(value["delay"])}`;
    return properties.map((part) => `${part} ${timing}`).join(", ");
  }
  throw new Error(`未対応のトークン値です: ${pathKey(current.path)}`);
}

function collectTokenReferences(value: unknown, references: string[] = []): string[] {
  if (typeof value === "string") {
    const reference = referencePath(value);
    if (reference !== undefined) references.push(reference);
    return references;
  }
  if (Array.isArray(value)) {
    for (const part of value) collectTokenReferences(part, references);
    return references;
  }
  if (isObject(value)) {
    for (const part of Object.values(value)) collectTokenReferences(part, references);
  }
  return references;
}

function assertNoReferenceCycles(infos: TokenInfo[]): void {
  const paths = new Set(infos.map((info) => pathKey(info.path)));
  const dependencies = new Map<string, string[]>();
  for (const info of infos) {
    if (typeof info.pelway["cssValue"] === "string") continue;
    dependencies.set(
      pathKey(info.path),
      collectTokenReferences(info.value).filter((reference) => paths.has(reference)),
    );
  }
  const visiting = new Set<string>();
  const visited = new Set<string>();
  const visit = (key: string): void => {
    if (visiting.has(key)) throw new Error(`トークン参照が循環しています: ${key}`);
    if (visited.has(key)) return;
    visiting.add(key);
    for (const reference of dependencies.get(key) ?? []) visit(reference);
    visiting.delete(key);
    visited.add(key);
  };
  for (const key of dependencies.keys()) visit(key);
}

function targetMap(result: GeneratedThemeVariables, scope: Scope): VariableMap {
  if (scope.theme === undefined) return result.global;
  const theme = result.themes[scope.theme];
  if (theme === undefined) throw new Error(`テーマの変数表がありません: ${scope.theme}`);
  return scope.mobile ? theme.mobile : theme.base;
}

function validateReferences(variables: VariableMap, available: VariableMap, label: string): void {
  for (const [name, value] of Object.entries(variables)) {
    for (const match of value.matchAll(/var\((--[\w-]+)\)/g)) {
      const reference = match[1];
      if (reference !== undefined && available[reference] === undefined)
        throw new Error(`${label} から参照できない変数を参照しています: ${name} -> ${reference}`);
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
  assertNoReferenceCycles(infos);
  const declarations = infos.flatMap((info) => {
    const names = [{ name: info.name, scope: info.scope }];
    if (isTypography(info.value)) names.push({ name: `${info.name}-letter-spacing`, scope: info.scope });
    return names;
  });
  const result: GeneratedThemeVariables = { global: {}, themes: {} };
  for (const theme of model.themes) result.themes[theme] = { base: {}, mobile: {} };

  for (const info of infos) {
    const target = targetMap(result, info.scope);
    if (target[info.name] !== undefined) throw new Error(`同じ変数名が同じ scope にあります: ${info.name}`);
    target[info.name] = serializeLeaf(info, { tokens: byPath, emitScope: info.scope, declarations });
    if (isTypography(info.value)) {
      const letterSpacingName = `${info.name}-letter-spacing`;
      if (target[letterSpacingName] !== undefined)
        throw new Error(`letter-spacing の変数名が重なっています: ${letterSpacingName}`);
      const letterSpacingCss = info.pelway["letterSpacingCss"];
      if (letterSpacingCss !== undefined && typeof letterSpacingCss !== "string") {
        throw new Error(`letterSpacingCss が文字列ではありません: ${pathKey(info.path)}`);
      }
      target[letterSpacingName] = letterSpacingCss ?? dimensionText(info.value["letterSpacing"]);
    }
  }
  validateThemeReferences(result);
  return result;
}

/** tokens JSON の全 leaf を CSS 変数に写す。typography は font shorthand と letter-spacing の変数に分ける。 */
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
