import { join } from "node:path";
import { PLACEHOLDER } from "../packages/i18n/src/placeholder";
import * as ast from "./source-ast";

type Entry = { key: string; text: string };

const LOCALES = ["ja", "en"] as const;
const KEY_FUNCTIONS = new Set(["message", "text"]);

function catalogEntries(fileName: string, program: ast.AstNode, locale: string): Entry[] {
  const declarators = ast
    .nodeChildren(program["body"])
    .map((statement) => (ast.isAstNode(statement["declaration"]) ? statement["declaration"] : statement))
    .flatMap((declaration) => ast.nodeChildren(declaration["declarations"]));
  const found = declarators.find((node) => ast.isAstNode(node["id"]) && node["id"]["name"] === locale);
  const object = ast.unwrapExpression(ast.isAstNode(found?.["init"]) ? found["init"] : undefined);
  if (object?.type !== "ObjectExpression") throw new Error(`${fileName} に ${locale} のカタログがありません`);
  return ast.nodeChildren(object["properties"]).map((property) => {
    const key = ast.staticKeyText(property["key"], property["computed"]);
    const text = ast.staticStringText(ast.isAstNode(property["value"]) ? property["value"] : undefined);
    if (key === undefined || text === undefined) {
      throw new Error(`${fileName} の ${locale} に、キーと文言を文字列で書いていない項目があります: ${key ?? "?"}`);
    }
    return { key, text };
  });
}

const placeholders = (text: string): string =>
  [...new Set([...text.matchAll(PLACEHOLDER)].map((match) => match[1]))].sort().join(", ") || "なし";

export function checkCatalog(fileName: string, sourceText: string, used: ReadonlySet<string>): string[] {
  const program = ast.parseSource(fileName, sourceText);
  const failures: string[] = [];
  const [ja, en] = LOCALES.map((locale) => {
    const texts = new Map<string, string>();
    for (const { key, text } of catalogEntries(fileName, program, locale)) {
      if (texts.has(key)) failures.push(`${locale} で重複したキー: ${key}`);
      texts.set(key, text);
    }
    return texts;
  }) as [Map<string, string>, Map<string, string>];
  for (const key of new Set([...ja.keys(), ...en.keys()])) {
    const jaText = ja.get(key);
    const enText = en.get(key);
    if (jaText === undefined) failures.push(`ja に無いキー: ${key}`);
    else if (enText === undefined) failures.push(`en に無いキー: ${key}`);
    else if (placeholders(jaText) !== placeholders(enText)) {
      failures.push(`プレースホルダが違うキー: ${key}（ja: ${placeholders(jaText)} / en: ${placeholders(enText)}）`);
    }
    if (!used.has(key)) failures.push(`どこからも使われないキー: ${key}`);
  }
  return failures;
}

const child = (node: ast.AstNode | undefined, name: string): ast.AstNode | undefined => {
  const value = node?.[name];
  return ast.isAstNode(value) ? value : undefined;
};

const identifierName = (node: ast.AstNode | undefined): string | undefined =>
  node?.type === "Identifier" && typeof node["name"] === "string" ? node["name"] : undefined;

function mentionsMessageKey(type: ast.AstNode | undefined): boolean {
  let found = false;
  if (type !== undefined) ast.walkAst(type, (node) => (found ||= identifierName(node) === "MessageKey"));
  return found;
}

/** 値になる部分だけを返す。条件・比較・型・プロパティ名に書いた文字列はキーにならない。 */
function valueNodes(node: ast.AstNode): (ast.AstNode | undefined)[] {
  if (node.type.startsWith("TS") || node.type === "BinaryExpression") return [];
  if (node.type === "ConditionalExpression") return [child(node, "consequent"), child(node, "alternate")];
  if (node.type === "SwitchCase") return ast.nodeChildren(node["consequent"]);
  if (node.type === "Property") return [child(node, "value")];
  if (node.type === "MemberExpression") return [child(node, "object")];
  if (node.type === "VariableDeclarator") return [child(node, "init")];
  return ast.childAstNodes(node);
}

/**
 * 使用に数えるのは、message・text のキーの引数と、MessageKey と型を書いた宣言の中の文字列。
 * 引数の名前は同じファイルの定義を名前だけでたどる（スコープは見ない）。
 * たどれない使い方は未使用として失敗するので、定義に MessageKey と型を書いて直す。
 */
export function referencedKeys(fileName: string, sourceText: string): Set<string> {
  const program = ast.parseSource(fileName, sourceText);
  const functions = new Set<string>();
  const namespaces = new Set<string>();
  const definitions = new Map<string, ast.AstNode[]>();
  const define = (name: string | undefined, value: ast.AstNode | undefined): void => {
    if (name !== undefined && value !== undefined) definitions.set(name, [...(definitions.get(name) ?? []), value]);
  };
  ast.walkAst(program, (node) => {
    if (node.type === "VariableDeclarator") define(identifierName(child(node, "id")), child(node, "init"));
    if (node.type === "FunctionDeclaration") define(identifierName(child(node, "id")), child(node, "body"));
    if (node.type !== "ImportDeclaration" || child(node, "source")?.["value"] !== "@pelway/i18n") return;
    for (const specifier of ast.nodeChildren(node["specifiers"])) {
      const local = identifierName(child(specifier, "local"));
      if (local === undefined) continue;
      if (specifier.type === "ImportNamespaceSpecifier") namespaces.add(local);
      else if (KEY_FUNCTIONS.has(identifierName(child(specifier, "imported")) ?? "")) functions.add(local);
    }
  });

  const keys = new Set<string>();
  const visited = new Set<ast.AstNode>();
  const collect = (expression: ast.AstNode | undefined): void => {
    const node = ast.unwrapExpression(expression);
    if (node === undefined || visited.has(node)) return;
    visited.add(node);
    const text = ast.staticStringText(node);
    if (text !== undefined) keys.add(text);
    else if (node.type === "Identifier") definitions.get(identifierName(node) ?? "")?.forEach(collect);
    else valueNodes(node).forEach(collect);
  };
  const isKeyFunction = (callee: ast.AstNode | undefined): boolean =>
    callee?.type === "MemberExpression"
      ? namespaces.has(identifierName(child(callee, "object")) ?? "") &&
        KEY_FUNCTIONS.has(identifierName(child(callee, "property")) ?? "")
      : functions.has(identifierName(callee) ?? "");
  ast.walkAst(program, (node) => {
    if (node.type === "CallExpression" && isKeyFunction(child(node, "callee"))) {
      collect(ast.nodeChildren(node["arguments"])[1]);
    }
    if (mentionsMessageKey(child(child(node, "id"), "typeAnnotation"))) collect(child(node, "init"));
    if (mentionsMessageKey(child(node, "returnType"))) collect(child(node, "body"));
    if (/^TS(As|Satisfies)Expression$/.test(node.type) && mentionsMessageKey(child(node, "typeAnnotation"))) {
      collect(child(node, "expression"));
    }
  });
  return keys;
}

/** Slint 版の画面が使うキー。Slint の廃止までは、移した文言をここにあるだけで使用中と数える。 */
export function rustUsedKeys(rustSource: string): string[] {
  const code = rustSource.replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, "");
  const list = /pub const USED_KEYS[^=]*=\s*&\[([^\]]*)\]/.exec(code)?.[1];
  if (list === undefined) throw new Error("i18n.rs に USED_KEYS の宣言がありません");
  return [...list.matchAll(/"([^"]+)"/g)].map((match) => match[1] ?? "");
}

export function runI18nCheck(clientDir: string, err: (line: string) => void = console.error): number {
  const repoRoot = join(clientDir, "..");
  const roots = [join(clientDir, "apps/desktop/src/renderer"), join(clientDir, "packages/ui")];
  const used = new Set(
    rustUsedKeys(ast.readRegularFile(join(repoRoot, "crates/pelway-client-ui/src/i18n.rs"), repoRoot)),
  );
  for (const file of ast.sourceFilesInRoots(roots, clientDir)) {
    for (const key of referencedKeys(file, ast.readRegularFile(file))) used.add(key);
  }
  const catalogPath = join(clientDir, "packages/i18n/src/messages.ts");
  const failures = checkCatalog("messages.ts", ast.readRegularFile(catalogPath, clientDir), used);
  for (const failure of failures) err(failure);
  return failures.length === 0 ? 0 : 1;
}

if (import.meta.main) {
  process.exit(runI18nCheck(join(import.meta.dirname, "..")));
}
