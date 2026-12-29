// 秘密を伏せる処理。ログも、書き出す診断情報も、必ずここを通す（ADR 0014 の「クラッシュとログ」）。

export const REDACTED = "[redacted]";

/** 名前と値の間。JSON・JSON の中の JSON・ヘッダーの配列・`key=value` のどれでも合う。 */
const NAME_END = String.raw`[\\"']{0,4}\s{0,4}[:=,]\s{0,4}`;
/** 値。順に、JSON の中の JSON の文字列、引用符の中（`\"` を含む）、閉じていない引用符の後ろ、引用符の無い 1 語。 */
const VALUE = String.raw`\\"[^"\x00-\x1f]*"|"(?:\\.|[^"\\\x00-\x1f])*"|'(?:\\.|[^'\\\x00-\x1f])*'|["'][^\x00-\x1f]*|[^\s"',;&\\\x00-\x1f]+`;

/** 1 つ目の括りは残す前置き、2 つ目の括りは伏せる値。取りこぼすより、余分に伏せる方を選ぶ。 */
const PATTERNS: readonly RegExp[] = [
  // 本体を鍵に使う文字に限る。ダンプにある見出しだけの文字列から後ろを、すべて伏せてしまわないため。
  /()(-----BEGIN [A-Z ]*PRIVATE KEY-----[\w\s+/=:,.\\-]*?(?:-----END [A-Z ]*PRIVATE KEY-----|(?![\w\s+/=:,.\\-])))/g,
  // 値の中に引用符や `;` が入るので、行（バイナリでは文字列）の終わりまで伏せる。
  new RegExp(String.raw`((?:authorization|cookie)${NAME_END})([^\x00-\x1f]+)`, "gi"),
  /(\b(?:bearer|basic)(?:\s|%20)+)([\w.~+/=%-]+)/gi,
  /()(\beyJ[\w-]+(?:\.[\w-]*){2,4})/g,
  /()(\b(?:gh[a-z]_|github_pat_|glpat-|npm_|sk-|xox[a-z]-|AIza)[\w-]{16,}|\b(?:AKIA|ASIA)[A-Z0-9]{16}\b)/g,
  new RegExp(String.raw`((?:token|secret|password|passwd|api[_-]?key|credentials?)${NAME_END})(${VALUE})`, "gi"),
  /(\/\/[^\s/:@]*:)([^\s/@]+)(?=@)/g,
];

/** ダンプの中の UTF-16LE の ASCII 文字列（latin1 で読むと 1 文字おきに NUL が入る）。 */
const UTF16_ASCII = /(?:[\x20-\x7e]\0){6,}/g;

export interface Redactor {
  /** この後に書くログと書き出しで伏せる値を足す。読み込んだトークンなどを、使う前に登録する。 */
  register(secret: string): void;
  redact(text: string): string;
  /** 長さを変えずに伏せる。クラッシュダンプの中の位置をずらさないため。登録も既知の形も無い秘密は残る。 */
  redactBytes(bytes: Uint8Array): Buffer;
}

export function createRedactor(): Redactor {
  const secrets = new Set<string>();
  const longestFirst = () => [...secrets].sort((a, b) => b.length - a.length);
  const applyPatterns = (text: string, mask: (secret: string) => string) =>
    PATTERNS.reduce(
      (current, pattern) => current.replace(pattern, (_match, prefix: string, secret: string) => prefix + mask(secret)),
      text,
    );
  const stars = (secret: string) => "*".repeat(secret.length);
  return {
    register(secret) {
      if (secret === "") return;
      for (const form of [secret, encodeURIComponent(secret), JSON.stringify(secret).slice(1, -1)]) secrets.add(form);
    },
    redact(text) {
      const known = longestFirst().reduce((current, secret) => current.replaceAll(secret, REDACTED), text);
      return applyPatterns(known, () => REDACTED);
    },
    redactBytes(bytes) {
      // latin1 はバイトと文字が 1 対 1 なので、元のバイトに戻せる。
      let text = Buffer.from(bytes).toString("latin1");
      for (const secret of longestFirst()) {
        for (const encoding of ["utf8", "utf16le"] as const) {
          text = text.replaceAll(Buffer.from(secret, encoding).toString("latin1"), stars);
        }
      }
      text = applyPatterns(text, stars).replace(UTF16_ASCII, (match) =>
        [...applyPatterns(match.replaceAll("\0", ""), stars)].map((character) => `${character}\0`).join(""),
      );
      return Buffer.from(text, "latin1");
    },
  };
}
