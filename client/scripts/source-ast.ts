import { lstatSync, readdirSync, readFileSync, realpathSync } from "node:fs";
import { isAbsolute, join, relative, resolve, sep } from "node:path";
import { parseSync } from "@tsrx/oxc/parser";

export interface AstNode {
  type: string;
  start?: number;
  end?: number;
  [key: string]: unknown;
}

export function parseSource(fileName: string, sourceText: string): AstNode {
  const result = parseSync(fileName, sourceText, { sourceType: "module", range: true, preserveParens: true });
  if (result.program === null || result.errors.length > 0) {
    const detail = result.errors.map((error) => error.message).join("\n");
    throw new Error(`${fileName} を解析できません${detail === "" ? "" : `: ${detail}`}`);
  }
  const program = result.program as unknown as AstNode;
  program["moduleInfo"] = result.module;
  return program;
}

export function isAstNode(value: unknown): value is AstNode {
  return typeof value === "object" && value !== null && typeof (value as { type?: unknown }).type === "string";
}

export function childAstNodes(node: AstNode): AstNode[] {
  return Object.entries(node).flatMap(([key, value]) =>
    key === "parent" ? [] : Array.isArray(value) ? value.filter(isAstNode) : isAstNode(value) ? [value] : [],
  );
}

export function walkAst(root: AstNode, visit: (node: AstNode, parent: AstNode | undefined) => void): void {
  const walk = (node: AstNode, parent: AstNode | undefined): void => {
    visit(node, parent);
    for (const child of childAstNodes(node)) walk(child, node);
  };
  walk(root, undefined);
}

export function nodeChildren(value: unknown): AstNode[] {
  return Array.isArray(value) ? value.filter(isAstNode) : [];
}

const EXPRESSION_WRAPPER =
  /^(?:ChainExpression|ParenthesizedExpression|TSAsExpression|TSTypeAssertion|TSSatisfiesExpression|TSNonNullExpression)$/;

export function unwrapExpression(expression: AstNode | null | undefined): AstNode | undefined {
  let current = expression ?? undefined;
  while (current !== undefined && EXPRESSION_WRAPPER.test(current.type)) {
    current = isAstNode(current["expression"]) ? current["expression"] : undefined;
  }
  return current;
}

export function templatePartText(quasi: AstNode | undefined): string {
  const value = quasi?.["value"] as { cooked?: unknown; raw?: unknown } | undefined;
  return typeof value?.cooked === "string" ? value.cooked : typeof value?.raw === "string" ? value.raw : "";
}

export function staticStringText(expression: AstNode | null | undefined): string | undefined {
  const current = unwrapExpression(expression);
  if (current?.type === "Literal" && typeof current["value"] === "string") return current["value"];
  if (current?.type === "BinaryExpression" && current["operator"] === "+") {
    const left = staticStringText(isAstNode(current["left"]) ? current["left"] : undefined);
    const right = staticStringText(isAstNode(current["right"]) ? current["right"] : undefined);
    return left === undefined || right === undefined ? undefined : left + right;
  }
  if (current?.type !== "TemplateLiteral") return undefined;
  const quasis = nodeChildren(current["quasis"]);
  const expressions = nodeChildren(current["expressions"]);
  if (quasis.length !== expressions.length + 1) return undefined;
  let text = templatePartText(quasis[0]);
  for (const [index, part] of expressions.entries()) {
    const partText = staticStringText(part);
    if (partText === undefined) return undefined;
    text += partText + templatePartText(quasis[index + 1]);
  }
  return text;
}

export function staticKeyText(key: unknown, computed: unknown): string | undefined {
  const node = isAstNode(key) ? key : undefined;
  if (computed === true) return staticStringText(node);
  if (node?.type === "Identifier" && typeof node["name"] === "string") return node["name"];
  return node?.type === "Literal" && ["string", "number"].includes(typeof node["value"])
    ? String(node["value"])
    : undefined;
}

export function lineAndColumn(sourceText: string, offset: number): { line: number; column: number } {
  const before = sourceText.slice(0, offset).split("\n");
  return { line: before.length, column: (before.at(-1)?.length ?? 0) + 1 };
}

function statWithoutSymlink(path: string, label: string) {
  const stat = lstatSync(path);
  if (stat.isSymbolicLink()) throw new Error(`${label} に symlink は使えません: ${path}`);
  return stat;
}

function assertInsideBoundary(path: string, boundary: string | undefined, label: string): void {
  if (boundary === undefined) return;
  const lexicalBoundary = resolve(boundary);
  const relativePath = relative(lexicalBoundary, resolve(path));
  if (relativePath === ".." || relativePath.startsWith(`..${sep}`) || isAbsolute(relativePath)) {
    throw new Error(`${label} が固定ルートの外にあります: ${path}`);
  }
  let current = lexicalBoundary;
  for (const part of relativePath.split(sep).filter((part) => part !== "")) {
    current = join(current, part);
    statWithoutSymlink(current, label);
  }
}

export function readRegularFile(path: string, boundary?: string): string {
  assertInsideBoundary(path, boundary, "読み込み対象");
  if (!statWithoutSymlink(path, "読み込み対象").isFile()) throw new Error(`通常ファイルではありません: ${path}`);
  return readFileSync(path, "utf8");
}

export function sourceFilesInRoots(
  roots: readonly string[],
  boundary?: string,
  pattern = /(?<!\.(?:test|stories))\.tsx?$/,
): string[] {
  const files: string[] = [];
  const walkDirectory = (directory: string, rootRealPath: string): void => {
    for (const entry of readdirSync(directory, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      const path = join(directory, entry.name);
      if (entry.isSymbolicLink()) throw new Error(`走査対象に symlink は使えません: ${path}`);
      if (entry.isDirectory()) {
        if (!["dist", "node_modules"].includes(entry.name)) walkDirectory(path, rootRealPath);
      } else if (pattern.test(entry.name)) {
        if (!entry.isFile()) throw new Error(`走査対象が通常ファイルではありません: ${path}`);
        const realPath = realpathSync(path);
        if (!realPath.startsWith(`${rootRealPath}${sep}`)) throw new Error(`走査ルートの外の実体パスです: ${path}`);
        files.push(realPath);
      }
    }
  };
  for (const root of roots) {
    assertInsideBoundary(root, boundary, "走査ルート");
    if (!statWithoutSymlink(root, "走査ルート").isDirectory())
      throw new Error(`走査ルートがディレクトリではありません: ${root}`);
    walkDirectory(realpathSync(root), realpathSync(root));
  }
  return files.sort();
}
