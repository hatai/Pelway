# チャンネルの投稿と取得

## Sub-features

- チャンネル一覧: `GET /v1/workspaces/{workspace_id}/channels?actor=<member_id>`。参加しているチャンネルはメンバーと種別つきで、参加していない公開チャンネルは要約だけで返る（形は `crates/pelway-contract/src/message.rs` の `ChannelListing`）
- 投稿: `POST /v1/channels/{channel_id}/messages`。本文は `{"client_msg_id", "body", "thread_root"}`。操作者は合成ヘッダー `x-pelway-member-id`・`x-pelway-member-kind: human`
- 取得と差分: `GET /v1/channels/{channel_id}/messages?actor=<member_id>&after_seq=<seq>`（`seq` より後だけ）
- メッセージの形（`crates/pelway-contract/src/store.rs` の `StoredMessage`）: `seq` はチャンネル内で単調に進む採番で、発言の順序はこれで決まる。`member_kind` は必須で 4 値（`human` / `bot` / `external_agent` / `external_tool`）。`client_msg_id` は冪等のための利用者側の ID で、HTTP の投稿の入力（`PostMessageRequest`）では必須だが、保存型では `Option` で、応答は保存型をそのまま返すため、無い発言ではキー自体が省略される。HTTP の投稿経路を通らない発言（デモの初期発言・Bot の投稿）は `client_msg_id` を持たず、GET の応答でも省略される。`thread_root` はスレッドの根のメッセージ ID で、無ければ無しで保存される。`attachments` は添付の参照の列で、添付が無い発言と、`actor` がいま読めない添付では、応答にキーが出ない。契約の `Message` 型（`message.rs`）は `client_msg_id` を必須とするが、保存部は意図的にそちらを使わず `StoredMessage` を使う（store.rs の冒頭の注記）
- スレッド: `thread_root` は保存されて応答に返るが、スレッド単位で読む経路や表示はまだ無い。保存されることと、スレッドの機能があることは別である
- 添付: `serve_with_attachments` で保存層を付けたサーバーだけが扱う（`pelway-demo-server` は付けていない）。DB を保存先にするときは、同じ保存層を `ChatDb::with_attachments` にも渡す。渡さないと、添付付きの投稿は保存できない。投稿は `multipart/form-data` で発言と添付を 1 つの要求で送り、形は `crates/pelway-http/src/uploads.rs` の冒頭にある。投稿できるのは、チャンネルのメンバーの記録で人である人だけ。取得は `GET /v1/channels/{channel_id}/attachments/{attachment_id}?actor=<member_id>` で、読めない添付は無い添付と同じ 404 になる
- 発言の出口検査: 人以外の投稿は保存前に reply-guard を通し、止めた投稿は 422 `reply_guard_blocked` で保存されない。大量貼り付けの緩和だけ `POST /v1/channels/{channel_id}/reply-guard-settings` で変えられる（操作者は、合成ヘッダーの名義がサーバー側のメンバー記録でチャンネル管理者と一致する人間。現在の縮約では members の先頭の人間）。同じ操作者は、同じパスの `GET` で今の設定と最後に設定した操作者（`last_changed_by`）を読める

## How to get to it (user POV)

田中（`m-tanaka`）が #案件B（`ch-demo-anken-b`）を開き、過去の発言を読んでから発言する。発言は `seq` の順に並び、あとから来た発言は `after_seq` で差分だけ読む。

## Driving it with verify-run

`verify-run --feature decision` の起動の合図（一覧と `after_seq=0` で seed を確かめる）、段 2（投稿）、段 3（同じ `client_msg_id` の再送が同じ `message_id`）、段 5（`after_seq` で読み戻し、依頼が 1 件だけ）、段 9（決定後に `after_seq=0` で取り直す）。応答は `steps/NN-seed-channels.resp`・`steps/NN-seed-messages.resp`・`steps/NN-mention.resp`・`steps/NN-mention-resend.resp`・`steps/NN-messages-after-mention.resp`・`steps/NN-final-messages.resp`。テストは `mise exec -- cargo test -p pelway-http --locked --offline --test channels` と `mise exec -- cargo test -p pelway-contract --locked --offline --test reply_guard_pipeline`（遮断と設定の経路は verify-run では駆動しない）。添付のテストは `mise exec -- cargo test -p pelway-http --locked --offline --test attachments --test attachment_uploads`、DB に保存するテストは `mise run test:db -- -p pelway-db --test chat_attachments`（どちらも verify-run では駆動しない）。

## Gotchas

- GET 系は `actor` クエリが必須。無いと 400 `bad_request`。
- `Content-Length` ヘッダーの無い要求は、本文が空の要求として読む。`curl` の素の GET もそのまま通る（`crates/pelway-http/tests/channels.rs` の `get_without_content_length_is_accepted`）。
- 同じ `client_msg_id`・同じ内容の再送は同じメッセージを返し、記録は増えない。冪等のキーは workspace × 投稿者 × `client_msg_id` で、内容の比較にはチャンネル・`member_kind`・`purpose_id`・本文・`thread_root`・添付が入る。どれかが違う再送は 409 で記録しない。API では `client_msg_id` は必須で、無い投稿は 400 で保存されない（store の API では無しも許すが、その経路は HTTP に出ていない）。run ごとに `cm-verify-<run_id>` を使う。
- 証拠の `.req`・`.resp` では `body` を `<redacted len=N>` に伏せている。本文には demo-check の canary を埋めてあり、証拠に出たら run が FAIL になる。
- メンバーを外す操作と、読める履歴の範囲を決める操作は、保存部（`crates/pelway-contract/src/store/access.rs`）にだけあり、HTTP の経路は無い。DB を保存先にしたサーバーでは、どちらも断る。
- チャンネルを指定する経路は、参加していない `actor` に、無いチャンネルと同じ 404 を返す（公開チャンネルの 1 件の取得だけは要約を返す）。404 だけでは、チャンネルが無いのか、参加していないのかを区別できない。
- 公開チャンネルを作る・参加する HTTP の経路はまだ無い。`pelway-demo-server` のチャンネルは非公開の #案件B だけなので、公開の見え方は `crates/pelway-http/tests/channels.rs` で確かめる。
- 保存はメモリだけ。プロセスを止めると投稿は消える（後片付けで消すべき一時状態はこれだけ）。
- reply-guard の設定・通知・監査もメモリだけ。再起動すると、緩和は消えて厳しい既定へ戻る。通知と監査には上限（`crates/pelway-contract/src/reply_guard_pipeline.rs` の `retention`）があり、超えた分は古い順に消える。欠けた件数は `DataStore` の `reply_guard_notices_dropped`・`reply_guard_audit_dropped` で分かり、HTTP で読む口は無い。止めた発言の本文は既定の通知レコードか差し替えた通知先に残り、監査には理由コードと本文の鍵付き hash だけが残る。
