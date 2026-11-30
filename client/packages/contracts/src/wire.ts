// チャンネルとメッセージのワイヤ上の型（`crates/pelway-contract` の `message`・`member`・`store`）。
// 正本は Rust の側。ts-rs の書き出し（#751）がこれらの型を含むようになったら、生成物（`src/generated/`）に
// 置き換える。フィールド名・型は ts-rs の出力と同じ形（ID は文字列、u64 は number、Option は null）。

export type MemberKind = "human" | "bot" | "external_agent" | "external_tool";

/** チャンネル参加者。 */
export interface ChannelMember {
  member_id: string;
  display_name: string;
  member_kind: MemberKind;
}

/** チャンネル。 */
export interface Channel {
  workspace_id: string;
  channel_id: string;
  name: string;
  members: ChannelMember[];
}

/** 保存済みメッセージ。`seq` はチャンネル内の発言順。`client_msg_id` は投稿に付いたときだけ出る。 */
export interface StoredMessage {
  message_id: string;
  workspace_id: string;
  channel_id: string;
  seq: number;
  author_id: string;
  member_kind: MemberKind;
  purpose_id: string;
  body: string;
  thread_root: string | null;
  client_msg_id?: string;
  /** UNIX エポックからのミリ秒。 */
  created_at: number;
}

/** `POST /v1/channels/{channel_id}/messages` の入力。 */
export interface PostMessageRequest {
  client_msg_id: string;
  body: string;
  thread_root: string | null;
}

/**
 * 通信に使う fetch の形。画面の fetch も、試験の偽のサーバー（`client/test/fake-pelway-server.ts`）も
 * この形で渡し、通信層（`@pelway/core`）がこれを受け取ってサーバーと話す。
 */
export type FetchLike = (input: string | URL, init?: RequestInit) => Promise<Response>;
