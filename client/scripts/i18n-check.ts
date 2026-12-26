import { join } from "node:path";
import { PLACEHOLDER } from "../packages/i18n/src/index";
import * as ast from "./source-ast";

type Entry = { key: string; text: string };

const LOCALES = ["ja", "en"] as const;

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

// 呼び出しの引数までは追わず、ソースに書かれた文字列を使用とみなす。条件式や定数を経由するキーも数えるためで、
// 代わりに、キーと同じ文字列を別の用途で書いたときは未使用を見逃す。
export function referencedStrings(fileName: string, sourceText: string): Set<string> {
  const strings = new Set<string>();
  ast.walkAst(ast.parseSource(fileName, sourceText), (node, parent) => {
    if (parent?.type === "JSXAttribute" || parent?.type === "TSLiteralType") return;
    const text = ast.staticStringText(node);
    if (text !== undefined) strings.add(text);
  });
  return strings;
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
    for (const text of referencedStrings(file, ast.readRegularFile(file))) used.add(text);
  }
  const catalogPath = join(clientDir, "packages/i18n/src/messages.ts");
  const failures = checkCatalog("messages.ts", ast.readRegularFile(catalogPath, clientDir), used);
  for (const failure of failures) err(failure);
  return failures.length === 0 ? 0 : 1;
}

if (import.meta.main) {
  process.exit(runI18nCheck(join(import.meta.dirname, "..")));
}
