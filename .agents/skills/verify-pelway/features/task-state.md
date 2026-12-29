# タスク状態遷移

## Sub-features

- 状態の定義: `TaskState` は技術仕様 03 §3 の 9 状態（`Requested` / `Working` / `AwaitingDecision` / `AwaitingSendApproval` / `Sending` / `SentAwaitingReply` / `OutcomeUnknown` / `Stopped` / `Done`）。正規定義は `crates/pelway-contract/src/task.rs` の 1 つだけ
- runner が作る遷移（`crates/pelway-runner`、メモリだけの runner-lite）: メンションでタスクを `Working` で登録（`Requested` は経由しない）→ A/B 案を投稿して `AwaitingDecision` → 決定の確定で `Working`（下書き生成）に戻り → 下書きから承認カードを作り、投稿して `AwaitingSendApproval`。LLM の検証失敗は 1 回だけ再試行し、それでもだめな場合やタイムアウト・提供元の失敗は台本の応答に落ちて進む（`Stopped` を経由しない）。停止処理（「止まりました」の投稿と `Stopped` への状態の記録）に入るのは 4 筋ある: 下書きの承認カードを作れないとき（確認を求める投稿はしない）、LLM を呼ぶ根拠（設定された目的がワークスペースで有効であること）が確認できないとき（LLM も台本も試さず、そのまま止まる）、有効な応答を得たあと案の投稿や判断待ちの作成を完了できない失敗（台本は試さない。承認台帳のロック取得の失敗など）、台本の応答でも完了できない失敗。状態の記録はタスク台帳のロックが取れたときだけ成功するため、案の投稿のあとでタスク台帳のロック取得に失敗した経路では、停止処理に入っても同じロックを使う状態の更新が失敗し、タスクは `Stopped` にならない（承認台帳のロックは別のロックなので、その失敗では状態を記録できる）
- 決定の続行の検査: 判断待ちの決定を受け付けるのは、runner が作った未決の決定と `decision_id` が一致するときだけ。一致しない決定の確定では下書き生成に進まない
- 台帳が作る遷移（`crates/pelway-contract/src/ledger.rs`）: 承認で `AwaitingSendApproval` → `Sending` →（疑似送信）→ `SentAwaitingReply`。送信前の中止では `Sending` から `AwaitingSendApproval` に戻る
- まだ作られない状態: `Requested`・`OutcomeUnknown`・`Done` を出力する経路は今の main に無い。`OutcomeUnknown` は受信トレイ（`inbox.rs`）が表示側として読むが、そこへ遷移させる実装は無い

## How to get to it (user POV)

利用者に見えるのは、情報パネルの AI Bot に付く「作業中」と「判断待ち」（`GET /v1/channels/{channel_id}/bot-status`。意味は `crates/pelway-contract/src/bot_status.rs`）と、状態遷移に伴うチャンネルへの投稿である。タスク 1 件ごとの状態を読み取る HTTP 経路は無く、runner はプロセス内のメモリにだけ状態を持つ。投稿では、ハルの「受付」「A/B 案」「下書き生成中」「下書き」の各投稿を通して、タスクがどの段階にあるかを間接的に知る。

## Driving it with verify-run

`verify-run --feature decision` は、メンション → A/B 案の投稿（`Working` → `AwaitingDecision` に対応）→ 決定までを利用者と同じ HTTP の経路で動かすが、タスクの状態そのものは観測しない（`bot-status` の数も読まない）。決定後の下書きは、`verify-run --feature mail-draft` が承認カードの状態（`awaiting_send_approval`）まで読み直して確かめる。

代わりの確かめ方（crate レベルの証拠。`verify-run` の合否には入らない）:

- `bot-status` の数が依頼から送信まで変わる様子: `mise exec -- cargo nextest run -p pelway-http --test runner_mention bot_status`
- 遷移と台本フォールバック（メンション → `AwaitingDecision`、決定 → `AwaitingSendApproval`、利用根拠が無いとき LLM を呼ばず `Stopped`、見知らぬ決定では進まないこと、承認カードを作れないとき `Stopped` になること。案の投稿や判断待ちの作成に失敗して `Stopped` になる経路を確かめるテストは無い）: `mise exec -- cargo test -p pelway-runner --locked --offline --test runner`
- 台帳側の遷移（承認で `Sending`・`SentAwaitingReply`、中止で戻ること）: `mise exec -- cargo test -p pelway-contract --locked --offline ledger`

## Gotchas

- 進捗の投稿は状態遷移の写しではない。「依頼を受け付けました」などの行は固定段階の 1 行で、投稿に成功しても状態が進んだ証拠にはならず、投稿が無くても状態が進んでいることがある。チャンネルの投稿から状態を逆引きするのはこの領域のよくつく嘘である
- 状態はメモリにだけある。プロセスを止めるとタスクは消え、再開しても状態は復元されない。永続化された正本（技術仕様の目標構成では DB）に読み直す経路は無い
- `Stopped` は LLM の失敗そのものを意味しない。検証失敗・タイムアウト・キー不足では台本に落ちて進む。停止処理に入るのは、LLM を呼ぶ根拠が確認できず最初から止まる場合（台本も試さない）と、案の投稿や判断待ちの作成を完了できない失敗（有効な応答を得ていても台本は試さない）、台本でも進めない失敗、下書きの表示文が reply-guard の内容検査に止められた失敗、下書きの承認カードを作れない失敗である。進捗の行と、承認カードを作ったあとの下書きの投稿は、reply-guard に止められても停止処理に入らない。タスクが `Stopped` になるのは停止処理で状態を記録できる場合（タスク台帳のロックが取れる場合）だけで、タスク台帳のロック取得の失敗が原因のときは状態は `Stopped` にならない。`Stopped` のタスクは runner の API（`provide_fallback`）では A/B の形の返信で進め直せるが、その API を呼ぶ HTTP の経路はまだ無い
- runner のタスクの状態は `AwaitingSendApproval` から先へ進まない。`Sending` 以降は台帳の承認カードの状態で、`GET /v1/approvals/{card_id}` で読む。疑似送信のあともタスク側は `AwaitingSendApproval` のまま残る
- 9 状態のうち 3 状態（`Requested`・`OutcomeUnknown`・`Done`）は定義だけが先にあり、遷移を作る実装はまだ無い。「状態がある」と「その状態に到達できる」を混同しない
