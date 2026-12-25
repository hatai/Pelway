import { join } from "node:path";
import type { EcmaScriptModule } from "@tsrx/oxc/parser";
import { rustUsedKeys } from "./rust-used-keys";
import * as ast from "./source-ast";

export type Catalog = Readonly<Record<string, string>>;
export type Catalogs = Readonly<Record<string, Catalog>>;

const PLACEHOLDER = /\{\s*\$([A-Za-z][A-Za-z0-9_-]*)\s*\}/g;
const KEY_SEGMENT = "[a-z0-9]+(?:-[a-z0-9]+)*";
const KEY_FORMAT = new RegExp(`^${KEY_SEGMENT}(?:\\.${KEY_SEGMENT})*$`);

export const placeholdersIn = (template: string): Set<string> =>
  new Set([...template.matchAll(PLACEHOLDER)].map((match) => match[1] ?? ""));
const sorted = (values: Iterable<string>): string[] => [...values].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));

type StaticProperty = { key: string; value: ast.AstNode };

function staticProperties(object: ast.AstNode): StaticProperty[] {
  return ast.nodeChildren(object["properties"]).map((property) => {
    if (property.type === "SpreadElement") throw new Error("カタログにスプレッドは使えません");
    if (property.type !== "Property" || property["method"] === true || property["kind"] !== "init") {
      throw new Error("カタログのプロパティ形式を静的に解決できません");
    }
    const key = ast.staticKeyText(property["key"], property["computed"]);
    if (key === undefined || !ast.isAstNode(property["value"])) {
      throw new Error("カタログのキーを静的に解決できません");
    }
    return { key, value: property["value"] };
  });
}

export function duplicateKeysInSource(sourceText: string): string[] {
  const duplicates = new Set<string>();
  ast.walkAst(ast.parseSource("messages.ts", sourceText), (node) => {
    if (node.type !== "ObjectExpression") return;
    const seen = new Set<string>();
    for (const { key } of staticProperties(node)) {
      if (seen.has(key)) duplicates.add(key);
      seen.add(key);
    }
  });
  return sorted(duplicates);
}

function staticStringObject(object: ast.AstNode): Catalog {
  const catalog: Record<string, string> = {};
  for (const { key, value } of staticProperties(object)) {
    const text = ast.staticStringText(value);
    if (text === undefined) throw new Error("カタログの文言を静的に解決できません");
    catalog[key] = text;
  }
  return catalog;
}

export function catalogsInSource(file: string, sourceText: string): Catalogs {
  const root = ast.parseSource(file, sourceText);
  const objects = new Map<string, ast.AstNode>();
  for (const statement of ast.nodeChildren(root["body"])) {
    const declaration =
      statement.type.startsWith("Export") && ast.isAstNode(statement["declaration"])
        ? statement["declaration"]
        : statement;
    if (declaration.type !== "VariableDeclaration") continue;
    for (const declarator of ast.nodeChildren(declaration["declarations"])) {
      const name = identifierName(declarator["id"]);
      const initializer = ast.unwrapExpression(ast.isAstNode(declarator["init"]) ? declarator["init"] : undefined);
      if (name !== undefined && initializer?.type === "ObjectExpression") objects.set(name, initializer);
    }
  }
  const messageMap = objects.get("messages");
  if (messageMap === undefined) throw new Error("messages の対応づけを静的に解決できません");
  const catalogs: Record<string, Catalog> = {};
  for (const { key, value } of staticProperties(messageMap)) {
    const catalogName = identifierName(ast.unwrapExpression(value));
    const object = catalogName === undefined ? undefined : objects.get(catalogName);
    if (object === undefined) throw new Error("messages の対応づけを静的に解決できません");
    catalogs[key] = staticStringObject(object);
  }
  return catalogs;
}

export function validateCatalogs(catalogs: Catalogs, options: { usedKeys: ReadonlySet<string> }): string[] {
  const failures: string[] = [];
  const localeNames = sorted(Object.keys(catalogs));
  const allKeys = new Set(localeNames.flatMap((locale) => Object.keys(catalogs[locale] ?? {})));
  for (const key of sorted(allKeys)) {
    if (!KEY_FORMAT.test(key)) failures.push(`キーの形が安定IDではありません: ${key}`);
    for (const locale of localeNames.filter((name) => !Object.hasOwn(catalogs[name] ?? {}, key))) {
      failures.push(`${locale} に無いキー: ${key}`);
    }
    const present = localeNames.flatMap((locale) => {
      const catalog = catalogs[locale];
      return catalog === undefined || !Object.hasOwn(catalog, key) ? [] : [[locale, catalog[key] ?? ""] as const];
    });
    for (const [locale, value] of present) if (value.trim() === "") failures.push(`${locale} の ${key} が空の文言です`);
    if (present.length > 1) {
      const [firstLocale, firstValue] = present[0] ?? ["", ""];
      const firstPlaceholders = placeholdersIn(firstValue);
      for (const [locale, value] of present.slice(1)) {
        const placeholders = placeholdersIn(value);
        const differs =
          firstPlaceholders.size !== placeholders.size ||
          [...firstPlaceholders].some((name) => !placeholders.has(name));
        if (differs) {
          failures.push(
            `${key} のプレースホルダが ${firstLocale} と ${locale} で食い違います: ${firstLocale}=[${sorted(firstPlaceholders).join(", ")}], ${locale}=[${sorted(placeholders).join(", ")}]`,
          );
        }
      }
    }
    if (!options.usedKeys.has(key)) failures.push(`使われていないキー: ${key}`);
  }
  return failures;
}

const I18N_MODULE = "@pelway/i18n";
const API_NAMES = ["message", "text", "messages"] as const;
type Api = (typeof API_NAMES)[number] | "namespace";
/** `alias` は const の初期化式。`member` は分割代入で取り出したプロパティ名。 */
type Binding = { api?: Api; alias?: { expression: ast.AstNode; scope: Scope; member?: string } };
interface Scope {
  parent: Scope | undefined;
  bindings: Map<string, Binding>;
}

const LOCAL: Binding = {};
const apiName = (name: string | undefined): Api | undefined => API_NAMES.find((api) => api === name);
const newScope = (parent: Scope | undefined): Scope => ({ parent, bindings: new Map() });
const identifierName = (node: unknown): string | undefined =>
  ast.isAstNode(node) && node.type === "Identifier" && typeof node["name"] === "string" ? node["name"] : undefined;
const isFunctionNode = (node: ast.AstNode): boolean =>
  ["FunctionDeclaration", "FunctionExpression", "ArrowFunctionExpression"].includes(node.type);
const LEXICAL_SCOPE = /^(?:BlockStatement|StaticBlock|ForStatement|ForInStatement|ForOfStatement|SwitchStatement)$/;

function resolveBinding(scope: Scope | undefined, name: string): Binding | undefined {
  for (let current = scope; current !== undefined; current = current.parent) {
    const binding = current.bindings.get(name);
    if (binding !== undefined) return binding;
  }
  return undefined;
}

function patternIdentifiers(pattern: unknown): string[] {
  if (!ast.isAstNode(pattern)) return [];
  if (pattern.type === "Identifier") return typeof pattern["name"] === "string" ? [pattern["name"]] : [];
  if (pattern.type === "RestElement") return patternIdentifiers(pattern["argument"]);
  if (pattern.type === "AssignmentPattern") return patternIdentifiers(pattern["left"]);
  if (pattern.type === "ArrayPattern") return ast.nodeChildren(pattern["elements"]).flatMap(patternIdentifiers);
  if (pattern.type === "TSParameterProperty") return patternIdentifiers(pattern["parameter"]);
  if (pattern.type !== "ObjectPattern") return [];
  return ast
    .nodeChildren(pattern["properties"])
    .flatMap((property) => patternIdentifiers(property.type === "Property" ? property["value"] : property["argument"]));
}

function hoistVarBindings(root: unknown, scope: Scope): void {
  if (!ast.isAstNode(root)) return;
  const visit = (node: ast.AstNode, isRoot: boolean): void => {
    if (!isRoot && (isFunctionNode(node) || node.type === "StaticBlock")) return;
    if (node.type === "VariableDeclaration" && node["kind"] === "var") {
      for (const declaration of ast.nodeChildren(node["declarations"])) {
        for (const name of patternIdentifiers(declaration["id"])) scope.bindings.set(name, LOCAL);
      }
    }
    for (const child of ast.childAstNodes(node)) visit(child, false);
  };
  visit(root, true);
}

/** 束縛の名前を除き、分割代入の既定値と計算キーだけを返す。 */
function patternExpressions(pattern: unknown): ast.AstNode[] {
  if (!ast.isAstNode(pattern)) return [];
  if (pattern.type === "RestElement") return patternExpressions(pattern["argument"]);
  if (pattern.type === "TSParameterProperty") return patternExpressions(pattern["parameter"]);
  if (pattern.type === "ArrayPattern") return ast.nodeChildren(pattern["elements"]).flatMap(patternExpressions);
  if (pattern.type === "AssignmentPattern") {
    return [...patternExpressions(pattern["left"]), ...(ast.isAstNode(pattern["right"]) ? [pattern["right"]] : [])];
  }
  if (pattern.type !== "ObjectPattern") return [];
  return ast.nodeChildren(pattern["properties"]).flatMap((property) => {
    if (property.type !== "Property") return patternExpressions(property);
    const key = property["computed"] === true && ast.isAstNode(property["key"]) ? [property["key"]] : [];
    return [...key, ...patternExpressions(property["value"])];
  });
}

function bindVariableDeclaration(node: ast.AstNode, scope: Scope): void {
  if (node["kind"] === "var") return;
  for (const declaration of ast.nodeChildren(node["declarations"])) {
    const id = ast.isAstNode(declaration["id"]) ? declaration["id"] : undefined;
    const expression = ast.isAstNode(declaration["init"]) ? declaration["init"] : undefined;
    for (const name of patternIdentifiers(id)) scope.bindings.set(name, LOCAL);
    if (node["kind"] !== "const" || expression === undefined) continue;
    const name = identifierName(id);
    if (name !== undefined) scope.bindings.set(name, { alias: { expression, scope } });
    for (const property of id?.type === "ObjectPattern" ? ast.nodeChildren(id["properties"]) : []) {
      const local = identifierName(property["value"]);
      const member = ast.staticKeyText(property["key"], property["computed"]);
      if (local !== undefined && member !== undefined)
        scope.bindings.set(local, { alias: { expression, scope, member } });
    }
  }
}

function directStatements(container: ast.AstNode): ast.AstNode[] {
  if (container.type === "SwitchStatement") {
    return ast.nodeChildren(container["cases"]).flatMap((entry) => ast.nodeChildren(entry["consequent"]));
  }
  return ast.nodeChildren(container["body"]);
}

function hoistDirectBindings(container: unknown, scope: Scope): void {
  if (!ast.isAstNode(container)) return;
  for (const rawStatement of directStatements(container)) {
    const statement =
      rawStatement.type.startsWith("Export") && ast.isAstNode(rawStatement["declaration"])
        ? rawStatement["declaration"]
        : rawStatement;
    if (statement.type === "VariableDeclaration") bindVariableDeclaration(statement, scope);
    const runtime = ["FunctionDeclaration", "ClassDeclaration", "TSEnumDeclaration"].includes(statement.type);
    const name = runtime ? identifierName(statement["id"]) : undefined;
    if (name !== undefined) scope.bindings.set(name, LOCAL);
  }
  const variable = ast.isAstNode(container["init"])
    ? container["init"]
    : ast.isAstNode(container["left"])
      ? container["left"]
      : undefined;
  if (variable?.type === "VariableDeclaration") bindVariableDeclaration(variable, scope);
}

function bindImports(root: ast.AstNode, scope: Scope): void {
  const moduleInfo = root["moduleInfo"] as EcmaScriptModule | null;
  for (const entry of moduleInfo?.staticImports ?? []) {
    if (entry.moduleRequest.value !== I18N_MODULE) continue;
    for (const specifier of entry.entries) {
      if (specifier.isType) continue;
      const api =
        specifier.importName.kind === "NamespaceObject" ? "namespace" : apiName(specifier.importName.name ?? undefined);
      if (api !== undefined) scope.bindings.set(specifier.localName.value, { api });
    }
  }
}

/** 式が指す文言 API を、const の別名と namespace のプロパティをたどって求める。 */
function resolveApi(
  expression: unknown,
  scope: Scope,
  seen: ReadonlySet<Binding> = new Set<Binding>(),
): Api | undefined {
  const node = ast.isAstNode(expression) ? ast.unwrapExpression(expression) : undefined;
  if (node?.type === "MemberExpression") {
    if (resolveApi(node["object"], scope, seen) !== "namespace") return undefined;
    return apiName(ast.staticKeyText(node["property"], node["computed"]));
  }
  const name = identifierName(node);
  const binding = name === undefined ? undefined : resolveBinding(scope, name);
  if (binding?.alias === undefined || seen.has(binding)) return binding?.api;
  const { alias } = binding;
  const base = resolveApi(alias.expression, alias.scope, new Set([...seen, binding]));
  if (alias.member === undefined) return base;
  return base === "namespace" ? apiName(alias.member) : undefined;
}

function staticKeyValue(expression: ast.AstNode | undefined, scope: Scope): string | undefined {
  const seen = new Set<Binding>();
  let current = { expression, scope };
  for (;;) {
    const direct = ast.staticStringText(current.expression);
    if (direct !== undefined) return direct;
    const name = identifierName(ast.unwrapExpression(current.expression));
    const binding = name === undefined ? undefined : resolveBinding(current.scope, name);
    if (binding?.alias === undefined || binding.alias.member !== undefined || seen.has(binding)) return undefined;
    seen.add(binding);
    current = binding.alias;
  }
}

const TS_VALUE =
  /^TS(?:(?:As|Satisfies|NonNull|Instantiation)Expression|TypeAssertion|Enum(?:Declaration|Body|Member)|Module(?:Declaration|Block)|ExportAssignment)$/;

/** 値として評価される子だけを返す。型・束縛の名前・プロパティ名・ラベルは文言 API の参照ではない。 */
function valueChildren(node: ast.AstNode): ast.AstNode[] {
  if (node.type === "ImportDeclaration" || node["exportKind"] === "type") return [];
  if (/^(?:Labeled|Break|Continue)Statement$/.test(node.type)) return ast.nodeChildren([node["body"]]);
  if (node.type === "ExportSpecifier") return ast.nodeChildren([node["local"]]);
  const names = new Set<unknown>([node["id"]]);
  if (node["computed"] !== true) names.add(node.type === "MemberExpression" ? node["property"] : node["key"]);
  if (node.type === "CatchClause") names.add(node["param"]);
  if (isFunctionNode(node)) for (const param of ast.nodeChildren(node["params"])) names.add(param);
  const isValue = (child: ast.AstNode) =>
    !names.has(child) && (!child.type.startsWith("TS") || TS_VALUE.test(child.type));
  return [...[...names].flatMap(patternExpressions), ...ast.childAstNodes(node).filter(isValue)];
}

export function catalogKeysReferencedInSource(
  file: string,
  sourceText: string,
  catalogKeys: ReadonlySet<string>,
): Set<string> {
  const root = ast.parseSource(file, sourceText);
  const programScope = newScope(undefined);
  bindImports(root, programScope);
  hoistDirectBindings(root, programScope);
  hoistVarBindings(root, programScope);
  const used = new Set<string>();
  const fail = (node: ast.AstNode | undefined, detail: string): never => {
    const position = ast.lineAndColumn(sourceText, node?.start ?? 0);
    throw new Error(`${file}:${position.line}:${position.column} ${detail}`);
  };

  const failReference = (node: ast.AstNode): never =>
    fail(node, "文言 API の参照を静的に追えません（直接呼ぶか、export しない const の別名で使ってください）");
  const isTrackedAlias = (declarator: ast.AstNode, scope: Scope): boolean => {
    const api = resolveApi(declarator["init"], scope);
    const id = ast.isAstNode(declarator["id"]) ? declarator["id"] : undefined;
    if (api === undefined || id?.type === "Identifier") return api !== undefined;
    return (
      api === "namespace" &&
      id?.type === "ObjectPattern" &&
      ast
        .nodeChildren(id["properties"])
        .every(
          (property) =>
            identifierName(property["value"]) !== undefined &&
            ast.staticKeyText(property["key"], property["computed"]) !== undefined,
        )
    );
  };
  /** export した名前や module をまたぐ参照は、ほかのファイルでの使われ方を追えない。 */
  const checkModuleReference = (node: ast.AstNode, scope: Scope): void => {
    if (node["exportKind"] === "type") return;
    const source = ast.isAstNode(node["source"]) ? ast.staticStringText(node["source"]) : undefined;
    const specifiers = ast.nodeChildren(node["specifiers"]).filter((specifier) => specifier["exportKind"] !== "type");
    const reexports =
      node.type !== "ExportNamedDeclaration" ||
      specifiers.some((specifier) => apiName(ast.staticKeyText(specifier["local"], false)) !== undefined);
    if (source === I18N_MODULE && reexports) failReference(node);
    const declaration = ast.isAstNode(node["declaration"]) ? node["declaration"] : undefined;
    for (const declarator of ast.nodeChildren(declaration?.["declarations"])) {
      for (const name of patternIdentifiers(declarator["id"])) {
        if (resolveApi({ type: "Identifier", name }, scope) !== undefined) failReference(declarator);
      }
    }
  };

  const visit = (node: ast.AstNode, scope: Scope): void => {
    if (/^(?:ExportNamedDeclaration|ExportAllDeclaration|ImportExpression)$/.test(node.type)) {
      checkModuleReference(node, scope);
      if (ast.isAstNode(node["source"]) && node.type !== "ImportExpression") return;
    }
    if (node.type === "Identifier" || node.type === "MemberExpression") {
      if (resolveApi(node, scope) !== undefined) failReference(node);
      if (node.type === "MemberExpression" && resolveApi(node["object"], scope) === "namespace") {
        if (ast.staticKeyText(node["property"], node["computed"]) === undefined) failReference(node);
        return;
      }
    }
    if (node.type === "CallExpression") {
      const callee = resolveApi(node["callee"], scope);
      if (callee === "message" || callee === "text") {
        const args = ast.nodeChildren(node["arguments"]);
        const spread = args.slice(0, 2).some((argument) => argument.type === "SpreadElement");
        const key = spread ? undefined : staticKeyValue(args[1], scope);
        if (key === undefined) fail(args[1] ?? node, "message/text のキーを静的に解決できません");
        if (key !== undefined && catalogKeys.has(key)) used.add(key);
        for (const argument of args) visit(argument, scope);
        return;
      }
    }
    if (node.type === "VariableDeclaration" && node["kind"] === "const") {
      for (const declarator of ast.nodeChildren(node["declarations"])) {
        if (!isTrackedAlias(declarator, scope)) visit(declarator, scope);
      }
      return;
    }
    if (isFunctionNode(node)) {
      const functionScope = newScope(scope);
      const functionName = node.type === "FunctionExpression" ? identifierName(node["id"]) : undefined;
      if (functionName !== undefined) functionScope.bindings.set(functionName, LOCAL);
      for (const name of ast.nodeChildren(node["params"]).flatMap(patternIdentifiers))
        functionScope.bindings.set(name, LOCAL);
      hoistVarBindings(node["body"], functionScope);
      for (const child of valueChildren(node)) visit(child, functionScope);
      return;
    }

    let childScope = scope;
    if (LEXICAL_SCOPE.test(node.type)) {
      childScope = newScope(scope);
      hoistDirectBindings(node, childScope);
      if (node.type === "StaticBlock") hoistVarBindings(node, childScope);
    }
    if (node.type === "CatchClause") {
      childScope = newScope(scope);
      for (const name of patternIdentifiers(node["param"])) childScope.bindings.set(name, LOCAL);
    }
    for (const child of valueChildren(node)) visit(child, childScope);
  };
  for (const child of ast.childAstNodes(root)) visit(child, programScope);
  return used;
}

export function collectUsedKeys(clientDir: string, repoRoot: string, catalogKeys: ReadonlySet<string>): Set<string> {
  const used = new Set<string>();
  const roots = [join(clientDir, "apps/desktop/src/renderer"), join(clientDir, "packages/ui")];
  for (const file of ast.sourceFilesInRoots(roots, clientDir)) {
    for (const key of catalogKeysReferencedInSource(file, ast.readRegularFile(file, clientDir), catalogKeys))
      used.add(key);
  }
  const rustSource = ast.readRegularFile(join(repoRoot, "crates/pelway-client-ui/src/i18n.rs"), repoRoot);
  for (const key of rustUsedKeys(rustSource)) if (catalogKeys.has(key)) used.add(key);
  return used;
}

export function runI18nCheck(clientDir: string, repoRoot: string, err: (line: string) => void = console.error): number {
  const catalogPath = join(clientDir, "packages/i18n/src/messages.ts");
  const source = ast.readRegularFile(catalogPath, clientDir);
  const catalogs = catalogsInSource(catalogPath, source);
  const catalogKeys = new Set(Object.values(catalogs).flatMap((catalog) => Object.keys(catalog)));
  const failures = [
    ...duplicateKeysInSource(source).map((key) => `重複したキー: ${key}`),
    ...validateCatalogs(catalogs, { usedKeys: collectUsedKeys(clientDir, repoRoot, catalogKeys) }),
  ];
  for (const failure of failures) err(failure);
  return failures.length === 0 ? 0 : 1;
}

if (import.meta.main) {
  const clientDir = join(import.meta.dirname, "..");
  process.exit(runI18nCheck(clientDir, join(clientDir, "..")));
}
