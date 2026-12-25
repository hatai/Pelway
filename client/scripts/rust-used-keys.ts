type RustToken = { string: string } | { code: string };

// 1 つの字句を先頭から読む。順に、空白、行コメント、生文字列、文字列、文字リテラル、識別子とライフタイム、記号。
const RUST_LEXEME =
  /\s+|\/\/[^\n]*|(?:b|c)?r(#*)"[\s\S]*?"\1|"((?:\\[\s\S]|[^"\\])*)"|'(?:\\[^\n']+|\\'|[^'\\])'|'?[A-Za-z_]\w*|[\s\S]/y;

function blockCommentEnd(source: string, start: number): number {
  const boundary = /\/\*|\*\//g;
  boundary.lastIndex = start;
  let depth = 0;
  for (let match = boundary.exec(source); match !== null; match = boundary.exec(source)) {
    depth += match[0] === "/*" ? 1 : -1;
    if (depth === 0) return boundary.lastIndex;
  }
  throw new Error("Rust のブロックコメントが閉じていません");
}

function rustTokens(source: string): RustToken[] {
  const tokens: RustToken[] = [];
  let position = 0;
  while (position < source.length) {
    if (source.startsWith("/*", position)) {
      position = blockCommentEnd(source, position);
      continue;
    }
    RUST_LEXEME.lastIndex = position;
    const match = RUST_LEXEME.exec(source);
    if (match === null) break;
    position = RUST_LEXEME.lastIndex;
    if (match[2] !== undefined) tokens.push({ string: match[2] });
    else if (!/^(?:\s|\/\/)/.test(match[0])) tokens.push({ code: match[0] });
  }
  return tokens;
}

/** Rust のソースの `const USED_KEYS: &[&str] = &[...]` から、コメントを除いた配列の要素だけを読む。 */
export function rustUsedKeys(source: string): string[] {
  const tokens = rustTokens(source);
  const codeAt = (index: number): string | undefined => {
    const token = tokens[index];
    return token !== undefined && "code" in token ? token.code : undefined;
  };
  const starts = tokens.flatMap((_, index) =>
    codeAt(index) === "const" && codeAt(index + 1) === "USED_KEYS" ? [index + 2] : [],
  );
  const header = [":", "&", "[", "&", "str", "]", "=", "&", "["];
  const start = starts[0];
  if (start === undefined || starts.length > 1 || header.some((code, offset) => codeAt(start + offset) !== code)) {
    throw new Error("USED_KEYS の宣言を 1 つに特定できません");
  }
  const keys: string[] = [];
  let index = start + header.length;
  while (codeAt(index) !== "]") {
    const token = tokens[index];
    if (token === undefined || !("string" in token) || token.string.includes("\\")) {
      throw new Error("USED_KEYS の要素を文字列として読めません");
    }
    keys.push(token.string);
    index += codeAt(index + 1) === "," ? 2 : 1;
  }
  return keys;
}
