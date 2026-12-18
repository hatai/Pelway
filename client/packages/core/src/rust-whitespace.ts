const RUST_WHITESPACE_ONLY = /^[\u0009-\u000D\u0020\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]*$/u;
export const isRustWhitespaceOnly = (value: string) => RUST_WHITESPACE_ONLY.test(value);
