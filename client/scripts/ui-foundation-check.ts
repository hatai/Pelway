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
const LENGTH_LITERAL =
  /(?<![\w.#]|\w-)(?:\d*\.)?\d+(?:px|r?em|r?lh|ch|ex|cm|mm|in|pc|pt|cq(?:w|h|i|b|min|max)|[sld]?v(?:h|w|b|i|min|max))(?![\w-])/i;

// 配置だけの宣言（長さを書いたら違反）と、画面に対する大きさと、トークンから引く宣言。どれにも当たらない宣言は、知らない性質も含めて違反にする。
const STRUCTURAL =
  /^(?:display|align-items|align-content|justify-content|flex-direction|flex-wrap|cursor|list-style|clip-path|box-sizing|position|overflow-y|overflow-wrap|unicode-bidi|user-select|white-space|field-sizing|resize): |^flex: (?:none|1)$/;
const RELATIVE_SIZE = /^(?:min|max|inset)?-?(?:block|inline)-(?:size|end|start): (?:0|100%|\d+dvh)$/;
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

function declarationKind(declaration: Declaration, tokens: ReadonlySet<string>): Kind | undefined {
  const { selector } = declaration;
  const text = declaration.text
    .replace(/^([\w-]+)\s*:\s*/, "$1: ")
    .replace(/\s*,\s*/g, ", ")
    .replace(/\s+/g, " ");
  if (selector === ".pw-toasts" && TOAST_PLACEMENT.has(text)) return undefined;
  const themed = text.replace(/var\(\s*(--pw-[a-z0-9-]+)\s*\)/g, (use, name) => (tokens.has(name) ? "TOKEN" : use));
  const hasColor = COLOR_LITERAL.test(text);
  const isPlacement = (STRUCTURAL.test(text) && !LENGTH_LITERAL.test(text)) || RELATIVE_SIZE.test(text);
  if (!hasColor && (isPlacement || THEMED.test(themed))) return undefined;
  return hasColor || COLOR_PROPERTY.test(text) ? "color" : "value";
}

/** CSS を宣言とセレクタに分ける。入れ子の規則があっても、その前後の宣言を落とさない。 */
function parseCss(sourceText: string): { declarations: Declaration[]; selectors: { offset: number; text: string }[] } {
  const source = sourceText.replace(/\/\*[^]*?\*\//g, (comment) => comment.replace(/[^\n]/g, " "));
  const declarations: Declaration[] = [];
  const selectors: { offset: number; text: string }[] = [];
  const open: string[] = [];
  // 引用符の無い url(...) は、中の ; などで切らないようにまとめて読む。1 文字ずつの読み方でも通すと、閉じていない引用符の前で試す組み合わせが url の数の指数になる。
  const segment =
    /((?:url\((?!\s*["'])[^)]*\)|"(?:\\[^]|[^"\\])*"|'(?:\\[^]|[^'\\])*'|(?!url\((?!\s*["'])[^)]*\))[^;{}"'])*)([;{}]|$)/g;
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

type Binding = {
  name: string;
  scope: ast.AstNode;
  execution: ast.AstNode;
  value: ast.AstNode | undefined;
  at: number;
  assigned: boolean;
  controlPath: readonly string[];
};
type Resolve = (value: unknown) => ast.AstNode | undefined;

const SCOPE =
  /^(?:Program|BlockStatement|FunctionDeclaration|FunctionExpression|ArrowFunctionExpression|For\w*Statement)$/;
const EXECUTION = /^(?:Program|FunctionDeclaration|FunctionExpression|ArrowFunctionExpression)$/;
const CONDITIONAL_CHILDREN: Record<string, readonly string[]> = {
  IfStatement: ["consequent", "alternate"],
  ConditionalExpression: ["consequent", "alternate"],
  LogicalExpression: ["right"],
  WhileStatement: ["body"],
  DoWhileStatement: ["body"],
  ForStatement: ["body", "update"],
  ForInStatement: ["body"],
  ForOfStatement: ["body"],
  SwitchCase: ["consequent"],
  CatchClause: ["body"],
};

/** 名前を、同じファイルでその名前に入れた式にたどる関数を返す。引数や import のように、値が書かれていない名前は undefined にする。 */
function bindingsOf(root: ast.AstNode): (identifier: ast.AstNode) => ast.AstNode | undefined {
  const bindings: Binding[] = [];
  const executions: ast.AstNode[] = [];
  const controlPaths = new Map<ast.AstNode, readonly string[]>();
  const bind = (
    pattern: unknown,
    scope: ast.AstNode,
    execution: ast.AstNode,
    controlPath: readonly string[],
    value: ast.AstNode | undefined,
    assigned = false,
  ): void => {
    if (!ast.isAstNode(pattern)) return;
    if (pattern.type === "Identifier") {
      bindings.push({
        name: String(pattern["name"]),
        scope,
        execution,
        value,
        at: pattern.start ?? 0,
        assigned,
        controlPath,
      });
      return;
    }
    if (pattern.type === "AssignmentPattern") {
      bind(
        pattern["left"],
        scope,
        execution,
        controlPath,
        ast.isAstNode(pattern["right"]) ? pattern["right"] : value,
        assigned,
      );
      return;
    }
    if (pattern.type === "RestElement") {
      bind(pattern["argument"], scope, execution, controlPath, undefined, assigned);
      return;
    }
    if (pattern.type === "ObjectPattern") {
      for (const property of ast.nodeChildren(pattern["properties"])) {
        if (property.type === "Property") bind(property["value"], scope, execution, controlPath, undefined, assigned);
        else bind(property, scope, execution, controlPath, undefined, assigned);
      }
      return;
    }
    if (pattern.type === "ArrayPattern") {
      for (const element of ast.nodeChildren(pattern["elements"])) {
        bind(element, scope, execution, controlPath, undefined, assigned);
      }
    }
  };
  const childEntries = (node: ast.AstNode): [string, ast.AstNode][] =>
    Object.entries(node).flatMap(([key, value]) =>
      key === "parent"
        ? []
        : Array.isArray(value)
          ? value.filter(ast.isAstNode).map((child): [string, ast.AstNode] => [key, child])
          : ast.isAstNode(value)
            ? [[key, value]]
            : [],
    );
  const walk = (
    node: ast.AstNode,
    outer: ast.AstNode,
    outerExecution: ast.AstNode,
    outerControlPath: readonly string[],
  ): void => {
    const scope = SCOPE.test(node.type) ? node : outer;
    const execution = EXECUTION.test(node.type) ? node : outerExecution;
    const controlPath = outerControlPath;
    controlPaths.set(node, controlPath);
    if (EXECUTION.test(node.type)) executions.push(node);
    if (node.type === "FunctionDeclaration") bind(node["id"], outer, outerExecution, controlPath, node);
    for (const parameter of ast.nodeChildren(node["params"])) bind(parameter, scope, execution, controlPath, undefined);
    if (node.type === "VariableDeclarator") {
      bind(node["id"], scope, execution, controlPath, ast.isAstNode(node["init"]) ? node["init"] : undefined);
    }
    if (node.type === "AssignmentExpression" && node["operator"] === "=") {
      bind(node["left"], scope, execution, controlPath, ast.isAstNode(node["right"]) ? node["right"] : undefined, true);
    }
    for (const [key, child] of childEntries(node)) {
      const conditional = (CONDITIONAL_CHILDREN[node.type] ?? []).includes(key) ? [`${node.start ?? 0}:${key}`] : [];
      walk(child, scope, execution, [...controlPath, ...conditional]);
    }
  };
  walk(root, root, root, []);
  const contains = (scope: ast.AstNode, node: ast.AstNode): boolean =>
    (scope.start ?? 0) <= (node.start ?? 0) && (node.end ?? 0) <= (scope.end ?? 0);
  const containsAt = (scope: ast.AstNode, at: number): boolean => (scope.start ?? 0) <= at && at <= (scope.end ?? 0);
  const declarations = bindings.filter(({ assigned }) => !assigned);
  const scopedBindings = bindings.map((binding) => {
    if (!binding.assigned) return binding;
    const target = declarations
      .filter(
        (declaration) =>
          declaration.name === binding.name &&
          declaration.at <= binding.at &&
          containsAt(declaration.scope, binding.at),
      )
      .sort((left, right) => (right.scope.start ?? 0) - (left.scope.start ?? 0) || right.at - left.at)[0];
    return target === undefined ? binding : { ...binding, scope: target.scope };
  });
  const innermostExecution = (node: ast.AstNode): ast.AstNode =>
    executions
      .filter((scope) => contains(scope, node))
      .sort((left, right) => (right.start ?? 0) - (left.start ?? 0))[0] ?? root;
  const startsWithPath = (path: readonly string[], prefix: readonly string[]): boolean =>
    prefix.every((part, index) => path[index] === part);
  const commonPathLength = (left: readonly string[], right: readonly string[]): number => {
    let index = 0;
    while (index < left.length && left[index] === right[index]) index += 1;
    return index;
  };
  const dominates = (later: Binding, earlier: Binding, referencePath: readonly string[]): boolean => {
    const relativePath = ({ controlPath }: Binding) => controlPath.slice(commonPathLength(controlPath, referencePath));
    const laterPath = relativePath(later);
    const earlierPath = relativePath(earlier);
    return later.execution === earlier.execution && later.at > earlier.at && startsWithPath(earlierPath, laterPath);
  };
  // 内側の scope ほど後から始まる。
  return (identifier) => {
    const execution = innermostExecution(identifier);
    const visible = scopedBindings.filter(
      ({ name, scope }) => name === identifier["name"] && contains(scope, identifier),
    );
    const innermostScopeStart = Math.max(...visible.map(({ scope }) => scope.start ?? 0));
    const candidates = visible
      .filter(({ scope }) => (scope.start ?? 0) === innermostScopeStart)
      .filter((binding) => binding.execution !== execution || binding.at <= (identifier.start ?? 0));
    const referencePath = controlPaths.get(identifier) ?? [];
    const reaching = candidates.filter(
      (binding) => !candidates.some((other) => other !== binding && dominates(other, binding, referencePath)),
    );
    const values = [...new Set(reaching.map(({ value }) => value).filter(ast.isAstNode))];
    if (values.length === 0) return undefined;
    if (values.length === 1) return values[0];
    return {
      type: "PossibleValues",
      start: identifier.start,
      end: identifier.end,
      expressions: values,
    } as ast.AstNode;
  };
}

/** 括弧や型の注釈を外し、名前と `styles.box` の形を、書いてある式までたどる。 */
function resolver(bindingOf: (identifier: ast.AstNode) => ast.AstNode | undefined): Resolve {
  const resolve = (value: unknown, seen: readonly ast.AstNode[]): ast.AstNode | undefined => {
    const node = ast.isAstNode(value) ? ast.unwrapExpression(value) : undefined;
    if (node === undefined || seen.includes(node)) return undefined;
    const next = [...seen, node];
    if (node.type === "JSXExpressionContainer") return resolve(node["expression"], next);
    if (node.type === "Identifier") return resolve(bindingOf(node), next);
    if (node.type !== "MemberExpression") return node;
    const key = ast.staticKeyText(node["property"], node["computed"]);
    const object = resolve(node["object"], next);
    const property = ast
      .nodeChildren(object?.type === "ObjectExpression" ? object["properties"] : undefined)
      .find((entry) => key !== undefined && ast.staticKeyText(entry["key"], entry["computed"]) === key);
    return resolve(property?.["value"], next);
  };
  return (value) => resolve(value, []);
}

/** 条件式の枝を開く。 */
const branches: (value: unknown, resolve: Resolve) => ast.AstNode[] = (value, resolve) => {
  const node = resolve(value);
  if (node === undefined) return [];
  if (node.type === "PossibleValues") {
    return ast.nodeChildren(node["expressions"]).flatMap((branch) => branches(branch, resolve));
  }
  if (node.type === "ConditionalExpression") {
    return [node["consequent"], node["alternate"]].flatMap((branch) => branches(branch, resolve));
  }
  if (node.type === "LogicalExpression") {
    return [node["left"], node["right"]].flatMap((branch) => branches(branch, resolve));
  }
  return [node];
};

/** 書いてある文字列と数だけを返す。実行時に決まる値は返さない。 */
const staticLeaves = (value: unknown, resolve: Resolve): { node: ast.AstNode; text: string }[] =>
  branches(value, resolve).flatMap((node) => {
    const isNegative = node.type === "UnaryExpression" && node["operator"] === "-";
    const operand = isNegative ? resolve(node["argument"]) : node;
    const number = typeof operand?.["value"] === "number" ? String(operand["value"]) : undefined;
    const text = isNegative ? number && `-${number}` : (number ?? ast.staticStringText(node));
    return text === undefined ? [] : [{ node, text }];
  });

const cssName = (name: string): string =>
  name.startsWith("--") ? name : name.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`);

const cssSemicolons = (text: string): number[] => {
  const offsets: number[] = [];
  let quote: string | undefined;
  let comment = false;
  let urlDepth = 0;
  for (let index = 0; index < text.length; index += 1) {
    const char = text[index] ?? "";
    const next = text[index + 1];
    if (comment) {
      if (char === "*" && next === "/") {
        comment = false;
        index += 1;
      }
      continue;
    }
    if (quote !== undefined) {
      if (char === "\\") index += 1;
      else if (char === quote) quote = undefined;
      continue;
    }
    if (char === "/" && next === "*") {
      comment = true;
      index += 1;
      continue;
    }
    if (char === '"' || char === "'") {
      quote = char;
      continue;
    }
    if (urlDepth === 0 && text.slice(index, index + 4).toLowerCase() === "url(") {
      urlDepth = 1;
      index += 3;
      continue;
    }
    if (urlDepth > 0) {
      if (char === "\\") index += 1;
      else if (char === "(") urlDepth += 1;
      else if (char === ")") urlDepth -= 1;
      continue;
    }
    if (char === ";") offsets.push(index);
  }
  return offsets;
};

const jsxName = (name: unknown): string | undefined =>
  ast.isAstNode(name) && name.type === "JSXIdentifier" && typeof name["name"] === "string" ? name["name"] : undefined;

const PRESENTATION = /^(?:fill|stroke|color)$/;

function presentationKind(name: string, text: string, tokens: ReadonlySet<string>): Kind | undefined {
  if (/^(?:none|currentColor)$/i.test(text)) return undefined;
  return declarationKind({ offset: 0, selector: "", text: `${name}: ${text}` }, tokens);
}

function scanSource(root: ast.AstNode, isUi: boolean, tokens: ReadonlySet<string>): Found[] {
  const found: Found[] = [];
  const resolve = resolver(bindingsOf(root));
  // 属性から先に見た値。後の文字列だけの検査では見ない。
  const checked = new Set<ast.AstNode>();
  const add = (node: ast.AstNode, kind: Kind, text: string): void => {
    const offset = node.start ?? 0;
    // 同じ変数を同じ性質に 2 回使っても、書いた所は 1 つなので 1 件と数える。
    if (!found.some((entry) => entry.offset === offset && entry.kind === kind && entry.text === text)) {
      found.push({ offset, kind, text });
    }
  };
  const checkLeaves = (value: unknown, check: (node: ast.AstNode, text: string) => void): void => {
    for (const { node, text } of staticLeaves(value, resolve)) {
      ast.walkAst(node, (child) => checked.add(child));
      check(node, text);
    }
  };
  const checkTemplateStyle = (template: ast.AstNode): void => {
    const quasis = ast.nodeChildren(template["quasis"]);
    const parts = quasis.map(ast.templatePartText);
    const starts: number[] = [];
    let joined = "";
    for (const [index, part] of parts.entries()) {
      starts.push(joined.length);
      joined += part;
      if (index < parts.length - 1) joined += "0";
    }
    const semicolons = cssSemicolons(joined);
    for (const [index, quasi] of quasis.entries()) {
      const part = parts[index] ?? "";
      const start = starts[index] ?? 0;
      const end = start + part.length;
      const boundaries = semicolons.filter((at) => start <= at && at < end);
      let from = 0;
      let to = part.length;
      if (index > 0) {
        const boundary = boundaries[0];
        if (boundary === undefined) continue;
        from = boundary - start + 1;
      }
      if (index < quasis.length - 1) {
        const boundary = boundaries.at(-1);
        if (boundary === undefined) continue;
        to = boundary - start + 1;
      }
      const text = part.slice(from, to);
      if (text.trim() === "") continue;
      ast.walkAst(quasi, (child) => checked.add(child));
      for (const { kind, text: declaration } of scanCss(`style{${text}}`, tokens)) add(quasi, kind, declaration);
    }
  };
  const checkStyle = (value: unknown): void => {
    checkLeaves(value, (node, text) => {
      for (const { kind, text: declaration } of scanCss(`style{${text}}`, tokens)) add(node, kind, declaration);
    });
    for (const style of branches(value, resolve)) {
      if (style.type === "TemplateLiteral" && ast.staticStringText(style) === undefined) checkTemplateStyle(style);
      for (const property of ast.nodeChildren(style.type === "ObjectExpression" ? style["properties"] : undefined)) {
        if (property.type === "SpreadElement") checkStyle(property["argument"]);
        const name = ast.staticKeyText(property["key"], property["computed"]);
        if (name === undefined) continue;
        checkLeaves(property["value"], (node, text) => {
          const declaration = `${cssName(name)}: ${text}`;
          const kind = declarationKind({ offset: 0, selector: "", text: declaration }, tokens);
          if (kind !== undefined) add(node, kind, declaration);
        });
      }
    }
  };
  const checkElement = (node: ast.AstNode): void => {
    const name = jsxName(node["name"]);
    const role = ast
      .nodeChildren(node["attributes"])
      .filter((attribute) => jsxName(attribute["name"]) === "role")
      .flatMap((attribute) => staticLeaves(attribute["value"], resolve))
      .find(({ text }) => RAW_ROLES.test(text));
    if (name !== undefined && RAW_ELEMENTS.has(name)) add(node, "element", `<${name}>`);
    else if (role !== undefined) add(node, "element", `role="${role.text}"`);
  };

  ast.walkAst(root, (node, parent) => {
    if (!isUi && node.type === "JSXOpeningElement") checkElement(node);
    if (node.type !== "JSXAttribute") return;
    const name = jsxName(node["name"]);
    if (name === "data-testid") add(node, "testId", name);
    if (name === "style") checkStyle(node["value"]);
    const elementName = parent?.type === "JSXOpeningElement" ? parent["name"] : undefined;
    const elementText = jsxName(elementName);
    const intrinsic =
      !ast.isAstNode(elementName) ||
      elementName.type === "JSXNamespacedName" ||
      (elementText !== undefined && /^[a-z]/.test(elementText));
    if (name !== undefined && PRESENTATION.test(name) && intrinsic) {
      checkLeaves(node["value"], (leaf, text) => {
        const kind = presentationKind(name, text, tokens);
        if (kind !== undefined) add(leaf, kind, `${name}: ${text}`);
      });
    }
  });
  ast.walkAst(root, (node) => {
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

/** `index.html` の開始タグを、コメントを除いて読む。 */
function htmlTags(sourceText: string): { offset: number; name: string; attributes: Map<string, string> }[] {
  const source = sourceText.replace(/<!--[^]*?-->/g, (comment) => comment.replace(/[^\n]/g, " "));
  return Array.from(source.matchAll(/<([a-z][\w-]*)((?:"[^"]*"|'[^']*'|[^"'>])*)>/gi)).map((tag) => ({
    offset: tag.index,
    name: (tag[1] ?? "").toLowerCase(),
    attributes: new Map(
      Array.from((tag[2] ?? "").matchAll(/([^\s=/"']+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"']+)))?/g)).map(
        ([, name = "", double, single, bare]) => [name.toLowerCase(), double ?? single ?? bare ?? ""],
      ),
    ),
  }));
}

const scanHtml = (sourceText: string, tokens: ReadonlySet<string>): Found[] =>
  htmlTags(sourceText).flatMap(({ offset, name, attributes }) => {
    const role = attributes.get("role") ?? "";
    const found: Omit<Found, "offset">[] = [];
    if (RAW_ELEMENTS.has(name)) found.push({ kind: "element", text: `<${name}>` });
    else if (RAW_ROLES.test(role)) found.push({ kind: "element", text: `role="${role}"` });
    if (attributes.has("data-testid")) found.push({ kind: "testId", text: "data-testid" });
    found.push(...scanCss(`style{${attributes.get("style") ?? ""}}`, tokens));
    for (const [attribute, text] of attributes) {
      const kind = PRESENTATION.test(attribute) ? presentationKind(attribute, text, tokens) : undefined;
      if (kind !== undefined) found.push({ kind, text: `${attribute}: ${text}` });
    }
    return found.map((entry) => ({ ...entry, offset }));
  });

type ClassPart = { text: string; hasStatic: boolean };

const classPart = (value: unknown): ClassPart => {
  if (!ast.isAstNode(value)) return { text: "*", hasStatic: false };
  const staticText = ast.staticStringText(value);
  if (staticText !== undefined) return { text: staticText, hasStatic: staticText.trim() !== "" };
  if (value.type === "BinaryExpression" && value["operator"] === "+") {
    const left = classPart(value["left"]);
    const right = classPart(value["right"]);
    return { text: left.text + right.text, hasStatic: left.hasStatic || right.hasStatic };
  }
  if (value.type === "TemplateLiteral") {
    const quasis = ast.nodeChildren(value["quasis"]);
    const expressions = ast.nodeChildren(value["expressions"]);
    if (quasis.length !== expressions.length + 1) return { text: "*", hasStatic: false };
    let text = ast.templatePartText(quasis[0]);
    let hasStatic = text.trim() !== "";
    for (const [index, expression] of expressions.entries()) {
      const expressionText = ast.staticStringText(expression);
      if (expressionText === undefined) text += "*";
      else {
        text += expressionText;
        if (expressionText.trim() !== "") hasStatic = true;
      }
      const quasi = ast.templatePartText(quasis[index + 1]);
      text += quasi;
      if (quasi.trim() !== "") hasStatic = true;
    }
    return { text, hasStatic };
  }
  return { text: "*", hasStatic: false };
};

const concatenatedClassText = (value: ast.AstNode): string | undefined => {
  const part = classPart(value);
  return part.hasStatic ? part.text : undefined;
};

/**
 * `class` に渡した式から、同じファイルの中でたどれる文字列を集め、当たるクラス名の正規表現を返す。
 * `pw-tone-${tone}` のように組み立てた名前は、式の所を何にでも当てるので、形が同じ使っていないクラスは見つからない。
 */
function classPatterns(root: ast.AstNode): RegExp[] {
  const bindingOf = bindingsOf(root);
  const resolve = resolver(bindingOf);
  const texts: string[] = [];
  const seen = new Set<ast.AstNode>();
  const collect = (value: unknown): void => {
    if (!ast.isAstNode(value) || seen.has(value)) return;
    seen.add(value);
    // 比べる相手の文字列は、付けるクラスではない。
    if (value.type === "BinaryExpression" && value["operator"] !== "+") return;
    if (value.type === "BinaryExpression" || value.type === "TemplateLiteral") {
      const concatenated = concatenatedClassText(value);
      if (concatenated !== undefined) texts.push(concatenated);
    }
    // `classes.primary` のように選ぶ値が決まるときは、その値だけをたどる。
    const chosen = value.type === "MemberExpression" ? resolve(value) : undefined;
    if (chosen !== undefined) return collect(chosen);
    if (value.type === "Identifier") collect(bindingOf(value));
    if (value.type === "Property") texts.push(ast.staticKeyText(value["key"], value["computed"]) ?? "");
    if (value.type === "Literal" && typeof value["value"] === "string") texts.push(value["value"]);
    for (const child of ast.childAstNodes(value)) collect(child);
  };
  ast.walkAst(root, (node) => {
    const name =
      node.type === "JSXAttribute"
        ? jsxName(node["name"])
        : node.type === "Property"
          ? ast.staticKeyText(node["key"], node["computed"])
          : undefined;
    if (name !== undefined && /^class(?:Name)?$/.test(name)) collect(node["value"]);
    const callee = node.type === "CallExpression" && ast.isAstNode(node["callee"]) ? node["callee"] : undefined;
    const target = callee !== undefined && ast.isAstNode(callee["object"]) ? callee["object"] : undefined;
    if (ast.staticKeyText(target?.["property"], target?.["computed"]) === "classList") {
      const method = ast.staticKeyText(callee?.["property"], callee?.["computed"]);
      const args = ast.nodeChildren(node["arguments"]);
      const added = method === "add" ? args : method === "toggle" ? args.slice(0, 1) : [];
      for (const argument of method === "replace" ? args.slice(1) : added) collect(argument);
    }
  });
  return patternsOf(texts);
}

const patternsOf = (texts: readonly string[]): RegExp[] =>
  texts
    .flatMap((text) => text.split(/\s+/))
    .filter((name) => /^[a-z_*][\w*-]*$/i.test(name))
    .map((name) => new RegExp(`^${name.replaceAll("*", "[\\w-]*")}$`));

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
  // generated/ は、client:dev とビルド（.storybook の下は Storybook）がトークンの正本から作る CSS。
  const generated = [`${RENDERER}/generated/`, `${UI}/.storybook/generated/`];
  const styles = files(/\.css$/).filter(({ path }) => !generated.some((directory) => path.startsWith(directory)));

  const pages = files(/\.html$/);
  const used = [
    ...sources.flatMap(({ root }) => classPatterns(root)),
    ...pages.flatMap(({ text }) => patternsOf(htmlTags(text).map(({ attributes }) => attributes.get("class") ?? ""))),
  ];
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
    ...pages.map((file) => ({ ...file, found: scanHtml(file.text, tokens) })),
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
