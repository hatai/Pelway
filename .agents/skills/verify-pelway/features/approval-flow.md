# 承認フロー

## Sub-features

- コメント保存: `POST /v1/approvals/{card_id}/comments`、本文 `SaveCommentRequest`。コメントを保存するだけで、状態・`card_version`・`snapshot_hash` のいずれも変えず、送信もしない。現在の `snapshot_hash` を返す。送信承認待ちでないカードには 409 `not_awaiting_approval`
- 承認（疑似送信）: `POST /v1/approvals/{card_id}/approve`、本文 `ApproveRequest`。新規の承認は `card_id`・`card_version`・`snapshot_hash` がすべて現在のカードと一致したときだけ受け付け、疑似送信を 1 回だけ行う。状態は `AwaitingSendApproval` → `Sending` → `SentAwaitingReply` と進む。外部への実送信は無い（契約 `approval.rs` の冒頭: 実外部 I/O は無効）
- 冪等キー: 承認の本文に冪等キーを付ける。冪等キーの照合は現在のカードの版の検査より先で、記録済みの要求と比べる。同じキー・同じ内容の再送は、完了済みなら最初と同じ結果を返し 2 回目の送信をしない（送信後にカードの版が進んでいても、元の要求の再送は記録済みの結果を返す）。処理中なら 409 `approval_in_progress`。同じキーで違う内容なら 422 `idempotency_key_reused` で前の結果は返さない。送信前の検査で失敗した場合はキーを記録しない
- 結果不明の確定: `POST /v1/approvals/{card_id}/outcome`、本文 `ConfirmOutcomeRequest`。結果が分からない外部への送信を、承認者が「送信済み」か「未送信」に確定する。カードを結果不明にする外部への送信は、HTTP にまだつながっていない（#1438）
- 承認者の検査: カードの承認者（`decider`）でなければ 403 `not_decider`。操作者は合成ヘッダー `x-pelway-member-id`・`x-pelway-member-kind` で受け、身元の検査は member_id だけで行う（デモ用で認証は無い）。結果不明の確定だけは、`x-pelway-member-kind` が `human` でなければ 403 `not_human`
- コメントと承認の分離: コメント欄での Enter は承認にも送信にもならず、承認は承認ボタンの操作だけ、という区別は UI の防御で、HTTP 要求からは区別できない。サーバーが保証するのは `approve` が呼ばれない限り何も送らないことだけ（`approval.rs` の冒頭）

## How to get to it (user POV)

**利用者の道筋は通っていない。** デモサーバーは空の台帳（`ApprovalLedger::new()`）で起動し、カードを作る HTTP 経路は無い。デモの流れ（メンション → 決定 → メール下書き）は `AwaitingSendApproval` まで進むが、下書きから承認カードを作る実装（#332）はまだ無い。したがって利用者が承認カードを開いてコメントを書き、承認ボタンを押す経路には、今の main では辿り着けない。

意図された道筋（技術仕様 03・04）: 承認カードが判断待ちに届き、承認者（デモでは山本）が内容と送信先を見て、必要ならコメントを残し、承認ボタンで送信を承認する。

## Driving it with verify-run

`verify-run` は承認フローを駆動しない。デモサーバーにカードを作る経路が無く、利用者と同じ HTTP の経路ではカードを用意できないため、テスト専用の経路を足して証明したことにしない。

代わりの確かめ方（いずれも `verify-run` の合否には入らない、crate レベルの証拠）:

- HTTP 境界の振る舞い（コメント成功時の応答の版と状態、承認者でない操作の 403、冪等キーの処理中 409 と再利用 422、同時承認で送信がちょうど 1 回であること、経路と本文の card_id の不一致の 422）。テストは台帳に直接カードを作る fixture で行う（公開の経路ではカードを作れないため）: `mise exec -- cargo test -p pelway-http --locked --offline --test http`
- 台帳の振る舞い（コメント保存の前後で `snapshot_hash` と版が変わらないことは `comment_keeps_snapshot_hash_and_version`、版・snapshot・冪等キーの検査、送信の 1 回性、中止で `AwaitingSendApproval` に戻ること）: `mise exec -- cargo test -p pelway-contract --locked --offline ledger`
- 境界の形式（ヘッダー欠損の 400、GET の 405、形式の合わない要求の応答）: `mise exec -- cargo test -p pelway-http --locked --offline --test edge`

## Gotchas

- コメント保存の 200 は送信の成否を意味しない。状態・版・`snapshot_hash` は変わらない。「コメントを残せた = 送信に進んだ」はこの API のよくつく嘘である
- 承認の 200 は実際の送信を意味しない。疑似送信で、外部 I/O は無効。`SentAwaitingReply` は「送信済みで返信待ち」の構造を表すが、相手先には何も届いていない
- 冪等リプレイの 200 では疑似送信が増えない。HTTP のハンドラは `send_log` が増えたときだけ承認・疑似送信の監査出来事を出す。200 を見て「今送信された」と読むのは嘘である
- デモサーバーではカードが 1 枚も無いので、存在するはずのカードを前提にした確認はすべて 404 か 409 にしかならない。エラーの応答を並べても承認フローが通ったことにならない
- UI はまだ土台表示だけで、承認ボタンもコメント欄も無い（`features/client-ui.md`）。Enter とクリックの区別は UI の防御であり、UI が無い今はどこにも強制されていない
