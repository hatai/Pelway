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

// 値の中の場所。文字列はプロパティ名、ANY はどれかの要素かプロパティ、CALL は関数の戻り値。
const ANY = Symbol("any");
const CALL = Symbol("call");
type Path = readonly (string | typeof ANY | typeof CALL)[];
type Source = { value: ast.AstNode; path: Path };

// 互いを指す定義をたどり続けないための上限。
const MAX_PATH = 8;

/** 型の中で MessageKey と書かれた場所を返す。 */
function messageKeyPaths(type: ast.AstNode | undefined): Path[] {
  if (type === undefined) return [];
  const under = (step: Path[number], inner: ast.AstNode | undefined): Path[] =>
    messageKeyPaths(inner).map((path) => [step, ...path]);
  switch (type.type) {
    case "TSTypeAnnotation":
    case "TSTypeOperator":
    case "TSParenthesizedType":
      return messageKeyPaths(child(type, "typeAnnotation"));
    case "TSUnionType":
      return ast.nodeChildren(type["types"]).flatMap(messageKeyPaths);
    case "TSArrayType":
      return under(ANY, child(type, "elementType"));
    case "TSFunctionType":
      return under(CALL, child(type, "returnType"));
    case "TSTypeLiteral":
      return ast.nodeChildren(type["members"]).flatMap((member) => {
        const name = ast.staticKeyText(member["key"], member["computed"]);
        return name === undefined ? [] : under(name, child(member, "typeAnnotation"));
      });
    case "TSTypeReference": {
      const name = identifierName(child(type, "typeName")) ?? "";
      const last = ast.nodeChildren(child(type, "typeArguments")?.["params"]).at(-1);
      if (name === "MessageKey") return [[]];
      if (["Readonly", "Partial", "Required"].includes(name)) return messageKeyPaths(last);
      return ["Array", "ReadonlyArray", "Record"].includes(name) ? under(ANY, last) : [];
    }
    default:
      return [];
  }
}

function returnedValues(functionNode: ast.AstNode): ast.AstNode[] {
  const body = child(functionNode, "body");
  if (body?.type !== "BlockStatement") return body === undefined ? [] : [body];
  const find = (node: ast.AstNode): ast.AstNode[] => {
    if (/Function/.test(node.type) || node.type === "ClassBody") return [];
    const returned = node.type === "ReturnStatement" ? child(node, "argument") : undefined;
    return returned === undefined ? ast.childAstNodes(node).flatMap(find) : [returned];
  };
  return find(body);
}

/** 値の path の場所にある値を、1 段だけたどる。 */
function nextSources(node: ast.AstNode, path: Path, definitions: ReadonlyMap<string, Source[]>): Source[] {
  const [step, ...rest] = path;
  const at = (value: ast.AstNode | undefined, next: Path): Source[] =>
    value === undefined ? [] : [{ value, path: next }];
  switch (node.type) {
    case "Identifier":
      return (definitions.get(identifierName(node) ?? "") ?? []).map((source) => ({
        value: source.value,
        path: [...source.path, ...path],
      }));
    case "ConditionalExpression":
      return [...at(child(node, "consequent"), path), ...at(child(node, "alternate"), path)];
    case "LogicalExpression":
      return [...at(child(node, "left"), path), ...at(child(node, "right"), path)];
    case "MemberExpression": {
      const name = ast.staticKeyText(node["property"], node["computed"]);
      return at(child(node, "object"), [name ?? ANY, ...path]);
    }
    case "CallExpression":
      return at(child(node, "callee"), [CALL, ...path]);
    case "ArrowFunctionExpression":
    case "FunctionExpression":
    case "FunctionDeclaration":
      return step === CALL ? returnedValues(node).flatMap((value) => at(value, rest)) : [];
    case "ArrayExpression":
      if (step === undefined || step === CALL) return [];
      return ast
        .nodeChildren(node["elements"])
        .flatMap((element) =>
          element.type === "SpreadElement" ? at(child(element, "argument"), path) : at(element, rest),
        );
    case "ObjectExpression":
      if (step === undefined || step === CALL) return [];
      return ast.nodeChildren(node["properties"]).flatMap((property) => {
        if (property.type === "SpreadElement") return at(child(property, "argument"), path);
        const name = ast.staticKeyText(property["key"], property["computed"]);
        return step === ANY || name === undefined || name === step ? at(child(property, "value"), rest) : [];
      });
    default:
      return [];
  }
}

/**
 * 使用に数えるのは、message・text に渡したキーと、型に MessageKey と書いた場所の文字列。
 * 名前は同じファイルの定義をたどる（スコープは見ない）。
 * たどれない使い方は未使用として失敗するので、キーを書いた宣言に MessageKey と型を書いて直す。
 */
export function referencedKeys(fileName: string, sourceText: string): Set<string> {
  const program = ast.parseSource(fileName, sourceText);
  const functions = new Set<string>();
  const namespaces = new Set<string>();
  const definitions = new Map<string, Source[]>();
  const define = (target: ast.AstNode | undefined, value: ast.AstNode | undefined, path: Path = []): void => {
    const name = identifierName(target);
    if (value === undefined) return;
    if (name !== undefined) definitions.set(name, [...(definitions.get(name) ?? []), { value, path }]);
    if (target?.type !== "ObjectPattern") return;
    for (const property of ast.nodeChildren(target["properties"])) {
      const key = ast.staticKeyText(property["key"], property["computed"]);
      if (key !== undefined) define(child(property, "value"), value, [...path, key]);
    }
  };
  ast.walkAst(program, (node) => {
    if (node.type === "VariableDeclarator") define(child(node, "id"), child(node, "init"));
    if (node.type === "AssignmentExpression") define(child(node, "left"), child(node, "right"));
    if (node.type === "FunctionDeclaration") define(child(node, "id"), node);
    if (node.type !== "ImportDeclaration" || child(node, "source")?.["value"] !== "@pelway/i18n") return;
    for (const specifier of ast.nodeChildren(node["specifiers"])) {
      const local = identifierName(child(specifier, "local"));
      if (local === undefined) continue;
      if (specifier.type === "ImportNamespaceSpecifier") namespaces.add(local);
      else if (KEY_FUNCTIONS.has(identifierName(child(specifier, "imported")) ?? "")) functions.add(local);
    }
  });

  const keys = new Set<string>();
  const collect = (expression: ast.AstNode | undefined, path: Path, active: readonly ast.AstNode[] = []): void => {
    const node = ast.unwrapExpression(expression);
    if (node === undefined || path.length > MAX_PATH || active.includes(node)) return;
    const text = ast.staticStringText(node);
    if (text === undefined) {
      for (const next of nextSources(node, path, definitions)) collect(next.value, next.path, [...active, node]);
    } else if (path.length === 0) keys.add(text);
  };
  const isKeyFunction = (callee: ast.AstNode | undefined): boolean =>
    callee?.type === "MemberExpression"
      ? namespaces.has(identifierName(child(callee, "object")) ?? "") &&
        KEY_FUNCTIONS.has(identifierName(child(callee, "property")) ?? "")
      : functions.has(identifierName(callee) ?? "");
  const collectTyped = (type: ast.AstNode | undefined, value: ast.AstNode | undefined, prefix: Path = []): void => {
    for (const path of messageKeyPaths(type)) collect(value, [...prefix, ...path]);
  };
  ast.walkAst(program, (node) => {
    if (node.type === "CallExpression" && isKeyFunction(child(node, "callee"))) {
      collect(ast.nodeChildren(node["arguments"])[1], []);
    }
    if (node.type === "VariableDeclarator") {
      collectTyped(child(child(node, "id"), "typeAnnotation"), child(node, "init"));
    }
    if (/Function/.test(node.type)) collectTyped(child(node, "returnType"), node, [CALL]);
    if (/^TS(As|Satisfies)Expression$/.test(node.type)) {
      collectTyped(child(node, "typeAnnotation"), child(node, "expression"));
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
  const roots = [
    join(clientDir, "apps/desktop/src/renderer"),
    join(clientDir, "packages/ui"),
    join(clientDir, "packages/user-errors"),
  ];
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
