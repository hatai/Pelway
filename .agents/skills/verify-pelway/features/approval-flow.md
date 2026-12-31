# 承認フロー

## Sub-features

- コメント保存: `POST /v1/approvals/{card_id}/comments`、本文 `SaveCommentRequest`。コメントを保存するだけで、状態・`card_version`・`snapshot_hash` のいずれも変えず、送信もしない。現在の `snapshot_hash` を返す。送信承認待ちでないカードには 409 `not_awaiting_approval`
- 承認（疑似送信）: `POST /v1/approvals/{card_id}/approve`、本文 `ApproveRequest`。新規の承認は `card_id`・`card_version`・`snapshot_hash` がすべて現在のカードと一致し、`send_route` がサーバーの今の送り方の種類と同じときだけ受け付け、疑似送信を 1 回だけ行う。状態は `AwaitingSendApproval` → `Sending` → `SentAwaitingReply` と進む
- 承認（本物の送信）: 本物のメール送信を有効にしたサーバーだけで、顧客への送信のカードを承認すると外へ出る。有効にする方法と確かめ方は `docs/dev-environment.md` の「本物のメール送信」、試験は `crates/pelway-http/tests/real_send.rs`。`verify-run` は有効にする設定があると起動を断る
- 承認の応答と記録: 応答（`ApproveOutcome`）は承認で確定した宛先と本文を返し、台帳の疑似送信の記録（`SimulatedSendRecord`）は確定した中身の全体（宛先・件名・本文など）を残す
- 直す（改訂）: `POST /v1/approvals/{card_id}/revise`、本文 `ReviseRequest`（`card_id`・`card_version`・`body`）。変えられるのは本文だけで、宛先などの欄を付けた要求は 400。版が 1 上がり、状態は `AwaitingSendApproval` のまま、応答で新しい版と `snapshot_hash` を返す。旧版への承認は 409 `version_conflict` になり、新しい版で承認し直す。直せるのはカードの承認者だけ（403 `not_decider`）。古い版からの改訂は 409 `version_conflict`、送信済みなら 409 `not_awaiting_approval`、空白だけの本文は 422 `empty_body`
- カードの読み取り: `GET /v1/approvals/{card_id}?actor={member_id}`。応答は `ApprovalCardDetail`（カードと、承認したときの送り方）。`actor` は必須だが、閲覧の可否は検査しない（認証の無いデモ用。チャンネルを指定する GET と違い、参加していない人にも返す）
- 冪等キー: 承認の本文に冪等キーを付ける。冪等キーの照合は現在のカードの版の検査より先で、記録済みの要求と比べる。同じキー・同じ内容の再送は、完了済みなら最初と同じ結果を返し 2 回目の送信をしない（送信後にカードの版が進んでいても、元の要求の再送は記録済みの結果を返す）。処理中なら 409 `approval_in_progress`。同じキーで違う内容なら 422 `idempotency_key_reused` で前の結果は返さない。送信前の検査で失敗した場合はキーを記録しない
- 結果不明の確定: `POST /v1/approvals/{card_id}/outcome`、本文 `ConfirmOutcomeRequest`。結果が分からない外部への送信を、承認者が「送信済み」か「未送信」に確定する。カードが結果不明になるのは、本物の送信を有効にしたときだけ。画面では、結果不明のカードの欄から確定する
- 承認者の検査: カードの承認者（`decider`）でなければ 403 `not_decider`。操作者は合成ヘッダー `x-pelway-member-id`・`x-pelway-member-kind` で受け、身元の検査は member_id だけで行う（デモ用で認証は無い）。結果不明の確定と、本物の送信になる承認は、`x-pelway-member-kind` が `human` でなければ 403 `not_human`
- コメントと承認の分離: コメント欄での Enter は承認にも送信にもならず、承認は承認ボタンの操作だけ、という区別は UI の防御で、HTTP 要求からは区別できない。サーバーが保証するのは `approve` が呼ばれない限り何も送らないことだけ（`approval.rs` の冒頭）

## How to get to it (user POV)

判断待ちカードで案を決めると、runner が下書きから作った承認カードが #案件B の会話の中に出て、山本として表示すると、直す・承認・疑似送信ができる。開発版での操作は `client-ui.md` にある。田中には同じカードが操作のボタンなしで出る。

意図された道筋（技術仕様 03・04）: 承認カードが判断待ちに届き、承認者（デモでは山本）が内容と送信先を見て、必要ならコメントを残し、承認ボタンで送信を承認する。

## Driving it with verify-run

`verify-run --feature mail-draft` は、下書きから承認カードができて読み直せるところまでを確かめる（`mail-draft.md`）。直す・承認・疑似送信は駆動しない。

代わりの確かめ方（いずれも `verify-run` の合否には入らない、crate レベルの証拠）:

- 依頼から疑似送信までの通し（下書きのカード化、改訂、旧版への承認の拒否、再承認、疑似送信）: `mise exec -- cargo test -p pelway-http --locked --offline --test runner_mention`
- HTTP 境界の振る舞い（コメント成功時の応答の版と状態、承認者でない操作の 403、冪等キーの処理中 409 と再利用 422、同時承認で送信がちょうど 1 回であること、経路と本文の card_id の不一致の 422、本文 1 文字の改訂での旧版の失効と再承認、応答と送信記録に残る宛先と本文、改訂の拒否）。テストは台帳に直接カードを作る fixture で行う: `mise exec -- cargo test -p pelway-http --locked --offline --test http`
- 画面の振る舞い（カードの表示、直した後の再承認、旧版の停止、連打）。偽のサーバーにつなぐ: `mise run client:verify`（`client/apps/desktop/src/renderer/approval.test.tsx` と `client/packages/core/src/approval-live.test.ts`）
- 台帳の振る舞い（コメント保存の前後で `snapshot_hash` と版が変わらないことは `comment_keeps_snapshot_hash_and_version`、版・snapshot・冪等キーの検査、送信の 1 回性、中止で `AwaitingSendApproval` に戻ること）: `mise exec -- cargo test -p pelway-contract --locked --offline ledger`
- 境界の形式（ヘッダー欠損の 400、GET の 405、形式の合わない要求の応答）: `mise exec -- cargo test -p pelway-http --locked --offline --test edge`

## Gotchas

- コメント保存の 200 は送信の成否を意味しない。状態・版・`snapshot_hash` は変わらない。「コメントを残せた = 送信に進んだ」はこの API のよくつく嘘である
- 承認の 200 は実際の送信を意味しない。既定は疑似送信で、`SentAwaitingReply` になっても相手先には何も届いていない。どちらで動いているかは、サーバーの起動時の出力の `mail=` と、カードの読み取りの応答の `send_route` で分かる。画面のカードも、承認の前は `send_route` を使って知らせ、承認の後は送信の記録の `route` で決める。`route` の無い古い記録では、本物とも模擬とも出さない
- 冪等リプレイの 200 では疑似送信が増えない。HTTP のハンドラは `send_log` が増えたときだけ承認・疑似送信の監査出来事を出す。200 を見て「今送信された」と読むのは嘘である
- デモサーバーは起動直後にはカードが 1 枚も無い。カードを作る HTTP の経路も無く、決定のあとに runner が作るまで、カードを前提にした確認は 404 にしかならない
- 同じ意味の本文（改行コードや末尾の空白だけの違い）への改訂では `snapshot_hash` は変わらないが、版は上がるので旧版への承認は通らない
- 本文を直す欄の Enter が保存にも承認にもならないのは UI の防御である。「送る」にフォーカスがあるときの Enter は承認になる。そのため、直すのをやめた後と保存した後のフォーカスは「送る」へ移さない。Enter の押し続けでフォーカスが移った先と、ダブルクリックの 2 打目の「送る」も、画面が効かなくしている。HTTP 要求からは区別できない
- アプリを開き直すと、カードは元の位置ではなく会話の一番下に出る。サーバーのカードに作成時刻が無く、画面は見つけたときの最後の発言の後に置くため
- 応答の届かなかった承認は、押してから `APPROVE_WINDOW_MS`（`client/packages/core/src/approval.ts`）を過ぎると、サーバーが戻っても自動では送られない。もう一度「送る」を押すのを待つ
- ほかの画面で本文が直されるか、サーバーの送り方が変わると、画面は旧版を見せたまま承認を止め、「最新の版を見る」（送り方だけが変わったときは「今の送り方を見る」）を押すまで替えない。表示が変わらないのを不具合と読み違えない
