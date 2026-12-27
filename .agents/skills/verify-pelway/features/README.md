# verify-pelway の機能一覧（feature map）

Pelway の振る舞いレベルの feature map。領域ごとに 1 ファイルに分け、各ファイルは 4 問（何があるか／利用者はどう辿り着くか／ハーネスでどう駆動するか／何がよく嘘をつくか）に答える。wiki ではなくコードとして保守し、map とコードのずれ（ドリフト）は振る舞いを変えた PR と同じ PR で直す。

## 規約

- 領域ごとに 1 ファイルを作り、4 つの見出し（`Sub-features` / `How to get to it (user POV)` / `Driving it with verify-run` / `Gotchas`）に揃え、この表に 1 行足す。
- 状態の根拠には、実際に動かした結果とコードを読んだ確認の両方を使える。コードの確認だけで「失敗」と書くときはその根拠（確認したコードの箇所、または経路が無いこと）を添え、実行の結果と読み取りの結果を取り違えない。「失敗（理由）」は、利用者の道筋が通らないと確かめた結果だけに使い、確かめ方を弱めて通さない。確かめ方は verify-run に限らず、`--feature` の対象外の領域でも、crate のテストやコードの確認で利用者の道筋が不通と分かれば「失敗」と書く。表の `verify-run --feature` 欄にはコマンドが検査する経路を、「状態」欄には代替の確認を含めて判明した利用者経路の成否を書く。`verify-run --feature` で選べるのは `decision` と `mail-draft` だけだが、領域に専用の feature が無くても `decision` の途中で検査される経路がある（欄にはその旨を書く）。verify-run が駆動しない領域は crate のテストなど代わりの確かめ方で状態を裏付ける。実行環境の制約などで確かめられなかった項目は失敗ではなく未評価であり、`references/skip-reporting.md` の skip の規則に従う（失敗と未評価を混ぜない）。
- map に書く事実はコードの実際に合わせる。技術仕様（`docs/technical/`）や ADR に書かれた姿は意図であって実際とは限らず、コードに無いものは「まだ無い」と書く。基点は作業を始める時点の main とするが、振る舞いを変える PR で map を同じ PR で更新するときは、更新後の map の事実と証拠はその PR のコミット（変更後のコード）に合わせる。main にまだ無い経路をその PR が足すなら、map にはその PR のコードと証拠に合う実際を書く（マージの時点で map と main が一致するようにするため）。
- 利用者の道筋が通っていない領域は、`How to get to it (user POV)` に通っていないことを書く。API や crate が実装済みであることと、利用者が辿り着けることは別である。
- 振る舞いを変える PR は、触れた領域の map を同じ PR で更新する（正本は skill `implement-issue` の手順 4）。map がまだ無い領域では新規作成は要らない。map は sweep で順次増やす。
- `Driving it with verify-run` には、verify-run が駆動する経路と駆動しない経路を分けて書く。駆動しない領域には、代わりの確かめ方（crate のテストの実行コマンド）を書き、それが verify-run の合否に入らないことを明記する。

## 前提条件

- 駆動の前提（Linux・道具・秘密の無い環境・証拠の置き場）は `references/verify-run.md` と `references/command-surface.md` に従う。ここには繰り返さない。
- デモの固定条件: 決定者は `demo-serve` が `m-yamamoto` に固定している。LLM は verify-run では台本モード（実 LLM には接続しない）。保存はメモリだけで、プロセスを止めると投稿・タスク・カードは消える。
- map を保守するときの基点は、作業を始める時点の main のコードである（同じ PR で振る舞いと map を更新するときの扱いは「規約」を参照）。実装前の機能・統合前の crate を「動く」と書かない。

## 証拠と skip の報告規則

正本は `references/evidence-format.md` と `references/skip-reporting.md`。map を書く側が必要な要点だけをここに置く。

- `PASS` は、その項目が必要な経路と最終状態まで確認できたことだけを意味する。操作 API が成功を返しただけでは通さない。
- `SKIP` は未評価であり、PASS に数えない。required の項目に skip がある scope は証明できていない。
- map の状態の「失敗（理由）」は skip ではない。確かめられなかったのではなく、確かめた結果として利用者の道筋が通らないことを書く。

## sweep の順序

核の 5 領域（下の表）のあとは、sweep で領域を順次増やす。順序の原則は `docs/agents/review-risk-input.md` の「修正コストが高い場所」と fail-closed の核への近さで、初版の順序は次のとおり（sweep のたびに見直す）。

1. 受信トレイ（`crates/pelway-contract/src/inbox.rs`）: 判断待ちと結果不明の届き方。承認フローとタスク状態遷移の核に直結する
2. 監査出来事と仮名化（`crates/pelway-http/src/log.rs`・`crates/pelway-contract/src/pseudonym.rs`・`trace.rs`）: 監査チェックポイントの核に直結する
3. データ消去（`crates/pelway-http/src/gdpr02_routes.rs`）: 永続データと監査の境界
4. LLM ゲートウェイと台本フォールバック（`crates/pelway-llm`・`crates/pelway-runner/src/demo.rs`）: 外部との境界
5. 返信ガード（`crates/pelway-contract/src/reply_guard.rs`）と残りの契約

## 棚卸し（週次ループへの相乗り）

feature map の棚卸しは、親 spec（Issue #1110）が §8 と呼ぶ週次ループに相乗りする。具体的には、棚卸し担当が週次の棚卸し（長命 PR の棚卸し・作業ログの定期キュレーション・レビュー指摘の週次ダイジェストを行う週 1 回の処理）の中で、前回の点検の上限以降にマージされた振る舞いを変える PR が map を同じ PR で更新したかを点検し、ずれと点検の上限を報告ファイルに記録する。手順の正本は `docs/agents/command-team-details.md` の「feature map の棚卸し」で、棚卸し担当は検出と記録までを行い、map の修正そのものは振る舞いを変える PR または別 Issue に委ねる。

## 核の 5 領域

| 領域 | ファイル | `verify-run --feature` | 状態 |
|---|---|---|---|
| 承認フロー | `approval-flow.md` | なし | サーバー側は動く（下書き → カード → 直す → 承認 → 疑似送信。HTTP テストで確認）。画面ではカードができた後の操作ができるが、その前の決定の画面が無いので利用者の道筋は不通（#821） |
| タスク状態遷移 | `task-state.md` | `decision`（遷移に伴う投稿まで。状態そのものは観測する経路が無い） | 一部だけ観測できる。遷移の検査は crate のテスト |
| チャンネル・メッセージ | `channel-messages.md` | `decision`（起動の合図・段 2・3・5・9） | 動く |
| AI Bot 表示と引き継ぎ | `ai-bot-handoff.md` | `decision`（A/B 案の投稿と判断待ち。固定の進捗行そのものは確かめず、引き継ぎは駆動しない） | 進捗表示と案の提示は動く（LLM は台本モード。受付の進捗行は runner のテストが照合、下書き生成中の行を照合する検査は無い）。Bot → Bot の引き継ぎは利用者の道筋が不通。業務の担当変更と引き継ぎ欄は HTTP テストで確認（画面は #823） |
| 監査チェックポイント | `audit-checkpoint.md` | なし | サーバーに未統合（参照実装）。crate のテストで確認 |

## デモの流れの機能

| 機能 | ファイル | `verify-run --feature` | 状態 |
|---|---|---|---|
| ハルへのメンションから A/B 案 | `mention-proposal.md` | `decision`（段 2・4・5） | 動く（LLM は台本モード） |
| 判断待ちと決定 | `decision.md` | `decision`（段 4・6〜9） | 動く |
| 決定後のメール下書き | `mail-draft.md` | `mail-draft`（段 10） | 動く（承認カードとして読み直せる。LLM は台本モード） |
| クライアント画面からの操作 | `client-ui.md` | なし（会話の部分は `mise run client:e2e`。run の合否に入れない） | 失敗（依存機能が未完成） |
