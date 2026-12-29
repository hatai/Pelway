// 秘密を伏せる処理。ログは必ずここを通す（ADR 0014 の「クラッシュとログ」）。

export const REDACTED = "[redacted]";

/** 名前と値の間。JSON・JSON の中の JSON・ヘッダーの配列・`key=value` のどれでも合う。 */
const NAME_END = String.raw`[\\"']{0,4}\s{0,4}[:=,]\s{0,4}`;
/** 値。順に、JSON の中の JSON の文字列、引用符の中（`\"` を含む）、閉じていない引用符の後ろ、引用符の無い 1 語。 */
const VALUE = String.raw`\\"[^"\x00-\x1f]*"|"(?:\\.|[^"\\\x00-\x1f])*"|'(?:\\.|[^'\\\x00-\x1f])*'|["'][^\x00-\x1f]*|[^\s"',;&\\\x00-\x1f]+`;

/** 1 つ目の括りは残す前置き、2 つ目の括りは伏せる値。取りこぼすより、余分に伏せる方を選ぶ。 */
const PATTERNS: readonly RegExp[] = [
  /()(-----BEGIN [A-Z ]*PRIVATE KEY-----[\w\s+/=:,.\\-]*?(?:-----END [A-Z ]*PRIVATE KEY-----|(?![\w\s+/=:,.\\-])))/g,
  // 値の中に引用符や `;` が入るので、行の終わりまで伏せる。
  new RegExp(String.raw`((?:authorization|cookie)${NAME_END})([^\x00-\x1f]+)`, "gi"),
  /(\b(?:bearer|basic)(?:\s|%20)+)([\w.~+/=%-]+)/gi,
  /()(\beyJ[\w-]+(?:\.[\w-]*){2,4})/g,
  /()(\b(?:gh[a-z]_|github_pat_|glpat-|npm_|sk-|xox[a-z]-|AIza)[\w-]{16,}|\b(?:AKIA|ASIA)[A-Z0-9]{16}\b)/g,
  new RegExp(String.raw`((?:token|secret|password|passwd|api[_-]?key|credentials?)${NAME_END})(${VALUE})`, "gi"),
  /(\/\/[^\s/:@]*:)([^\s/@]+)(?=@)/g,
];

export interface Redactor {
  /** この後に伏せる値を足す。読み込んだトークンなどを、使う前に登録する。 */
  register(secret: string): void;
  redact(text: string): string;
}

export function createRedactor(): Redactor {
  const secrets = new Set<string>();
  const longestFirst = () => [...secrets].sort((a, b) => b.length - a.length);
  return {
    register(secret) {
      if (secret === "") return;
      for (const form of [secret, encodeURIComponent(secret), JSON.stringify(secret).slice(1, -1)]) secrets.add(form);
    },
    redact(text) {
      const known = longestFirst().reduce((current, secret) => current.replaceAll(secret, REDACTED), text);
      return PATTERNS.reduce((current, pattern) => current.replace(pattern, `$1${REDACTED}`), known);
    },
  };
}
