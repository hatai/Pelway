import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { isAstNode, lineAndColumn, nodeChildren, parseSource, walkAst, type AstNode } from "./source-ast";

export interface UiTextIssue {
  file: string;
  line: number;
  column: number;
  kind: "jsx-text" | "jsx-attribute";
  text: string;
}

const USER_VISIBLE_ATTRIBUTES = new Set(["alt", "aria-label", "placeholder", "title"]);

function issue(
  sourceText: string,
  fileName: string,
  node: AstNode,
  kind: UiTextIssue["kind"],
  text: string,
): UiTextIssue {
  const position = lineAndColumn(sourceText, typeof node.start === "number" ? node.start : 0);
  return {
    file: fileName,
    line: position.line,
    column: position.column,
    kind,
    text,
  };
}

function templateStaticText(expression: AstNode): string {
  return nodeChildren(expression.quasis)
    .map((quasi) => {
      const value = quasi.value as { cooked?: unknown; raw?: unknown } | undefined;
      return typeof value?.cooked === "string" ? value.cooked : typeof value?.raw === "string" ? value.raw : "";
    })
    .join("");
}

function hardcodedTexts(expression: AstNode): string[] {
  if (expression.type === "Literal" && typeof expression.value === "string") return [expression.value];
  if (
    [
      "ParenthesizedExpression",
      "TSAsExpression",
      "TSTypeAssertion",
      "TSSatisfiesExpression",
      "TSNonNullExpression",
    ].includes(expression.type) &&
    isAstNode(expression.expression)
  ) {
    return hardcodedTexts(expression.expression);
  }
  if (expression.type === "ConditionalExpression") {
    return [
      ...(isAstNode(expression.consequent) ? hardcodedTexts(expression.consequent) : []),
      ...(isAstNode(expression.alternate) ? hardcodedTexts(expression.alternate) : []),
    ];
  }
  if (expression.type === "TemplateLiteral") {
    const staticText = templateStaticText(expression);
    return [
      ...(staticText.trim() === "" ? [] : [staticText]),
      ...nodeChildren(expression.expressions).flatMap((child) => hardcodedTexts(child)),
    ];
  }
  if (expression.type === "BinaryExpression" && expression.operator === "+") {
    return [
      ...(isAstNode(expression.left) ? hardcodedTexts(expression.left) : []),
      ...(isAstNode(expression.right) ? hardcodedTexts(expression.right) : []),
    ];
  }
  return [];
}

function attributeName(node: AstNode): string | undefined {
  const name = isAstNode(node.name) ? node.name : undefined;
  return name?.type === "JSXIdentifier" && typeof name.name === "string" ? name.name : undefined;
}

export function scanUiText(fileName: string, sourceText: string): UiTextIssue[] {
  const issues: UiTextIssue[] = [];

  walkAst(parseSource(fileName, sourceText), (node, parent) => {
    if (node.type === "JSXText") {
      const raw = typeof node.raw === "string" ? node.raw : typeof node.value === "string" ? node.value : "";
      const text = raw.trim();
      if (text !== "") issues.push(issue(sourceText, fileName, node, "jsx-text", text));
    }

    if (node.type === "JSXExpressionContainer" && isAstNode(node.expression) && parent?.type !== "JSXAttribute") {
      for (const text of hardcodedTexts(node.expression)) {
        issues.push(issue(sourceText, fileName, node.expression, "jsx-text", text));
      }
    }

    if (node.type === "JSXAttribute" && USER_VISIBLE_ATTRIBUTES.has(attributeName(node) ?? "")) {
      const value = isAstNode(node.value) ? node.value : undefined;
      if (value?.type === "Literal" && typeof value.value === "string") {
        issues.push(issue(sourceText, fileName, value, "jsx-attribute", value.value));
      } else if (value?.type === "JSXExpressionContainer" && isAstNode(value.expression)) {
        for (const text of hardcodedTexts(value.expression)) {
          issues.push(issue(sourceText, fileName, value.expression, "jsx-attribute", text));
        }
      }
    }
  });

  return issues;
}

function sourceFilesIn(directory: string): string[] {
  const files: string[] = [];
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    const path = join(directory, entry.name);
    if (entry.isDirectory()) {
      files.push(...sourceFilesIn(path));
    } else if (/\.tsx?$/.test(entry.name) && !/\.test\.tsx?$/.test(entry.name)) {
      files.push(path);
    }
  }
  return files;
}

export function runUiTextCheck(clientDir: string, err: (line: string) => void = console.error): number {
  const roots = [join(clientDir, "apps/desktop/src/renderer"), join(clientDir, "packages/ui")];
  const failures: string[] = [];
  for (const root of roots) {
    for (const file of sourceFilesIn(root)) {
      for (const found of scanUiText(file, readFileSync(file, "utf8"))) {
        const displayPath = relative(clientDir, file).replaceAll("\\", "/");
        failures.push(`${displayPath}:${found.line}:${found.column} ${found.kind} のべた書き: ${found.text}`);
      }
    }
  }
  for (const failure of failures) err(failure);
  return failures.length === 0 ? 0 : 1;
}

if (import.meta.main) {
  process.exit(runUiTextCheck(join(import.meta.dirname, "..")));
}
