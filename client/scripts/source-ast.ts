import { parseSync } from "@tsrx/oxc/parser";

export interface AstNode {
  type: string;
  start?: number;
  end?: number;
  alternate?: unknown;
  arguments?: unknown;
  body?: unknown;
  callee?: unknown;
  computed?: unknown;
  consequent?: unknown;
  expression?: unknown;
  expressions?: unknown;
  imported?: unknown;
  key?: unknown;
  kind?: unknown;
  left?: unknown;
  local?: unknown;
  method?: unknown;
  name?: unknown;
  object?: unknown;
  operator?: unknown;
  properties?: unknown;
  property?: unknown;
  quasis?: unknown;
  raw?: unknown;
  right?: unknown;
  source?: unknown;
  specifiers?: unknown;
  value?: unknown;
  [key: string]: unknown;
}

export function parseSource(fileName: string, sourceText: string): AstNode {
  const result = parseSync(fileName, sourceText, {
    sourceType: "module",
    range: true,
    preserveParens: true,
  });
  if (result.program === null || result.errors.length > 0) {
    const detail = result.errors.map((error) => error.message).join("\n");
    throw new Error(`${fileName} を解析できません${detail === "" ? "" : `: ${detail}`}`);
  }
  return result.program as unknown as AstNode;
}

export function isAstNode(value: unknown): value is AstNode {
  return typeof value === "object" && value !== null && typeof (value as { type?: unknown }).type === "string";
}

export function walkAst(root: AstNode, visit: (node: AstNode, parent: AstNode | undefined) => void): void {
  function walk(node: AstNode, parent: AstNode | undefined): void {
    visit(node, parent);
    for (const [key, value] of Object.entries(node)) {
      if (key === "parent") continue;
      if (Array.isArray(value)) {
        for (const child of value) {
          if (isAstNode(child)) walk(child, node);
        }
      } else if (isAstNode(value)) {
        walk(value, node);
      }
    }
  }
  walk(root, undefined);
}

export function nodeChildren(value: unknown): AstNode[] {
  return Array.isArray(value) ? value.filter(isAstNode) : [];
}

export function staticStringText(expression: AstNode | null | undefined): string | undefined {
  let current = expression;
  while (
    current !== null &&
    current !== undefined &&
    [
      "ParenthesizedExpression",
      "TSAsExpression",
      "TSTypeAssertion",
      "TSSatisfiesExpression",
      "TSNonNullExpression",
    ].includes(current.type)
  ) {
    current = isAstNode(current.expression) ? current.expression : undefined;
  }
  if (current?.type === "Literal" && typeof current.value === "string") return current.value;
  if (current?.type === "TemplateLiteral" && nodeChildren(current.expressions).length === 0) {
    return nodeChildren(current.quasis)
      .map((quasi) => {
        const value = quasi.value as { cooked?: unknown; raw?: unknown } | undefined;
        return typeof value?.cooked === "string" ? value.cooked : typeof value?.raw === "string" ? value.raw : "";
      })
      .join("");
  }
  return undefined;
}

export function lineAndColumn(sourceText: string, offset: number): { line: number; column: number } {
  let line = 1;
  let lineStart = 0;
  for (let index = 0; index < offset; index += 1) {
    if (sourceText.charCodeAt(index) === 10) {
      line += 1;
      lineStart = index + 1;
    }
  }
  return { line, column: offset - lineStart + 1 };
}
