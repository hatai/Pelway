// チャンネルとメッセージのワイヤ上の型（`crates/pelway-contract` の `message`・`member`・`store`）。
// 正本は Rust の側。ts-rs の書き出し（#751、#884）がこれらの型を `src/generated/` に含むようになったら
// 置き換える。フィールド名・型は ts-rs の出力と同じ形（ID は文字列、u64 は number、Option は null、
// 列挙型は文字列の union）。

import type { MemberKind } from "./generated/MemberKind";

/** 目的 ID（P01〜P08）。ワイヤでは小文字。 */
export type PurposeId = "p01" | "p02" | "p03" | "p04" | "p05" | "p06" | "p07" | "p08";

/** チャンネル参加者。 */
export interface ChannelMember {
  member_id: string;
  display_name: string;
  member_kind: MemberKind;
}

/** チャンネルにだれが参加できるか。 */
export type ChannelVisibility = "public" | "private";

/** チャンネル。 */
export interface Channel {
  workspace_id: string;
  channel_id: string;
  name: string;
  visibility: ChannelVisibility;
  /** 空なら説明なし。 */
  description: string;
  members: ChannelMember[];
}

/** 参加していない人に見せる、公開チャンネルの要約。 */
export interface ChannelSummary {
  workspace_id: string;
  channel_id: string;
  name: string;
  description: string;
  member_count: number;
}

/** チャンネルの一覧の 1 件と、チャンネル情報の応答。見る人が参加しているかで中身が変わる。 */
export type ChannelListing = ({ membership: "joined" } & Channel) | ({ membership: "not_joined" } & ChannelSummary);

/** 保存済みメッセージ。`seq` はチャンネル内の発言順。`client_msg_id` は投稿に付いたときだけ出る。 */
export interface StoredMessage {
  message_id: string;
  workspace_id: string;
  channel_id: string;
  seq: number;
  author_id: string;
  member_kind: MemberKind;
  purpose_id: PurposeId;
  body: string;
  thread_root: string | null;
  client_msg_id?: string;
  /** UNIX エポックからのミリ秒。 */
  created_at: number;
}

/**
 * `POST /v1/channels/{channel_id}/messages` の入力。実サーバーは `thread_root` の省略を null として受け、
 * この 3 つ以外のフィールドがある本文は 400 にする（`deny_unknown_fields`）。
 */
export interface PostMessageRequest {
  client_msg_id: string;
  body: string;
  thread_root?: string | null;
}

/**
 * 通信に使う fetch の形。画面の fetch も、試験の偽のサーバー（`client/test/fake-pelway-server.ts`）も
 * この形で渡し、通信層（`@pelway/core`）がこれを受け取ってサーバーと話す。
 */
export type FetchLike = (input: string | URL, init?: RequestInit) => Promise<Response>;
