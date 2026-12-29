// 秘密を伏せる処理。ログも、書き出す診断情報も、必ずここを通す（ADR 0014 の「クラッシュとログ」）。

export const REDACTED = "[redacted]";

/** 名前と値の間。JSON・JSON の中の JSON・ヘッダーの配列・`key=value` のどれでも合う。 */
const NAME_END = String.raw`[\\"']{0,4}\s{0,4}[:=,][\s[]{0,40}`;
/** 値。順に、JSON の中の JSON の文字列、引用符の中（`\"` を含む）、閉じていない引用符の後ろ、引用符の無い 1 語。
 * `\s` は全角空白や、latin1 で読んだ UTF-8 の一部（0xA0）にも合うので、値の終わりには使わない。 */
const VALUE = String.raw`\\"[^"\x00-\x08\x0a-\x1f]*"|"(?:\\.|[^"\\\x00-\x08\x0a-\x1f])*"|'(?:\\.|[^'\\\x00-\x08\x0a-\x1f])*'|["'][^\x00-\x08\x0a-\x1f]*|[^ "',;&\\\x00-\x1f]+`;

/** 1 つ目の括りは残す前置き、2 つ目の括りは伏せる値。取りこぼすより、余分に伏せる方を選ぶ。 */
const PATTERNS: readonly RegExp[] = [
  // 本体を鍵に使う文字に限る。ダンプにある見出しだけの文字列から後ろを、すべて伏せてしまわないため。
  /()(-----BEGIN [A-Z ]*PRIVATE KEY-----[\w\s+/=:,.\\-]*?(?:-----END [A-Z ]*PRIVATE KEY-----|(?![\w\s+/=:,.\\-])))/g,
  // 値の中に引用符や `;` が入るので、行（バイナリでは文字列）の終わりまで伏せる。タブはヘッダーの値の一部。
  new RegExp(String.raw`((?:authorization|cookie)${NAME_END})([^\x00-\x08\x0a-\x1f]+)`, "gi"),
  /(\b(?:bearer|basic)(?:\s|%20)+)([\w.~+/=%-]+)/gi,
  /()(\beyJ[\w-]+(?:\.[\w-]*){2,4})/g,
  /()(\b(?:gh[a-z]_|github_pat_|glpat-|npm_|sk-|xox[a-z]-|AIza)[\w-]{16,}|\b(?:AKIA|ASIA)[A-Z0-9]{16}\b)/g,
  new RegExp(String.raw`((?:token|secret|password|passwd|api[_-]?key|credentials?)${NAME_END})(${VALUE})`, "gi"),
  /(\/\/[^\x00-\x20/:@]*:)([^\x00-\x20/@]+)(?=@)/g,
];

type Range = readonly [start: number, end: number];

/**
 * 伏せる範囲を、前から順に、重なりをまとめて返す。1 つずつ置き換えると、先に伏せた所で次の形が途切れて残りを
 * 見逃すので、どれも元の文から探す。
 */
function secretRanges(text: string, secrets: Iterable<string>): Range[] {
  const found: Range[] = [];
  for (const secret of secrets) {
    for (let at = text.indexOf(secret); at !== -1; at = text.indexOf(secret, at + 1)) {
      found.push([at, at + secret.length]);
    }
  }
  for (const pattern of PATTERNS) {
    for (const match of text.matchAll(pattern)) {
      found.push([match.index + (match[1]?.length ?? 0), match.index + match[0].length]);
    }
  }
  const merged: Range[] = [];
  for (const [start, end] of found.sort((a, b) => a[0] - b[0])) {
    const last = merged.at(-1);
    if (last !== undefined && start <= last[1]) merged[merged.length - 1] = [last[0], Math.max(last[1], end)];
    else merged.push([start, end]);
  }
  return merged;
}

export interface Redactor {
  /** この後に書くログと書き出しで伏せる値を足す。読み込んだトークンなどを、使う前に登録する。 */
  register(secret: string): void;
  redact(text: string): string;
  /** 長さを変えずに伏せる。クラッシュダンプの中の位置をずらさないため。登録も既知の形も無い秘密は残る。 */
  redactBytes(bytes: Uint8Array): Buffer;
}

export function createRedactor(): Redactor {
  const secrets = new Set<string>();
  return {
    register(secret) {
      if (secret === "") return;
      for (const form of [secret, encodeURIComponent(secret), JSON.stringify(secret).slice(1, -1)]) secrets.add(form);
    },
    redact(text) {
      let output = "";
      let from = 0;
      for (const [start, end] of secretRanges(text, secrets)) {
        output += text.slice(from, start) + REDACTED;
        from = end;
      }
      return output + text.slice(from);
    },
    redactBytes(bytes) {
      const input = Buffer.from(bytes);
      const output = Buffer.from(bytes);
      const hide = (text: string, known: Iterable<string>, offset: number, width: number) => {
        for (const [start, end] of secretRanges(text, known))
          output.fill("*", offset + start * width, offset + end * width);
      };
      // latin1 はバイトと文字が 1 対 1 なので、文字の位置がそのままバイトの位置になる。V8 は latin1 で表せる
      // 文字列を 1 文字 1 バイトで持つので、登録した値は、そのままの形と UTF-8 の形の両方で探す。
      const utf8Secrets = [...secrets].map((secret) => Buffer.from(secret).toString("latin1"));
      hide(input.toString("latin1"), new Set([...secrets, ...utf8Secrets]), 0, 1);
      // UTF-16 の文字列は偶数と奇数のどちらの位置からも始まりうるので、両方で読む。
      for (const offset of [0, 1]) hide(input.toString("utf16le", offset), secrets, offset, 2);
      return output;
    },
  };
}
