import { join, relative } from "node:path";
import * as ast from "./source-ast";

type Issue = { file: string; line: number; column: number; kind: "jsx-text" | "jsx-attribute"; text: string };

const USER_VISIBLE_ATTRIBUTES = new Set(["alt", "aria-label", "placeholder", "title"]);

const issue = (sourceText: string, fileName: string, node: ast.AstNode, kind: Issue["kind"], text: string): Issue => {
  const position = ast.lineAndColumn(sourceText, node.start ?? 0);
  return { file: fileName, line: position.line, column: position.column, kind, text };
};

const templateStaticText = (expression: ast.AstNode): string =>
  ast.nodeChildren(expression["quasis"]).map(ast.templatePartText).join("");

const childNodes = (parts: unknown[]): ast.AstNode[] => parts.filter(ast.isAstNode);
const childTexts = (parts: unknown[], texts: (expression: ast.AstNode) => string[]): string[] =>
  childNodes(parts).flatMap(texts);

const hardcodedTexts: (expression: ast.AstNode, preserveEmptyStaticTemplate?: boolean) => string[] = (
  expression,
  preserveEmptyStaticTemplate = false,
) => {
  const current = ast.unwrapExpression(expression) ?? expression;
  const childHardcodedTexts = (part: ast.AstNode): string[] => hardcodedTexts(part, preserveEmptyStaticTemplate);
  if (current.type === "Literal" && typeof current["value"] === "string") return [current["value"]];
  if (current.type === "ConditionalExpression") {
    return childTexts([current["consequent"], current["alternate"]], childHardcodedTexts);
  }
  if (current.type === "LogicalExpression") {
    const right = ast.isAstNode(current["right"]) ? childHardcodedTexts(current["right"]) : [];
    return current["operator"] === "&&"
      ? right
      : [...(ast.isAstNode(current["left"]) ? childHardcodedTexts(current["left"]) : []), ...right];
  }
  if (current.type === "ArrayExpression") {
    return ast
      .nodeChildren(current["elements"])
      .flatMap((element) =>
        childHardcodedTexts(
          element.type === "SpreadElement" && ast.isAstNode(element["argument"]) ? element["argument"] : element,
        ),
      );
  }
  if (current.type === "TemplateLiteral") {
    const staticText = templateStaticText(current);
    const trimmedText = staticText.trim();
    const expressions = ast.nodeChildren(current["expressions"]);
    return [
      ...(trimmedText === ""
        ? preserveEmptyStaticTemplate && expressions.length === 0
          ? [staticText]
          : []
        : [trimmedText]),
      ...expressions.flatMap(childHardcodedTexts),
    ];
  }
  if (current.type === "BinaryExpression" && current["operator"] === "+") {
    return childTexts([current["left"], current["right"]], childHardcodedTexts);
  }
  return [];
};

const attributeHardcodedTexts = (attribute: string, expression: ast.AstNode): string[] =>
  hardcodedTexts(expression, true).filter((text) => attribute !== "alt" || text !== "");

const attributeName = (node: ast.AstNode): string | undefined => {
  const name = ast.isAstNode(node["name"]) ? node["name"] : undefined;
  return name?.type === "JSXIdentifier" && typeof name["name"] === "string" ? name["name"] : undefined;
};

const spreadAttributeTexts: (argument: ast.AstNode) => Array<{ node: ast.AstNode; text: string }> = (argument) => {
  const object = ast.unwrapExpression(argument);
  if (object?.type === "LogicalExpression") {
    const parts = object["operator"] === "&&" ? [object["right"]] : [object["left"], object["right"]];
    return childNodes(parts).flatMap(spreadAttributeTexts);
  }
  if (object?.type === "ConditionalExpression") {
    return childNodes([object["consequent"], object["alternate"]]).flatMap(spreadAttributeTexts);
  }
  if (object?.type !== "ObjectExpression") return [];
  return ast.nodeChildren(object["properties"]).flatMap((property) => {
    if (property.type === "SpreadElement") {
      return ast.isAstNode(property["argument"]) ? spreadAttributeTexts(property["argument"]) : [];
    }
    const attribute = ast.staticKeyText(property["key"], property["computed"]);
    if (property.type !== "Property" || attribute === undefined || !USER_VISIBLE_ATTRIBUTES.has(attribute)) return [];
    return ast.isAstNode(property["value"])
      ? attributeHardcodedTexts(attribute, property["value"]).map((text) => ({
          node: property["value"] as ast.AstNode,
          text,
        }))
      : [];
  });
};

export function scanUiText(fileName: string, sourceText: string): Issue[] {
  const issues: Issue[] = [];
  const addExpressions = (node: ast.AstNode, kind: Issue["kind"]): void => {
    for (const text of hardcodedTexts(node)) issues.push(issue(sourceText, fileName, node, kind, text));
  };
  const addAttributeExpressions = (attribute: string, node: ast.AstNode): void => {
    for (const text of attributeHardcodedTexts(attribute, node)) {
      issues.push(issue(sourceText, fileName, node, "jsx-attribute", text));
    }
  };

  ast.walkAst(ast.parseSource(fileName, sourceText), (node, parent) => {
    if (node.type === "JSXText") {
      const raw =
        typeof node["raw"] === "string" ? node["raw"] : typeof node["value"] === "string" ? node["value"] : "";
      if (raw.trim() !== "") issues.push(issue(sourceText, fileName, node, "jsx-text", raw.trim()));
    }
    const bodyContainer = node.type === "JSXExpressionContainer" && parent?.type !== "JSXAttribute";
    if (bodyContainer && ast.isAstNode(node["expression"])) addExpressions(node["expression"], "jsx-text");
    const attribute = node.type === "JSXAttribute" ? attributeName(node) : undefined;
    if (node.type === "JSXAttribute" && attribute !== undefined && USER_VISIBLE_ATTRIBUTES.has(attribute)) {
      const value = ast.isAstNode(node["value"]) ? node["value"] : undefined;
      if (value?.type === "Literal" && typeof value["value"] === "string") {
        addAttributeExpressions(attribute, value);
      } else if (value?.type === "JSXExpressionContainer" && ast.isAstNode(value["expression"])) {
        addAttributeExpressions(attribute, value["expression"]);
      }
    }
    if (node.type === "JSXSpreadAttribute" && ast.isAstNode(node["argument"])) {
      for (const found of spreadAttributeTexts(node["argument"])) {
        issues.push(issue(sourceText, fileName, found.node, "jsx-attribute", found.text));
      }
    }
  });
  return issues;
}

export function runUiTextCheck(clientDir: string, err: (line: string) => void = console.error): number {
  const roots = [join(clientDir, "apps/desktop/src/renderer"), join(clientDir, "packages/ui")];
  const failures = ast.sourceFilesInRoots(roots, clientDir).flatMap((file) =>
    scanUiText(file, ast.readRegularFile(file, clientDir)).map((found) => {
      const displayPath = relative(clientDir, file).replaceAll("\\", "/");
      return `${displayPath}:${found.line}:${found.column} ${found.kind} のべた書き: ${found.text}`;
    }),
  );
  for (const failure of failures) err(failure);
  return failures.length === 0 ? 0 : 1;
}

if (import.meta.main) {
  process.exit(runUiTextCheck(join(import.meta.dirname, "..")));
}
