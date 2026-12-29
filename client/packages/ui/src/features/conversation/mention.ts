/** メンションの候補に出すチャンネルの参加者。 */
export interface MentionMember {
  id: string;
  name: string;
  isAi: boolean;
}

/** カーソルの直前にある、入力途中の `@…`。 */
export interface MentionToken {
  /** `@` の位置。 */
  start: number;
  query: string;
}

// トークンに使える文字は、サーバーが本文からメンションを読む規則（`crates/pelway-contract/src/store.rs` の
// `mention_tokens`）に合わせる。日本語は前の語と空白で区切らないので、`@` の直前で除くのはメールアドレスに
// なる英数字と記号だけにする。日本語入力では全角の `＠` も打たれるので、候補は同じように出す。
const TOKEN = String.raw`[\p{Alphabetic}\p{N}_-]`;
const OPEN_TOKEN = new RegExp(String.raw`(?<![A-Za-z0-9._%+-])[@＠](${TOKEN}*)$`, "u");
// サーバーが URL の続きとみなす `/` の直後では、候補を出さない。
const URL_PATH =
  /(?:https?:\/\/(?:[\w\-.~:/?#!$&'*+,;=%\p{Alphabetic}\p{N}]|(?<=\/)[@＠])*|[\p{Alphabetic}\p{N}]\.[A-Za-z]{2,}(?::\d*)?\/(?:[\w\-.~:/?#!$&'*+,;=%]|(?<=\/)[@＠])*)(?<=\/)$/iu;
const WHOLE_TOKEN = new RegExp(`^${TOKEN}+$`, "u");

export function findMentionToken(text: string, caret: number): MentionToken | null {
  const match = OPEN_TOKEN.exec(text.slice(0, caret));
  return match === null || URL_PATH.test(text.slice(0, match.index))
    ? null
    : { start: match.index, query: match[1] ?? "" };
}

export function filterMembers(members: readonly MentionMember[], query: string): MentionMember[] {
  const prefix = query.toLowerCase();
  return members.filter(({ id, name }) => [name, id].some((key) => key.toLowerCase().startsWith(prefix)));
}

/** `member` へのメンション。サーバーは表示名か ID の完全一致で宛先を決めるので、表示名で 1 人に決まらないときは ID を使う。 */
export function mentionOf(member: MentionMember, members: readonly MentionMember[]): string {
  const isUnique = members.filter(({ name }) => name === member.name).length === 1;
  return `@${WHOLE_TOKEN.test(member.name) && isUnique ? member.name : member.id}`;
}

/** 入力途中の `@…` を `member` へのメンションに置き換え、続けて入力する位置を返す。 */
export function insertMention(
  text: string,
  caret: number,
  token: MentionToken,
  member: MentionMember,
  members: readonly MentionMember[],
): { text: string; caret: number } {
  const before = `${text.slice(0, token.start)}${mentionOf(member, members)} `;
  // 名前や ID の途中で確定したときは、カーソルの後ろに残る続きも置き換える。続きでない文は消さない。
  // 日本語は名前の直後に助詞が続くので、語の切れ目を見るのは英数字どうしのときだけにする。
  const after = text.slice(caret);
  const rests = [member.name, member.id]
    .filter((key) => key.toLowerCase().startsWith(token.query.toLowerCase()))
    .map((key) => key.slice(token.query.length))
    .filter((rest) => after.toLowerCase().startsWith(rest.toLowerCase()))
    .filter((rest) => !(/[A-Za-z0-9_-]$/.test(rest) && /^[A-Za-z0-9_-]/.test(after.slice(rest.length))));
  const kept = after.slice(Math.max(0, ...rests.map((rest) => rest.length)));
  return { text: before + kept.replace(/^ /, ""), caret: before.length };
}
