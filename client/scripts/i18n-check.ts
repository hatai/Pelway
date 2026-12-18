import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import type { MessageKey } from "../packages/i18n/src/index";
import { messages } from "../packages/i18n/src/messages";
import { isAstNode, nodeChildren, parseSource, staticStringText, walkAst, type AstNode } from "./source-ast";

export type Catalog = Readonly<Record<string, string>>;
export type Catalogs = Readonly<Record<string, Catalog>>;

const PLACEHOLDER = /\{\s*\$([A-Za-z][A-Za-z0-9_-]*)\s*\}/g;
const KEY_SEGMENT = "[a-z0-9]+(?:-[a-z0-9]+)*";
const KEY_FORMAT = new RegExp(`^${KEY_SEGMENT}(?:\\.${KEY_SEGMENT})*$`);
export const PUBLIC_FIXED_TEXT_KEYS: ReadonlySet<MessageKey> = new Set([
  "channel.compose",
  "channel.post",
  "connection.offline",
]);

export function placeholdersIn(template: string): Set<string> {
  return new Set([...template.matchAll(PLACEHOLDER)].map((match) => match[1] ?? ""));
}

function sorted(values: Iterable<string>): string[] {
  return [...values].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
}

function propertyNameText(name: AstNode | undefined): string | undefined {
  if (name?.type === "Identifier" && typeof name.name === "string") return name.name;
  if (name?.type === "Literal" && ["string", "number"].includes(typeof name.value)) return String(name.value);
  return undefined;
}

export function duplicateKeysInSource(sourceText: string): string[] {
  const duplicates = new Set<string>();

  walkAst(parseSource("messages.ts", sourceText), (node) => {
    if (node.type !== "ObjectExpression") return;
    const seen = new Set<string>();
    for (const property of nodeChildren(node.properties)) {
      if (
        property.type !== "Property" ||
        property.computed === true ||
        property.method === true ||
        property.kind !== "init"
      ) {
        continue;
      }
      const key = propertyNameText(isAstNode(property.key) ? property.key : undefined);
      if (key === undefined) continue;
      if (seen.has(key)) duplicates.add(key);
      seen.add(key);
    }
  });

  return sorted(duplicates);
}

export function validateCatalogs(
  catalogs: Catalogs,
  options: { usedKeys: ReadonlySet<string>; allowedUnusedKeys?: ReadonlySet<string> },
): string[] {
  const failures: string[] = [];
  const localeNames = sorted(Object.keys(catalogs));
  const allKeys = new Set<string>();
  for (const locale of localeNames) {
    for (const key of Object.keys(catalogs[locale] ?? {})) allKeys.add(key);
  }

  for (const key of sorted(allKeys)) {
    if (!KEY_FORMAT.test(key)) failures.push(`キーの形が安定IDではありません: ${key}`);
    const missingLocales = localeNames.filter((locale) => !Object.hasOwn(catalogs[locale] ?? {}, key));
    for (const locale of missingLocales) failures.push(`${locale} に無いキー: ${key}`);

    const present = localeNames.flatMap((locale) => {
      const catalog = catalogs[locale];
      if (catalog === undefined || !Object.hasOwn(catalog, key)) return [];
      return [[locale, catalog[key] ?? ""] as const];
    });
    for (const [locale, value] of present) {
      if (value.trim() === "") failures.push(`${locale} の ${key} が空の文言です`);
    }
    if (present.length > 1) {
      const [firstLocale, firstValue] = present[0] ?? ["", ""];
      const firstPlaceholders = placeholdersIn(firstValue);
      for (const [locale, value] of present.slice(1)) {
        const placeholders = placeholdersIn(value);
        const missing = sorted([...firstPlaceholders].filter((name) => !placeholders.has(name)));
        const extra = sorted([...placeholders].filter((name) => !firstPlaceholders.has(name)));
        if (missing.length > 0 || extra.length > 0) {
          failures.push(
            `${key} のプレースホルダが ${firstLocale} と ${locale} で食い違います: ${firstLocale}=[${sorted(firstPlaceholders).join(", ")}], ${locale}=[${sorted(placeholders).join(", ")}]`,
          );
        }
      }
    }
    if (!options.usedKeys.has(key) && !options.allowedUnusedKeys?.has(key)) failures.push(`使われていないキー: ${key}`);
  }
  return failures;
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

export function catalogKeysReferencedInSource(
  file: string,
  sourceText: string,
  catalogKeys: ReadonlySet<string>,
): Set<string> {
  const root = parseSource(file, sourceText);
  const catalogFunctionAliases = new Set<string>();
  const namespaceAliases = new Set<string>();

  for (const statement of nodeChildren(root.body)) {
    if (statement.type !== "ImportDeclaration") continue;
    const source = isAstNode(statement.source) ? statement.source : undefined;
    if (source?.type !== "Literal" || source.value !== "@pelway/i18n") continue;
    for (const specifier of nodeChildren(statement.specifiers)) {
      const local =
        isAstNode(specifier.local) && typeof specifier.local.name === "string" ? specifier.local.name : undefined;
      if (local === undefined) continue;
      if (specifier.type === "ImportNamespaceSpecifier") {
        namespaceAliases.add(local);
      } else if (specifier.type === "ImportSpecifier") {
        const imported = isAstNode(specifier.imported) ? specifier.imported : undefined;
        const importedName =
          imported?.type === "Identifier" && typeof imported.name === "string"
            ? imported.name
            : imported?.type === "Literal" && typeof imported.value === "string"
              ? imported.value
              : undefined;
        if (importedName !== undefined && ["message", "text"].includes(importedName)) catalogFunctionAliases.add(local);
      }
    }
  }

  const used = new Set<string>();

  function isCatalogTextCall(expression: AstNode | undefined): boolean {
    if (expression?.type === "Identifier" && typeof expression.name === "string") {
      return catalogFunctionAliases.has(expression.name);
    }
    if (expression?.type !== "MemberExpression" || expression.computed === true) return false;
    const object = isAstNode(expression.object) ? expression.object : undefined;
    const property = isAstNode(expression.property) ? expression.property : undefined;
    return (
      object?.type === "Identifier" &&
      typeof object.name === "string" &&
      namespaceAliases.has(object.name) &&
      property?.type === "Identifier" &&
      typeof property.name === "string" &&
      ["message", "text"].includes(property.name)
    );
  }

  walkAst(root, (node) => {
    if (node.type !== "CallExpression") return;
    const callee = isAstNode(node.callee) ? node.callee : undefined;
    if (!isCatalogTextCall(callee)) return;
    const key = staticStringText(nodeChildren(node.arguments)[1]);
    if (key !== undefined && catalogKeys.has(key)) used.add(key);
  });

  return used;
}

export function collectUsedKeys(clientDir: string, repoRoot: string, catalogKeys: ReadonlySet<string>): Set<string> {
  const used = new Set<string>();
  const roots = [join(clientDir, "apps/desktop/src/renderer"), join(clientDir, "packages/ui")];
  for (const root of roots) {
    for (const file of sourceFilesIn(root)) {
      for (const key of catalogKeysReferencedInSource(file, readFileSync(file, "utf8"), catalogKeys)) {
        used.add(key);
      }
    }
  }

  const rustSource = readFileSync(join(repoRoot, "crates/pelway-client-ui/src/i18n.rs"), "utf8");
  const usedKeysStart = rustSource.indexOf("pub const USED_KEYS");
  const usedKeysEnd = usedKeysStart < 0 ? -1 : rustSource.indexOf("];", usedKeysStart);
  if (usedKeysStart < 0 || usedKeysEnd < 0)
    throw new Error("crates/pelway-client-ui/src/i18n.rs に USED_KEYS がありません");
  const usedKeysSource = rustSource.slice(usedKeysStart, usedKeysEnd);
  for (const match of usedKeysSource.matchAll(/"([A-Za-z0-9-]+)"/g)) {
    const key = match[1] ?? "";
    if (catalogKeys.has(key)) used.add(key);
  }
  return used;
}

export function runI18nCheck(clientDir: string, repoRoot: string, err: (line: string) => void = console.error): number {
  const catalogs: Catalogs = { ja: messages.ja, en: messages.en };
  const catalogKeys = new Set(Object.keys(messages.ja));
  const source = readFileSync(join(clientDir, "packages/i18n/src/messages.ts"), "utf8");
  const duplicateFailures = duplicateKeysInSource(source).map((key) => `重複したキー: ${key}`);
  const usedKeys = collectUsedKeys(clientDir, repoRoot, catalogKeys);
  const failures = [
    ...duplicateFailures,
    ...validateCatalogs(catalogs, { usedKeys, allowedUnusedKeys: PUBLIC_FIXED_TEXT_KEYS }),
  ];
  for (const failure of failures) err(failure);
  return failures.length === 0 ? 0 : 1;
}

if (import.meta.main) {
  const clientDir = join(import.meta.dirname, "..");
  process.exit(runI18nCheck(clientDir, join(clientDir, "..")));
}
