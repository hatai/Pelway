import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import * as ts from "typescript";

export interface UiTextIssue {
  file: string;
  line: number;
  column: number;
  kind: "jsx-text" | "jsx-attribute";
  text: string;
}

const USER_VISIBLE_ATTRIBUTES = new Set(["alt", "aria-label", "placeholder", "title"]);

function issue(sourceFile: ts.SourceFile, node: ts.Node, kind: UiTextIssue["kind"], text: string): UiTextIssue {
  const position = sourceFile.getLineAndCharacterOfPosition(node.getStart(sourceFile));
  return {
    file: sourceFile.fileName,
    line: position.line + 1,
    column: position.character + 1,
    kind,
    text,
  };
}

function hardcodedTexts(expression: ts.Expression): string[] {
  if (ts.isStringLiteral(expression) || ts.isNoSubstitutionTemplateLiteral(expression)) return [expression.text];
  if (
    ts.isParenthesizedExpression(expression) ||
    ts.isAsExpression(expression) ||
    ts.isTypeAssertionExpression(expression) ||
    ts.isSatisfiesExpression(expression) ||
    ts.isNonNullExpression(expression)
  ) {
    return hardcodedTexts(expression.expression);
  }
  if (ts.isConditionalExpression(expression)) {
    return [...hardcodedTexts(expression.whenTrue), ...hardcodedTexts(expression.whenFalse)];
  }
  if (ts.isTemplateExpression(expression)) {
    const staticText = expression.head.text + expression.templateSpans.map((span) => span.literal.text).join("");
    return [
      ...(staticText.trim() === "" ? [] : [staticText]),
      ...expression.templateSpans.flatMap((span) => hardcodedTexts(span.expression)),
    ];
  }
  if (ts.isBinaryExpression(expression) && expression.operatorToken.kind === ts.SyntaxKind.PlusToken) {
    return [...hardcodedTexts(expression.left), ...hardcodedTexts(expression.right)];
  }
  return [];
}

export function scanUiText(fileName: string, sourceText: string): UiTextIssue[] {
  const sourceFile = ts.createSourceFile(fileName, sourceText, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const issues: UiTextIssue[] = [];

  function visit(node: ts.Node): void {
    if (ts.isJsxText(node)) {
      const text = node.getText(sourceFile).trim();
      if (text !== "") issues.push(issue(sourceFile, node, "jsx-text", text));
    }

    if (ts.isJsxExpression(node) && node.expression !== undefined && !ts.isJsxAttribute(node.parent)) {
      for (const text of hardcodedTexts(node.expression)) {
        issues.push(issue(sourceFile, node.expression, "jsx-text", text));
      }
    }

    if (ts.isJsxAttribute(node) && USER_VISIBLE_ATTRIBUTES.has(node.name.getText(sourceFile))) {
      const initializer = node.initializer;
      if (initializer !== undefined && ts.isStringLiteral(initializer)) {
        issues.push(issue(sourceFile, initializer, "jsx-attribute", initializer.text));
      } else if (initializer !== undefined && ts.isJsxExpression(initializer) && initializer.expression !== undefined) {
        for (const text of hardcodedTexts(initializer.expression)) {
          issues.push(issue(sourceFile, initializer.expression, "jsx-attribute", text));
        }
      }
    }

    ts.forEachChild(node, visit);
  }

  visit(sourceFile);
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
