# Issue #333 実装者メモ

PR-1（#560・通信層）の実装記録。画面結線は PR-2。

## 繰越 nit（この round では直さない）

- `live.rs:291` サーバー応答由来の `channel_id` を要求ターゲットへそのまま差し込んでいる（`:400`・`:467`・`:553` も同じ）。`check_target` が止めるのは空白・制御文字だけで、`?`・`#`・`/` を含む ID はターゲットを変え得る。接続先は 127.0.0.1 のサーバー自身で ID の出どころも同じサーバーなので欠陥ではないが、多層防御として path 成分をエンコードするか unreserved 以外を拒否する余地がある — PR-2 か #450 で検討。
- `live.rs:196` `post_targets` は投稿ごとに 1 件増え成功後も消えない（宛先固定の保証のため意図的）。長時間稼働では上限（古い順に捨てる等）を持たせたい — #450 の検討事項。

以下は PR-2（Electron 版。Issue 本文の 2026-11-26 改訂に従う）。

## 失敗の筋（実装前）

- 失敗の筋: 起動時にチャンネル一覧・メッセージを取りに行かない、または GET にクエリ `actor` を付けずサーバーが 400 を返して、画面に何も出ない
  確かめ方: `client/packages/core/src/live.test.ts` の「bootstrap は … actor クエリ付きで取り、接続中になる」と `client/apps/desktop/src/renderer/App.test.tsx` の「起動時にチャンネルとメッセージが出る」（`cd client && bun test`）
- 失敗の筋: main が `PELWAY_SERVER_URL` を読まず固定値を画面に渡す、未設定で既定値に戻らない、loopback 以外の接続先をそのまま渡す、宣言していない IPC チャンネルで渡して preload の橋に拒まれる
  確かめ方: `client/apps/desktop/src/main/server-config.test.ts` と `client/apps/desktop/src/preload/bridge.test.ts`（`isInvokeChannel("app:server-config")`）
- 失敗の筋: 投稿に合成ヘッダー `x-pelway-member-id`・`x-pelway-member-kind` が無くサーバーが 400 を返す、または自分の投稿が一覧に反映されない
  確かめ方: `live.test.ts` の「投稿は合成ヘッダーで届く」、`App.test.tsx` の「入力して投稿するとサーバーに届く」
- 失敗の筋: ポーリング間隔が 1〜2 秒の範囲外、ポーリングが止まる、差分取得で他ユーザーの投稿を取りこぼす
  確かめ方: `App.test.tsx` の「1500 ms ごとに取り直す」（`setInterval` を spy）と「他ユーザーの投稿がポーリングで出る」
- 失敗の筋: 田中／山本／佐藤に切り替えても GET の `actor` と POST のヘッダーが前のユーザーのまま、bot や未知のメンバーに切り替わる
  確かめ方: `live.test.ts` の「切替後の GET と POST」、`App.test.tsx` の「山本に切り替える」
- 失敗の筋: 再送時に新しい `client_msg_id` を発行して二重に投稿される、再送の応答を一覧に二重に足す、同じ ID を別ユーザー名義で再送してサーバー（workspace×author×client_msg_id の冪等）に別投稿として保存される
  確かめ方: `live.test.ts` の「同じ client_msg_id の再送はサーバーで二重にならない」「切替後に同じ ID の再送は送らない」
- 失敗の筋: サーバーが落ちた・5xx・壊れた JSON のとき接続中のまま表示され、復帰しても「つながっていません」が消えない
  確かめ方: `live.test.ts` の「失敗で切断状態になり復帰で戻る」、`App.test.tsx` の「つながっていません」と「復帰したら帯が消える」
- 失敗の筋: 「つながっていません」が ja だけにあり en に無い、画面が i18n を引かずに文言をべた書きする
  確かめ方: `client/packages/i18n/src/index.test.ts` の「ja と en でキーの集合が一致する」、`App.test.tsx` が画面の文字列を `@pelway/i18n` から引いて比較する
- 失敗の筋: 通信層・画面・main が本文（や `client_msg_id`）を `console` に出す
  確かめ方: `live.test.ts` と `App.test.tsx` の「本文をログに出さない」（`console.*` を spy して canary の本文が渡っていないことを確認）
- 失敗の筋: 履歴が 1 ページ（200 件）を超えるときに続きを取らず古い分が欠ける、満杯ページがカーソルを進めない応答で無限にループする
  確かめ方: `live.test.ts` の「200 件を超える履歴を after_seq で続きを取る」「カーソルが進まない満杯ページは失敗にする」

## PR-2 の分割

PR-2 は 1 本で追加 1622 行（`mise run pr-size`）になり上限（800 行）を超えたため、層ごとの 3 本の PR に分けた。後の PR は前の PR のブランチに積む（積み上げ）。分割の決定と PR ごとの受け入れ条件は Issue #333 のコメントを参照。

- PR-2a `agent/333-client-foundation`: 契約の型・偽サーバー・IPC（main の接続先）・i18n
- PR-2b `agent/333-client-live-session`: 通信層 `LiveSession`（`@pelway/core`）
- PR-2c `agent/333-client-screen-wiring`: 画面結線（`ChannelView`・`useLiveSession`・`App`）と文書

各 PR の最終的な失敗の筋と実装者メモは、以下に PR ごとに書く。

## 失敗の筋（最終、PR-2a）

実装前の筋のうち、PR-2a（契約の型・偽サーバー・IPC・i18n）に関係するもの。残りは PR-2b・PR-2c の節で扱う。

- 失敗の筋: main が `PELWAY_SERVER_URL` を読まず固定値を画面に渡す、未設定で既定値に戻らない、loopback 以外の接続先をそのまま渡す、宣言していない IPC チャンネルで渡して preload の橋に拒まれる、信頼する送り元以外に接続先を渡す
  確かめ方: `client/apps/desktop/src/main/server-config.test.ts` の「PELWAY_SERVER_URL が無ければ既定値（127.0.0.1 の固定ポート）」「PELWAY_SERVER_URL の値をそのまま使う」「宣言した invoke のチャンネル 1 つで、信頼する送り元にだけ渡す」（`IPC_INVOKE_CHANNELS` が `[SERVER_CONFIG_CHANNEL]` と等しいこと。preload の橋はこの一覧の `isInvokeChannel` で通す）
- 失敗の筋: 設定があるのに形が不正なときに黙って既定値へ戻る、エラーの文に拒否した値（認証情報）を書き写す、環境変数が不正なときに起動ごとに落ちる
  確かめ方: `server-config.test.ts` の「設定があるのに loopback 以外・形が不正なら、既定値に戻さずエラーにする」「環境変数が不正なときは、ハンドラが呼ばれるごとにエラーを返す（起動は止めない）」
- 失敗の筋: 偽のサーバーが Issue 327 の契約（GET は `actor` 必須、POST は合成ヘッダー、`client_msg_id` で冪等、`limit`・`after_seq`）と違う応答をして、後の PR の通信層・画面の試験が誤ったワイヤで通る
  確かめ方: `client/test/fake-pelway-server.test.ts` の 5 件
- 失敗の筋: 「つながっていません」が ja だけにあり en に無い、同じキーで引けない
  確かめ方: `client/packages/i18n/src/index.test.ts` の「ja と en でキーの集合が一致する」「「つながっていません」を ja と en の同じキーで引ける」

## 実装者メモ（round 1 / PR-2a）

対象 head: 3bfa948d29d9187e41c0d7f1fd7efec6ace25a29

1. 詰まった箇所: 手順 6: `mise run verify` が `deny-check`（RUSTSEC-2026-0620。この差分は `Cargo.lock` に触れず、`scripts/red-check origin/main` で取り出した木でも同じ失敗。#886・PR #887）と `script-test` の `verify-run.test.sh`（#692。同じく origin/main でも失敗）で印が残らず、push は `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で行った。手順 8（積み上げ PR の push）: `scripts/agent-gh-pr-size-gate` は `branch.<名>.gh-merge-base` が無いと base を origin/main として数えるが、実装担当の sandbox では `.git/config` が読み取り専用で書けない（`git config` が `Device or resource busy`）
2. 曖昧だった文: 「後の PR は前の PR（親 PR）のブランチに積ませる。」（skill `command-team` の「分割を認めるとき」）
3. 仮定と解釈: `FetchLike`（通信に使う fetch の型）は `@pelway/core` でなく `@pelway/contracts` に置いた。偽サーバー（PR-2a）と通信層（PR-2b）の両方が使い、PR-2a だけでも型検査が通るようにするため。選ばなかった解釈: core に置いて偽サーバーを PR-2b に回す（PR-2b が約 940 行になり上限を超えるため）。既定の接続先 `http://127.0.0.1:8787` は Slint 版 `live.rs` と同じ暫定値（#590 の固定ポートは未確定）。`wire.ts` の型は手書き（#751 の ts-rs の書き出し = PR #884 が未マージ）
4. 足りなかった情報・検証手段: 積み上げ PR を sandbox から push する手順が `docs/dev-environment.md` に無い（`gh-merge-base` は `gh pr create --base` が書くが、sandbox では書けない）
5. 改善案: `docs/dev-environment.md` の「実装担当の sandbox（agent-sandbox）」に「積み上げ PR の push に要る `branch.<名>.gh-merge-base` は sandbox から書けない。親 PR のマージ後まで待つか、ホスト側で設定する」を足す

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 2 / PR-2a）

対象 head: 02e7eb072f1b1d6dfb258f33f97e821825257a8a

1. 詰まった箇所: 手順 9「修正依頼」: main（`12221c43`）の取り込みで `client/packages/contracts/src/index.ts` が衝突した（PR-2a の export と #884 が足した生成型の export）。両側を残して解消した。手順 6: `scripts/agent-gh-resign` はマージコミットを `createCommitOnBranch` で表現できないため、マージを含む push は署名なしのままになる
2. 曖昧だった文: 「PR-2a 用には別の worktree か別名のローカルブランチ（例: agent/333-client-foundation-r1）を使い、upstream は origin/agent/333-client-foundation に揃える。」（開発リードの指示 2026-12-14）
3. 仮定と解釈: upstream の設定は sandbox の `.git/config` には残らないため、push は `HEAD:agent/333-client-foundation` の明示で行い、upstream には依存しなかった。main の取り込みはコンフリクトの解消だけにとどめ、`wire.ts` の ID の型を #884 の生成物（`generated/ids.ts`）へ切り替えることはこの round ではしなかった（取り込みの範囲を広げないため）
4. 足りなかった情報・検証手段: 作業中に main が `12221c43` から `9e24bb90` へ進んだ（PR #877。差分は `client/` に触れない）。新しい main との衝突の有無は `git merge-tree --write-tree HEAD origin/main`（終了コード 0）で確かめた
5. 改善案: `docs/agents/grokbot-runbook.md` の「既存の PR ブランチを引き継ぐ」に「sandbox では upstream の設定は `.git/config` に残らない。push は `HEAD:<PRブランチ>` の明示で足りる」を足す

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 失敗の筋の見直し（round 1）

レビュー（codex・devin・claude、いずれも request-changes）で見つかった筋。追加した試験は、直す前に前の実装で落ちることを確かめた（下の「確かめ方」の括弧書き）。

- 失敗の筋: main が `@pelway/contracts` を bundle の外に置いたまま起動前に落ちる。`bun test` は bun 自身が解決して読むので検出しない
  確かめ方: `client/apps/desktop/electron.vite.config.test.ts`（ビルド出力に `@pelway/*` の import が残らないこと。`externalizeDeps` の除外を外すと落ちる）。開発版と同じビルドを Xvfb 上の Electron で起動し、画面から `app:server-config` を呼ぶ手作業の確認（PR 本文に結果）
- 失敗の筋: 接続先を URL の正規化のあとに検査するため、`:80` が拒まれ、`http://` の無い `host:port` が受理される
  確かめ方: `client/apps/desktop/src/main/server-config.test.ts` の「PELWAY_SERVER_URL の値をそのまま使う（前後の空白と末尾の / は読む。:80 もポート明示で返す）」「設定があるのに `http://127.0.0.1:<port>` の形でなければ、既定値に戻さずエラーにする」（前の実装では `http://127.0.0.1:80` が null になり、`127.0.0.1:9999` が受理されて失敗する）
- 失敗の筋: 偽のサーバーが実サーバーより緩く、実サーバーなら 400 になる要求（空白だけの `actor`、u64 でないページ引数、未知のフィールド・不正 JSON の投稿本文）を 200 で通し、`thread_root` を保存せず、再投稿の一致判定を本文だけで行い、エラーの JSON と 405・空配列の応答が違う
  確かめ方: `client/test/fake-pelway-server.test.ts` の「GET はどの経路でも actor が必須…」「ページ引数は u64…」「無いチャンネルは 404…」「POST は合成ヘッダーが両方必須…」「POST の本文は実契約どおり…」「thread_root を保存し…」（前の実装では `actor=%20`・`limit=-1`・未知フィールド付きの本文が 200、`thread_root` の違う再投稿が 200 で既存を返し、失敗する）
