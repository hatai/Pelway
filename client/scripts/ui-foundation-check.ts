// UI の基盤の検査（ADR 0014）。画面のコードが packages/ui の部品とトークンを通しているかを数え、1 件でもあれば失敗する。
import { join, relative } from "node:path";
import { generateThemesCss } from "../packages/tokens/src/index";
import * as ast from "./source-ast";

const LABELS = {
  color: "色のリテラル",
  value: "トークンを通さない値",
  element: "packages/ui の外の素の部品",
  testId: "data-testid",
  unusedClass: "使っていない CSS クラス",
};
type Kind = keyof typeof LABELS;
type Found = { offset: number; kind: Kind; text: string };
type Declaration = { offset: number; selector: string; text: string };

const RENDERER = "apps/desktop/src/renderer";
const UI = "packages/ui";

// packages/ui の部品で書くもの。role は、別の要素で部品を自作したときに数える。
const RAW_ELEMENTS = new Set(["button", "dialog", "input", "menu", "select", "textarea"]);
const RAW_ROLES =
  /^(?:alertdialog|button|checkbox|combobox|dialog|listbox|menu|menubar|menuitem|option|radio|radiogroup|switch|tab|tablist|textbox)$/;

const COLOR_LITERAL =
  /(?<![\w&-])#(?:[\da-f]{3,4}|[\da-f]{6}|[\da-f]{8})(?![\w-])|\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color|color-mix)\(/i;
const COLOR_PROPERTY = /^(?:(?:[a-z-]+-)?color|background|fill|stroke): /;
const LENGTH_LITERAL = /(?<![\w.#-])(?:\d*\.)?\d+(?:px|r?em|r?lh|ch|ex|pt|[sld]?v(?:h|w|b|i|min|max))(?![\w-])/;

// 配置だけの宣言と、トークンから引く宣言。どちらにも当たらない宣言は、知らない性質も含めて違反にする。
const STRUCTURAL =
  /^(?:display|align-items|align-content|justify-content|flex-direction|flex-wrap|cursor|list-style|clip-path|box-sizing|position|overflow-y|overflow-wrap|white-space|field-sizing|resize): |^flex: (?:none|1)$|^(?:min|max|inset)?-?(?:block|inline)-(?:size|end|start): (?:0|100%|\d+dvh)$/;
const THEMED =
  /^(?:(?:margin|padding|border): 0(?: TOKEN)?|box-shadow:(?:\s+inset 0 0 0 TOKEN TOKEN,?)+|grid-template-columns: TOKEN minmax\(0, 1fr\)|max-inline-size: calc\(100% - TOKEN - TOKEN\)|[a-z-]+: TOKEN(?: (?:TOKEN|solid))*)$/;
// popover の既定の位置と見た目を打ち消す宣言。110px は、トークンの正本が説明だけで決めていて、値のトークンが無い。
const TOAST_PLACEMENT = new Set([
  "inset-block-start: auto",
  "inset-block-end: 110px",
  "margin: 0 auto",
  "overflow: visible",
  "background: none",
]);

function declarationKind({ selector, text }: Declaration, tokens: ReadonlySet<string>): Kind | undefined {
  if (selector === ".pw-toasts" && TOAST_PLACEMENT.has(text)) return undefined;
  const themed = text.replace(/var\((--pw-[a-z0-9-]+)\)/g, (use, name) => (tokens.has(name) ? "TOKEN" : use));
  const hasColor = COLOR_LITERAL.test(text);
  if (!hasColor && (STRUCTURAL.test(themed) || THEMED.test(themed))) return undefined;
  return hasColor || COLOR_PROPERTY.test(text) ? "color" : "value";
}

/** CSS を宣言とセレクタに分ける。入れ子の規則があっても、その前後の宣言を落とさない。 */
function parseCss(sourceText: string): { declarations: Declaration[]; selectors: { offset: number; text: string }[] } {
  const source = sourceText.replace(/\/\*[^]*?\*\//g, (comment) => comment.replace(/[^\n]/g, " "));
  const declarations: Declaration[] = [];
  const selectors: { offset: number; text: string }[] = [];
  const open: string[] = [];
  const segment = /((?:url\([^)]*\)|"(?:\\[^]|[^"\\])*"|'(?:\\[^]|[^'\\])*'|[^;{}"'])*)([;{}]|$)/g;
  for (const match of source.matchAll(segment)) {
    const raw = match[1] ?? "";
    const text = raw.trim();
    const offset = match.index + raw.length - raw.trimStart().length;
    if (match[2] === "{") {
      if (!text.startsWith("@")) selectors.push({ offset, text });
      open.push(text);
      continue;
    }
    const selector = open.at(-1);
    if (text !== "" && selector !== undefined) declarations.push({ offset, selector, text });
    if (match[2] === "}") open.pop();
  }
  return { declarations, selectors };
}

const scanCss = (sourceText: string, tokens: ReadonlySet<string>): Found[] =>
  parseCss(sourceText).declarations.flatMap((declaration) => {
    const kind = declarationKind(declaration, tokens);
    return kind === undefined ? [] : [{ offset: declaration.offset, kind, text: declaration.text }];
  });

/** 条件式の枝を開いて、書いてある文字列と数だけを返す。実行時に決まる値は返さない。 */
const staticLeaves: (value: unknown) => { node: ast.AstNode; text: string }[] = (value) => {
  const node = ast.isAstNode(value) ? ast.unwrapExpression(value) : undefined;
  if (node === undefined) return [];
  if (node.type === "JSXExpressionContainer") return staticLeaves(node["expression"]);
  if (node.type === "ConditionalExpression") return [node["consequent"], node["alternate"]].flatMap(staticLeaves);
  if (node.type === "LogicalExpression") return [node["left"], node["right"]].flatMap(staticLeaves);
  if (node.type === "UnaryExpression" && node["operator"] === "-") {
    return staticLeaves(node["argument"]).map((leaf) => ({ node, text: `-${leaf.text}` }));
  }
  const text = typeof node["value"] === "number" ? String(node["value"]) : ast.staticStringText(node);
  return text === undefined ? [] : [{ node, text }];
};

const cssName = (name: string): string =>
  name.startsWith("--") ? name : name.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`);

function scanSource(root: ast.AstNode, isUi: boolean, tokens: ReadonlySet<string>): Found[] {
  const found: Found[] = [];
  const checked = new Set<ast.AstNode>();
  const add = (node: ast.AstNode, kind: Kind, text: string): void => {
    found.push({ offset: node.start ?? 0, kind, text });
  };
  const checkDeclaration = (name: string, value: unknown): void => {
    for (const { node, text } of staticLeaves(value)) {
      const declaration = `${cssName(name)}: ${text}`;
      const kind = declarationKind({ offset: 0, selector: "", text: declaration }, tokens);
      ast.walkAst(node, (child) => checked.add(child));
      if (kind !== undefined) add(node, kind, declaration);
    }
  };
  const checkStyle = (style: ast.AstNode): void => {
    ast.walkAst(style, (node) => {
      const name = node.type === "Property" ? ast.staticKeyText(node["key"], node["computed"]) : undefined;
      if (name !== undefined) checkDeclaration(name, node["value"]);
    });
    for (const { node, text } of staticLeaves(style)) {
      checked.add(node);
      for (const { kind, text: declaration } of scanCss(`style{${text}}`, tokens)) add(node, kind, declaration);
    }
  };
  const checkElement = (node: ast.AstNode): void => {
    const name = jsxName(node["name"]);
    const role = ast
      .nodeChildren(node["attributes"])
      .filter((attribute) => jsxName(attribute["name"]) === "role")
      .flatMap((attribute) => staticLeaves(attribute["value"]))
      .find(({ text }) => RAW_ROLES.test(text));
    if (name !== undefined && RAW_ELEMENTS.has(name)) add(node, "element", `<${name}>`);
    else if (role !== undefined) add(node, "element", `role="${role.text}"`);
  };

  ast.walkAst(root, (node) => {
    if (!isUi && node.type === "JSXOpeningElement") checkElement(node);
    if (node.type === "JSXAttribute") {
      const name = jsxName(node["name"]);
      if (name === "data-testid") add(node, "testId", name);
      if (name === "style" && ast.isAstNode(node["value"])) checkStyle(node["value"]);
      if (name === "fill" || name === "stroke" || name === "color") {
        for (const leaf of staticLeaves(node["value"])) {
          checked.add(leaf.node);
          if (!/^(?:none|currentColor|var\(.*\))$/.test(leaf.text)) add(leaf.node, "color", `${name}: ${leaf.text}`);
        }
      }
    }
    if (checked.has(node)) return;
    const text =
      node.type === "TemplateElement"
        ? ast.templatePartText(node)
        : node.type === "Literal" && typeof node["value"] === "string"
          ? node["value"]
          : "";
    if (text.includes("data-testid")) add(node, "testId", "data-testid");
    else if (COLOR_LITERAL.test(text)) add(node, "color", text.trim());
    else if (LENGTH_LITERAL.test(text)) add(node, "value", text.trim());
  });
  return found;
}

const jsxName = (name: unknown): string | undefined =>
  ast.isAstNode(name) && name.type === "JSXIdentifier" && typeof name["name"] === "string" ? name["name"] : undefined;

/**
 * 文字列に書いたクラス名に当たる正規表現を返す。`pw-tone-${tone}` のように組み立てた名前は、式の所を何にでも当てる。
 * 型から値までは追わないので、組み立てた名前と形が同じクラスは、使っていなくても見つからない。
 */
function classPatterns(root: ast.AstNode): RegExp[] {
  const texts: string[] = [];
  ast.walkAst(root, (node) => {
    if (node.type === "Literal" && typeof node["value"] === "string") texts.push(node["value"]);
    if (node.type === "TemplateLiteral") {
      texts.push(ast.nodeChildren(node["quasis"]).map(ast.templatePartText).join("*"));
    }
  });
  return texts
    .flatMap((text) => text.split(/\s+/))
    .filter((name) => /^[a-z_][\w*-]*$/i.test(name))
    .map((name) => new RegExp(`^${name.replaceAll("*", "[\\w-]*")}$`));
}

export function runUiFoundationCheck(
  clientDir: string,
  tokens: ReadonlySet<string>,
  err: (line: string) => void = console.error,
): number {
  const roots = [join(clientDir, RENDERER), join(clientDir, UI)];
  const files = (pattern?: RegExp) =>
    ast.sourceFilesInRoots(roots, clientDir, pattern).map((file) => ({
      path: relative(clientDir, file).replaceAll("\\", "/"),
      text: ast.readRegularFile(file, clientDir),
    }));
  const sources = files().map((file) => ({ ...file, root: ast.parseSource(file.path, file.text) }));
  // generated/ は、client:dev とビルドがトークンの正本から作る CSS。
  const styles = files(/\.css$/).filter(({ path }) => !path.startsWith(`${RENDERER}/generated/`));

  const used = sources.flatMap(({ root }) => classPatterns(root));
  const seen = new Set<string>();
  const unusedClasses = (text: string): Found[] =>
    parseCss(text).selectors.flatMap((selector) =>
      Array.from(selector.text.replace(/\[[^\]]*\]/g, "").matchAll(/\.([a-z_-][\w-]*)/gi)).flatMap(([, name = ""]) => {
        if (seen.has(name)) return [];
        seen.add(name);
        return used.some((pattern) => pattern.test(name))
          ? []
          : [{ offset: selector.offset, kind: "unusedClass" as const, text: `.${name}` }];
      }),
    );

  const results = [
    ...sources.map((file) => ({ ...file, found: scanSource(file.root, file.path.startsWith(`${UI}/`), tokens) })),
    ...styles.map((file) => ({ ...file, found: [...scanCss(file.text, tokens), ...unusedClasses(file.text)] })),
  ];
  const counts = new Map<Kind, number>();
  for (const { path, text: sourceText, found } of results) {
    for (const { offset, kind, text } of found.sort((a, b) => a.offset - b.offset)) {
      const { line, column } = ast.lineAndColumn(sourceText, offset);
      err(`${path}:${line}:${column} ${LABELS[kind]}: ${text}`);
      counts.set(kind, (counts.get(kind) ?? 0) + 1);
    }
  }
  if (counts.size === 0) return 0;
  const summary = (Object.keys(LABELS) as Kind[]).map((kind) => `${LABELS[kind]} ${counts.get(kind) ?? 0} 件`);
  err(`UI の基盤の検査: ${summary.join("、")}（どれも 0 件にする）`);
  return 1;
}

if (import.meta.main) {
  const clientDir = join(import.meta.dirname, "..");
  const repoRoot = join(clientDir, "..");
  const tokensJson = join(repoRoot, "docs/design-system/tokens/pelway.tokens.json");
  const themes = generateThemesCss(ast.readRegularFile(tokensJson, repoRoot));
  process.exit(runUiFoundationCheck(clientDir, new Set(themes.match(/--pw-[a-z0-9-]+(?=:)/g))));
}
