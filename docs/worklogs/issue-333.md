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

PR-2 は 1 本で追加 1622 行（`mise run pr-size`）になり上限（800 行）を超えたため、層ごとの PR に分けた。PR-2a のレビュー round 1 の修正で偽サーバーが PR-2a2 として切り出され、4 本になった。後の PR は前の PR のブランチに積む（積み上げ）。分割の決定と PR ごとの受け入れ条件は Issue #333 のコメント（`<!-- split-plan -->`）を参照。

- PR-2a `agent/333-client-foundation`: 契約の型・IPC（main の接続先）・i18n
- PR-2a2 `agent/333-client-fake-server`: 偽の Pelway サーバーとその試験
- PR-2b `agent/333-client-live-session`: 通信層 `LiveSession`（`@pelway/core`）
- PR-2c `agent/333-client-screen-wiring`: 画面結線（`ChannelView`・`useLiveSession`・`App`）と文書

各 PR の最終的な失敗の筋と実装者メモは、以下に PR ごとに書く。

## 失敗の筋（最終、PR-2a）

実装前の筋のうち、PR-2a（契約の型・IPC・i18n）に関係するもの。偽サーバーの筋は PR-2a2 の節で、残りは PR-2b・PR-2c の節で扱う。

- 失敗の筋: main が `PELWAY_SERVER_URL` を読まず固定値を画面に渡す、未設定で既定値に戻らない、loopback 以外の接続先をそのまま渡す、宣言していない IPC チャンネルで渡して preload の橋に拒まれる、信頼する送り元以外に接続先を渡す
  確かめ方: `client/apps/desktop/src/main/server-config.test.ts` の「PELWAY_SERVER_URL が無ければ既定値（127.0.0.1 の固定ポート）」「PELWAY_SERVER_URL の値をそのまま使う（前後の空白と末尾の / は読む。:80 もポート明示で返す）」「設定があるのに `http://127.0.0.1:<port>` の形でなければ、既定値に戻さずエラーにする」「宣言した invoke のチャンネル 1 つで、信頼する送り元にだけ渡す」（`IPC_INVOKE_CHANNELS` が `[SERVER_CONFIG_CHANNEL]` と等しいこと。preload の橋はこの一覧の `isInvokeChannel` で通す）
- 失敗の筋: 設定があるのに形が不正なときに黙って既定値へ戻る、エラーの文に拒否した値（認証情報）を書き写す、環境変数が不正なときに起動ごとに落ちる
  確かめ方: `server-config.test.ts` の「設定があるのに `http://127.0.0.1:<port>` の形でなければ、既定値に戻さずエラーにする」「環境変数が不正なときは、ハンドラが呼ばれるごとにエラーを返す（起動は止めない）」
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

## 実装者メモ（round 3 / PR-2a）

対象 head: 4bf16229e5813c150a2dd6814d62cbc126f7a8c3

1. 詰まった箇所: 手順 9: レビュー 3 件（codex・devin・claude）の must-fix を直すと `mise run pr-size` が +858 / -18 になり上限を超えたので、分割計画の改訂（Issue #333 のコメント 7732611360）で偽サーバーを PR-2a2 に切り出した。手順 6: 積み上げ PR（base が親 PR のブランチ）の push は、`scripts/agent-gh-pr-size-gate` が `branch.<名>.gh-merge-base` を読めないと base を origin/main として数える。sandbox では `.git/config` に書けないので、新規ブランチの最初の push でこの値を渡す手段が無い
2. 曖昧だった文: 「正規化の前に入力文字列（trim 後）を `^http://127\.0\.0\.1:(\d+)/?$` 相当で検査してポートを明示で取り、`:80` を受ける試験と、scheme なしを拒否する試験を足す。scheme なしを Slint 版と揃えて受けたいなら、a-2 の変更を指揮役に求め、PR 本文のリスク欄も実装に合わせる。」（PR #891 の claude のレビュー 6334660541）
3. 仮定と解釈: a-2（`http://127.0.0.1:<port>` の形）をそのまま採り、scheme なしは拒んだ（Slint 版 `parse_server_addr` の `host:port` 受けは引き継がず、PR 本文のリスク欄に書いた）。末尾の `/` だけは同じオリジンなので受けた。claude のレビューは `actor=+` を偽サーバーが「空白として通す」例に挙げるが、実サーバーの `pct_decode` は `+` をデコードせず 200 を返すので、実サーバーに合わせた（PR-2a2）。`mise run verify` は既定の TMPDIR だと #692 で exit 1 になるため、`TMPDIR=/dev/shm` で実行して exit 0 と印を得た。Electron での起動確認は `bun test` に入れない（`docs/client-ui-testing.md` の 1 節。E2E は #762）
4. 足りなかった情報・検証手段: 積み上げ PR の最初の push での base の渡し方が `docs/agents/implement-issue-details.md` に無い。Electron の起動確認は Xvfb と `--remote-debugging-port` で行えたが、手順を書いた場所は無い
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、新規ブランチの最初の push での base の渡し方を書く。`docs/adr/0014-desktop-client-electron.md` の「チャンネルを足すときは、宣言・main・preload・画面の模擬を同じ変更で直す」に、チャンネルを使う画面を別の変更に分けるときの扱いを足す（ADR の改訂は #816）

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 4 / PR-2a）

対象 head: c1af59d39cec3327225b895f328db04f49fca356

1. 詰まった箇所: 手順 9「修正依頼」: main（`145ece37`）との競合は `client/README.md` の構成の表 1 か所で、この PR の `packages/contracts` 行と main の `packages/core` 行（#1074 の `01e32ccf7`）を両側残した。手順 6: main の取り込み後の 1 回目の `mise run verify` は `pelway-http::demo_server` の 3 件が応答の読み取りの 2 秒の期限切れで失敗し、同じ試験を単独で再実行すると通った。2 回目の verify は exit 0 で、その印で push した
2. 曖昧だった文: 「競合の解消は変更として扱うため、新しい head は新しい round になり、レビューと QA をやり直す（skill command-team の「マージ」「レビューのラウンド」）。…同じ round で、Codex の行頭が [文書のずれ] の nit 4 件も直す」（開発リードの指示 2026-12-15 22:3x JST）
3. 仮定と解釈: round 2（head `17dfb3ea` の codex の approve）のラウンドサマリーは未投稿だったので、round 2（レビューの処理）と round 3（修正依頼と nit。`review: none` の形）の 2 件を投稿した。ADR 0014 への追記は決定の変更ではなく、承認済みの分割（hatai の `<!-- split-plan -->`）に合わせた注記なので、改訂の注記は足さなかった
4. 足りなかった情報・検証手段: main の取り込みで `packages/core/` に契約と承認カードの状態機械が入った。PR-2b が README の `packages/core` 行に通信層を足すので、PR-2b の main の取り込みでこの行を見直す
5. 改善案: `crates/pelway-http/tests/demo_server.rs` の `http()` の読み取りの期限（2 秒）は、`mise run verify` で並列に走ると負荷で超えることがある。期限を長くするか、起動口の ready 待ちを確実にする

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 5 / PR-2a）

対象 head: 29b8a330df90f073a63520672a35e380c6742c93

1. 詰まった箇所: 手順 9「Approve のとき」: `[文書のずれ]` の nit だけの修正なので round には数えず、ラウンドサマリーは round 3 のままにした（head `ee73bd12` の codex・claude の approve の 2 件）。変更は作業ログ 53 行目の旧試験名 1 か所
2. 曖昧だった文: 「[文書のずれ] の nit だけを直す回は round に数えない（skill implement-issue の手順 9。ラウンドサマリーの round は今のまま）。」（開発リードの指示 2026-12-16 02:3x JST）
3. 仮定と解釈: claude のレビュー（6353028677）の `[文書のずれ]` のうち、作業ログの round 4 メモ（ラウンドサマリーが無いという指摘）と PR 本文・タイトルの指摘は、レビューの投稿後に前回の round 3 で投稿・更新済みなので変えていない。印の無い nit（`http://127.0.0.1:0` を受け付けること）は直していない
4. 足りなかった情報・検証手段: 現 head の CI の結果は check-runs API で確かめた（`.agents/skills/implement-issue/required-checks` は pass を返すが、成否と run の URL は API から読む）。head `ee73bd12` は run 49560814078 で `mise run verify` と `pr-size` が success
5. 改善案: `docs/agents/implement-issue-details.md` の「修正依頼の round」に、PR 本文の CI の記述は push 後に check-runs API で確かめてから書くことを書く

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 失敗の筋（最終、PR-2a2）

実装前の筋の偽サーバーの分と、PR-2a のレビュー round 1（codex・devin・claude）で見つかった筋。追加した否定の試験は、修正前の偽サーバー（PR #891 の head `e49dae40` に入っていた版）では 7 件とも落ちることを確かめた。

- 失敗の筋: 偽のサーバーが Issue 327 の契約（GET は `actor` 必須、POST は合成ヘッダー、`client_msg_id` で冪等、`limit`・`after_seq`）と違う応答をして、後の PR の通信層・画面の試験が誤ったワイヤで通る
  確かめ方: `client/test/fake-pelway-server.test.ts` の「POST は合成ヘッダーが両方必須で、種別は 4 値のどれか。クエリ actor は要求しない」「受けた要求をメソッド・パス・クエリ・ヘッダー・本文つきで記録する」
- 失敗の筋: 偽のサーバーが実サーバーより緩く、実サーバーなら 400 になる要求（空白だけの `actor`、u64 でないページ引数、未知のフィールド・不正 JSON の投稿本文）を 200 で通す
  確かめ方: `fake-pelway-server.test.ts` の「GET はどの経路でも actor が必須（デコードして White_Space を除いたあとに空だと 400）」「ページ引数は u64 として読める 10 進数（先頭に + を 1 つ付けてよい）で、それ以外は 400」「POST の本文は実契約どおり: 未知のフィールド・不正 JSON・型違いは 400 応答。thread_root の省略は null」（試験名は round 5 で変えた名前）
- 失敗の筋: `thread_root` を保存せず、再投稿の一致判定を本文だけで行うため、実サーバーなら 409 の再投稿を 200 で既存として返す
  確かめ方: `fake-pelway-server.test.ts` の「thread_root を保存し、同じ投稿者・ID の再投稿は内容がすべて同じときだけ既存を返す」
- 失敗の筋: エラーの JSON の形とステータス（405・空配列）が実サーバーと違い、通信層がエラーコードや空一覧の処理を誤って検証する
  確かめ方: `fake-pelway-server.test.ts` の「無いチャンネルは 404、無い workspace のチャンネル一覧は 200 の空配列、経路に無いメソッドは 405」と、各試験が `{"code": "..."}` の本文を照合すること

## 実装者メモ（round 1 / PR-2a2）

対象 head: 94f86a495c665af8c41d5219ab68ba5379d23026

1. 詰まった箇所: 手順 6: 最初の push は pr-size ゲートで止まった（`branch.<名>.gh-merge-base` が無いため base を origin/main として +880 / -18 と数えた）。hatai の決定でホスト側の `.git/config` に `branch.agent/333-client-fake-server.gh-merge-base = agent/333-client-foundation` が設定されてから通った。`mise run pr-size` は base が origin/main なので積み上げ PR ではそのまま使えず、`bash scripts/pr-size.sh --base origin/agent/333-client-foundation` で測った
2. 曖昧だった文: 「外した偽サーバーとその試験を、round 1 の must-fix への対応（実サーバーに合わせた actor とページ引数の検証、冪等の照合、POST 本文の検証、エラー本文・ステータスの形）を保ったまま足す。」（開発リードの指示 2026-12-15 20:1x JST）
3. 仮定と解釈: 偽サーバーの GET の解析は実サーバーの `query_param`・`pct_decode` と同じにすることにした（`+` はデコードしない、UTF-8 として無効なら 400）。ただし round 1 の時点では、actor の前後の空白に ECMAScript の `trim()` を使ったこと（実サーバーの `trim()` が除く U+0085 を残し、実サーバーが残す U+FEFF を除く）、先頭の BOM を `TextDecoder` が落とすこと、ページ引数の先頭の `+` を拒めたことの 3 点が実サーバーと違っていた（round 4 のレビューの指摘。round 5 で揃えた）。claude のレビューは `actor=+` を偽サーバーが「空白として通す」例に挙げるが、実サーバーでは `+` は空白にならず空でない actor として 200 になる（`crates/pelway-http/src/lib.rs` の `query_param_decoded` の注釈）ので、実サーバーに合わせて 200 を試験で固定した。`FetchLike` は `@pelway/contracts` に置いたまま（偽サーバーと PR-2b の通信層の両方が使う）
4. 足りなかった情報・検証手段: 修正前の偽サーバーはこのブランチの歴史に無いため、否定の試験がそれで落ちることは `scripts/red-check e49dae40b3b13990a1e9aae2fb48795e8f516cf1 --keep client/test/fake-pelway-server.test.ts`（PR #891 のレビュー対象の head）で確かめた。`mise run verify` は既定の TMPDIR だと #692 で exit 1 になるため `TMPDIR=/dev/shm` で実行した
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の手順 6 に「積み上げ PR の新規ブランチの最初の push の前に `branch.<名>.gh-merge-base` が要る。実装担当の sandbox では書けないのでホスト側で設定してもらう」を書く

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 2 / PR-2a2）

対象 head: f9c152f536196e485e96b23b94e731af81c069f9

1. 詰まった箇所: 手順 9「修正依頼」: 親 PR #891 の新しい head（`ee73bd12`）の取り込みで `client/README.md` と `docs/worklogs/issue-333.md` が競合した。README は親（main）の `packages/core` 行とこの PR の `test` 行を、作業ログは親の実装者メモ round 4 とこの PR の節を、それぞれ両側残した
2. 曖昧だった文: 「PR-2a2（#1205）は PR-2a の新しい head を merge で取り込む（base は替えない）。」（開発リードの指示 2026-12-15 22:3x JST）
3. 仮定と解釈: 親の head の取り込みも変更として扱い、この PR にはまだレビューが無いため round 1 の `review: none` の形でラウンドサマリーを投稿した
4. 足りなかった情報・検証手段: README の構成の表は `bun fmt` が列幅を整えるので、親と子が同じ表を触ると必ず競合になる。このとき親の行と子の行を残してから `bun fmt` で整え直せばよいことが分かった
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、親 PR に修正が入ったときに子が親の新しい head を merge で取り込む手順と、そのときのラウンドサマリーの形を書く

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 3 / PR-2a2）

対象 head: d71b2464fa4d0784f617329b32873617bb2ff2df

1. 詰まった箇所: 手順 9「修正依頼」: 親 PR #891 のマージの後に main（`63cef389`）を merge で取り込んだ。競合は `client/README.md`（main が構成の表の列幅と core・tokens・i18n の行を変え、この PR は test 行に偽サーバーを足した）と `docs/worklogs/issue-333.md`（main の実装者メモ round 5 / PR-2a と、この PR の節とメモが同じ位置への追記）の 2 か所。README は main の表に test 行の変更だけを重ね、作業ログは両側を残して PR-2a のメモを先に置いた。手順 6: pre-push ゲートが止まった。親 PR が base のときにホスト側で設定した `branch.agent/333-client-fake-server.gh-merge-base = agent/333-client-foundation` が残っていて、親ブランチの削除後に base を解決できない（`差分を測れません（base: origin/agent/333-client-foundation）`）。sandbox では `.git/config` に書けない
2. 曖昧だった文: 「Bring the checked-out branch up to date with `main` using this repository's convention, resolve every conflict while preserving the intent of both sides, and verify the project still builds before pushing.」（利用者の指示 2026-12-18）
3. 仮定と解釈: PR の base は親 PR のマージで main に替わっていることを GitHub で確かめ、base は変えていない。ゲートを通すための設定の注入や detached HEAD からの push は、このスレッドの決まり（ゲートが止めたら push せず報告する）に従って使わず、ホスト側での設定の削除を頼んだ
4. 足りなかった情報・検証手段: `target/` が失われていたため、pre-commit フックと verify はフルビルドから走った（verify は 681 秒）
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に、親 PR のマージ後に子を push するときはホスト側の `branch.<子>.gh-merge-base` を消すことを書く

使ったスキル: implement-issue、ja-text-communication

## 実装者メモ（round 4 / PR-2a2）

対象 head: 49f3eb8cbcee34e350aa0386e8f7790dbf884ed9

1. 詰まった箇所: 手順 9「修正依頼」: main（`d778c55d`。#1182 と #917 のマージ後）を merge で取り込んだ。競合は `client/README.md` の構成の表 1 か所で、main が `packages/tokens/` 行を変え（正本 JSON を CSS 変数に写す変換と生成スクリプト）、この PR は test 行に偽サーバーを足している。main の表に test 行の変更だけを重ねた（前回の解消で test 行に残った余分な空白も直した）。作業中に main が `427ba984`（#1022。文書のみ）へ進んだので、push の前に もう一度 merge した（競合なし）
2. 曖昧だった文: 「PR #1205 は実装スレッドに main を取り込ませて client/README.md のコンフリクトを解消し、pushさせてください」（濱田さんの承認 2026-12-19 15:23 JST。開発リード経由）
3. 仮定と解釈: 「取り込むのは作業時点の最新の origin/main」は、push の直前に fetch して main が進んでいれば取り直すことと解釈した。マージコミットの未署名は admin マージ前提で許容されている（濱田さんの 2026-12-18 22:41 JST の決定）ため、履歴は書き換えていない
4. 足りなかった情報・検証手段: `target/` がまた失われていたため、pre-commit フックと verify はフルビルドから走った（verify は 527 秒）
5. 改善案: `client/README.md` の構成の表は `bun fmt` が列幅を整えるため、行を 1 つ変えるだけでも表全体が競合する。表を箇条書きに分けるか、表の更新をまとめて行う

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 失敗の筋の見直し（round 5、PR-2a2）

PR-2a2 のレビュー round 4（head `adc47fe0` に付いた Codex のレビュー 6422244770 と Devin のレビュー 6422310082。どちらも request-changes）が見つけた筋。どれも、実サーバー（`pelway-http` の `serve_with_store` に偽サーバーと同じ seed の保存部を持たせたもの）と偽サーバーに同じ要求を送ると応答が違うことで確かめた（323 要求のうち、修正前の偽サーバーは 49 要求で不一致）。

- 失敗の筋: GET の actor のデコードと前後の空白の除去が、実サーバーより広いところと狭いところがある。U+0085 だけの actor は実サーバーでは空になるので 400 だが 200 で通す。先頭の BOM（U+FEFF）だけの actor は実サーバーでは空でないので 200 になるはずが、400 で拒む
  確かめ方: `client/test/fake-pelway-server.test.ts` の「GET はどの経路でも actor が必須（デコードして White_Space を除いたあとに空だと 400）」（3 つの GET 経路で `actor=%C2%85` が 400、`actor=%EF%BB%BF` が 200）
- 失敗の筋: ページ引数を 10 進の数字だけに狭めていて、実サーバーが u64 として読む `limit=+1` を 400 で拒む。実サーバーでは通る要求を、通信層の試験が失敗として扱う
  確かめ方: 「ページ引数は u64 として読める 10 進数（先頭に + を 1 つ付けてよい）で、それ以外は 400」（`limit`・`after_seq`・`before_seq` の `+` 付きの値と、返るページの内容）
- 失敗の筋: POST の本文に 64 KiB の上限が無く、実サーバーなら 413 で拒まれる長い本文を保存して 200 を返す。長い本文を送ったクライアントが投稿成功として扱われる
  確かめ方: 「POST の本文は 64 KiB まで。超えたらヘッダーと本文の検査より先に 413 で拒み、保存しない」（上限ちょうどは 200、1 バイト超は 413、多バイトの本文、保存件数）
- 失敗の筋: POST の本文の同じフィールドの重複を `JSON.parse` の後の値で上書きして受け、対にならないサロゲートのエスケープも文字列として通す。実サーバーはどちらも 400
  確かめ方: 「POST の本文に同じフィールドが複数回あるか、対にならないサロゲートのエスケープがあるときは 400 で保存しない」
- 失敗の筋: 試験の補助関数が成功応答の本文だけを見ていて、偽サーバーが 200 でないステータスを返しても気付かない
  確かめ方: 補助関数 `seqs()`（ページ取得）と `posted()`（初回投稿と同一内容の再送）がステータス 200 を照合する

## 失敗の筋（round 5 の最終、PR-2a2）

round 4 までの最終版の筋を残し、round 4 のレビューで見つかった筋を足した。試験名は round 5 のもの。

- 失敗の筋: 偽のサーバーが Issue 327 の契約（GET は `actor` 必須、POST は合成ヘッダー、`client_msg_id` で冪等、`limit`・`after_seq`）と違う応答をして、後の PR の通信層・画面の試験が誤ったワイヤで通る
  確かめ方: `client/test/fake-pelway-server.test.ts` の「POST は合成ヘッダーが両方必須で、種別は 4 値のどれか。クエリ actor は要求しない」「受けた要求をメソッド・パス・クエリ・ヘッダー・本文つきで記録する」
- 失敗の筋: 偽のサーバーが実サーバーより緩く、実サーバーなら 400 になる要求（空白だけの actor、u64 として読めないページ引数、未知のフィールド・不正 JSON・型違い・同じフィールドの重複・対にならないサロゲートのエスケープを含む投稿本文）を 200 で通す
  確かめ方: `fake-pelway-server.test.ts` の「GET はどの経路でも actor が必須（デコードして White_Space を除いたあとに空だと 400）」「ページ引数は u64 として読める 10 進数（先頭に + を 1 つ付けてよい）で、それ以外は 400」「POST の本文は実契約どおり: 未知のフィールド・不正 JSON・型違いは 400 応答。thread_root の省略は null」「POST の本文に同じフィールドが複数回あるか、対にならないサロゲートのエスケープがあるときは 400 で保存しない」
- 失敗の筋: 偽のサーバーが実サーバーより狭く、実サーバーなら 200 になる要求（U+FEFF だけの actor、`limit=+1` のような `+` 付きのページ引数）を 400 で拒む。実サーバーでは通る通信層の試験が失敗する
  確かめ方: `fake-pelway-server.test.ts` の「GET はどの経路でも actor が必須（デコードして White_Space を除いたあとに空だと 400）」「ページ引数は u64 として読める 10 進数（先頭に + を 1 つ付けてよい）で、それ以外は 400」
- 失敗の筋: POST の本文に 64 KiB の上限が無く、実サーバーなら 413 で拒まれる長い本文を保存して 200 を返す
  確かめ方: `fake-pelway-server.test.ts` の「POST の本文は 64 KiB まで。超えたらヘッダーと本文の検査より先に 413 で拒み、保存しない」
- 失敗の筋: `thread_root` を保存せず、再投稿の一致判定を本文だけで行うため、実サーバーなら 409 の再投稿を 200 で既存として返す
  確かめ方: `fake-pelway-server.test.ts` の「thread_root を保存し、同じ投稿者・ID の再投稿は内容がすべて同じときだけ既存を返す」
- 失敗の筋: エラーの JSON の形とステータス（405・404・413・空配列）が実サーバーと違い、通信層がエラーコードや空一覧の処理を誤って検証する
  確かめ方: `fake-pelway-server.test.ts` の「無いチャンネルは 404、無い workspace のチャンネル一覧は 200 の空配列、経路に無いメソッドは 405」と、各試験が `{"code": "..."}` の本文を照合すること
- 失敗の筋: 試験の補助関数が成功応答の本文だけを見ていて、偽サーバーが 200 でないステータスを返しても気付かない
  確かめ方: `fake-pelway-server.test.ts` の補助関数 `seqs()`（ページ取得）と `posted()`（初回投稿と同一内容の再送）がステータス 200 を照合すること

## 実装者メモ（round 5 / PR-2a2）

対象 head: a89d04510fc3caf4442b9e16193a1d8f6ede7656

1. 詰まった箇所: 手順 4: `scripts/red-check` の一時 worktree には `client/node_modules` が無く、`client/bunfig.toml` の preload が読めないため、`cd client && bun test` では試験が 1 件も走らない。リポジトリの最上位から `bun test client/test/fake-pelway-server.test.ts` を走らせた（preload が付かない）。手順 9: round 4 のレビューにはセキュリティ領域（入力の上限）の must-fix があり、止まるところ hatai の決定（PR #1205 のコメント 7863330233）で round 5 の修正に進んだ
2. 曖昧だった文: 「nit は、`pelway-review` のレビューの nit のうち行頭に `[文書のずれ]` の印があるものだけを一緒に直し、ほかの nit は直さない」（`.agents/skills/implement-issue/SKILL.md` 手順 9「Request changes のとき」）。Devin の nit（`actor=%FF` が 400、`actor=%E3%81%82` が 200 になる試験を足す）には印が無いので試験には足さなかった。2 つの応答は下の 3 の実サーバーとの差分で一致を確かめた
3. 仮定と解釈: 「偽サーバーが実サーバーと食い違う」という種類の must-fix は PR-2a の round 1 に続いて 2 回目なので、指摘された入力だけを直さず、実サーバーに送る入力の全経路（actor・ページ引数・POST 本文・要求本文の上限）を実サーバーとの差分で比べてから直すことを決めた。差分は、同じ seed の保存部を持つ `pelway-http` の `serve_with_store` に 54 通り 323 要求を送り、状態コードと本文（`message_id`・`created_at` を除く）を偽サーバーと比べる一時的な道具（`target/opencode-logs/` に置いた。コミットしていない）で取った。修正前の head `adc47fe0` の偽サーバーは 49 要求で不一致、修正後は 0。actor の空白の集合は `@pelway/core` の `rust-whitespace.ts` と同じ字面を偽サーバーに置った（index から出ていないため）。413 の判定は `serve` の先頭に置いた（経路・メソッド・ヘッダーの検査より前で、メソッドを問わない）。実サーバーの `read_request` が `route` より先に Content-Length を見るのと同じ位置だから（選ばなかった解釈: POST のハンドラーの中でヘッダー検査の前に置く）。本文はワイヤに乗る形（渡された文字列を UTF-8 で符号化したもの）で扱うことにした。生の対にならないサロゲートは fetch が U+FFFD に置き換えて送る（Bun 1.4.5 の `fetch` で本文のバイト列が `ef bf bd` になることを確かめた。Electron では確かめていない）ので、偽サーバーも同じに置き換えてから検査する。`hasDuplicateKey` はランダムに生成した JSON 40,000 件（同じオブジェクト内の重複を含む 9,400 件）で生成器の期待と一致した（同じく一時的な道具）
4. 足りなかった情報・検証手段: 偽サーバーと実サーバーの応答を機械的に比べる道具がリポジトリに無い。round 4 の must-fix のうち偽サーバーの応答に関する 4 件（actor・ページ引数・POST 本文の解析・64 KiB 上限）は、その道具があれば round 1 の時点で不一致として現れた
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 4 の詳細」に、`client/` の試験を `scripts/red-check` に掛けるときはリポジトリの最上位から `bun test <ファイル>` を走らせることを書く。`crates/pelway-http/tests/channels.rs` に、契約の境界値（U+0085 と BOM の actor、`+` 付きの u64、重複フィールド、対にならないサロゲート、64 KiB）の応答を固定する試験を足す

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 6 / PR-2a2）

対象 head: e8d9d35973a23b5014b2e13e5b38ca19a56828e5

1. 詰まった箇所: 手順 9「修正依頼」: round 5 の修正を push したあと、PR が main と衝突して `mergeable` が `CONFLICTING` になった。濱田さんの承認（2026-12-19 15:23 JST）を開発リードが 19:0x JST に「衝突の解消」として伝えたので、main（`778b10b8f`。#1278・#1179・#1128 のマージ後）を merge で取り込んだ。競合は `client/README.md` の構成の表の 1 か所で、main が `packages/core/` 行に「・入力キー判定」を足し（#1179 のコミット `0d39adf19`。`client/packages/core/src/input.ts` の追加に伴う）、この PR は `test/` 行に偽サーバーを足している。main の表に `test/` 行の変更だけを重ねて両側を残し、`bun fmt` で列幅を整えた。落とした側は無い。push のあと PR は `MERGEABLE` に戻り、head `e8d9d3597` に `pull_request` の workflow の run が作られた（`verify` は run 50475498001。このメモを書いた時点で実行中）。取り込んだあとに main が `58bad52a0`（#866。worklog のみ）へ 1 つ進んだが、この PR と重なるファイルは無く、`git merge-tree` での試しの merge に競合は無い
2. 曖昧だった文: 「client/README.md 以外にも競合が出たら、解消せずに現状を報告して止まる。」（開発リードの指示 2026-12-19 19:0x JST）。merge を止めたのは `client/README.md` の 1 件だけで、ほかの 20 ファイルは自動でマージされたので、「競合」は自動で解消できなかったファイルだけと解釈して進めた
3. 仮定と解釈: 表の列幅の違いは `bun fmt` の整形で内容では無いと解釈し、解消結果を word 単位の差分で確かめた（main との差は `test/` 行の「と、偽の Pelway サーバー（`fake-pelway-server.ts`）」だけで、前の head との差は `packages/core/` 行の「・入力キー判定」だけ）。マージコミットの未署名は admin マージ前提で許容されている（濱田さんの 2026-12-18 22:41 JST の決定）ため、履歴は書き換えていない。偽サーバーとその試験は変えていない
4. 足りなかった情報・検証手段: 衝突しているあいだは GitHub の `pull_request` の workflow が走らなかった（`a89d0451` と `3986692b` には run が 1 件も無く、helper `required-checks` は pending の 2 を返した。解消して push したら run が作られた）ことに、push のあとまで気付かなかった。push の前に `mergeable` を見れば分かった
5. 改善案: `client/README.md` の構成の表は `bun fmt` が列幅を整えるため、行を 1 つ変えるだけでも表全体が競合する（round 4 にも書いた。この PR で 4 回目）。表を箇条書きに分けるか、表の更新をまとめて行う。`.agents/skills/implement-issue/SKILL.md` の手順 6 の push の前に、`mergeable` が `MERGEABLE` であることを確かめる段を足す

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 失敗の筋の見直し（round 7、PR-2a2）

- 失敗の筋: POST の 64 KiB 上限の判定が、本文のワイヤへの変換・JSON の解析・要求履歴への保持より後にある。実サーバーは本文を読む前に拒むのに、偽サーバーは上限を超えた本文を解析して履歴に残す
  確かめ方: `client/test/fake-pelway-server.test.ts` の「POST の本文は 64 KiB まで。超えたら本文を解析も保持もせずに 413 を返し、保存しない」（`JSON.parse` が上限超過の本文で呼ばれないこと、要求履歴に残らないこと）
- 失敗の筋: 投稿本文の重複キーの走査が、型違いになる入れ子を深さの制限なく再帰的に辿る。64 KiB 以内でも深い入れ子でコールスタックを使い切り、`fetch` が例外で拒否される（実サーバーは 400 の JSON）
  確かめ方: `fake-pelway-server.test.ts` の「POST の本文の値が入れ子（オブジェクトや配列）なら 400 で保存しない。64 KiB までの深い入れ子でも fetch は例外にならない」

## 失敗の筋（round 7 の最終、PR-2a2）

round 5 の最終から変わった 2 件だけを書く。ほかの筋は「失敗の筋（round 5 の最終、PR-2a2）」と同じ。
- 失敗の筋: POST の本文の 64 KiB 上限の判定が本文の処理より後ろにあり、実サーバーなら読まずに 413 で拒まれる長い本文を解析して要求履歴に保持する
  確かめ方: `fake-pelway-server.test.ts` の「POST の本文は 64 KiB まで。超えたら本文を解析も保持もせずに 413 を返し、保存しない」
- 失敗の筋: 偽のサーバーが投稿本文の入れ子を再帰的に走査し、深い入れ子でコールスタックを使い切って `fetch` を例外にする。実サーバーは型違いの 400 を返す
  確かめ方: `fake-pelway-server.test.ts` の「POST の本文の値が入れ子（オブジェクトや配列）なら 400 で保存しない。64 KiB までの深い入れ子でも fetch は例外にならない」

## 実装者メモ（round 7 / PR-2a2）

対象 head: 2dead9ace953e1e4f84a06efff239ad445f0820c

1. 詰まった箇所: 手順 9「Request changes のとき」: round 5 のレビュー（head `c5374731` に付いた Codex のレビュー 6423225538 と Devin のレビュー 6423049311）にはセキュリティ領域（入力の上限・リソース枯渇）の must-fix があり、止まるところ hatai の決定（PR #1205 のコメント 7867047311）で round 6 の修正に進んだ。手順 6: `mise run verify` が 2 回止まった。1 回目は `client:type-ratchet`（`scanPostBody` の `[0].length` が undefined になり得る TS2532。`?? 0` を戻した）。2 回目は `deny-check` が RustSec の advisory DB を取得できなかったこと（github.com の 443 番ポートへの接続失敗。差分には触れていない部分）。3 回目に通った。pr-size の上限まで残り 66 行（+734 / -13 に対する上限 800）しか無かったので、作業ログの「失敗の筋（round 7 の最終）」は変わった 2 件だけを書いた
2. 曖昧だった文: 「上限超過時は本文を解析・保持せずに 413 を返すようにし、その経路も試験で確かめてください。」（Codex のレビュー 6423225538 の must-fix）。バイト長を数えるまで上限を超えたかは分からないので、バイト列を作らず超えた時点で打ち切る長さの計算だけを先に行い、ワイヤへの変換・`JSON.parse`・要求履歴への保持はその後に行わない、と解釈した（選ばなかった解釈: `TextEncoder` で一度バイト列にしてから長さを見る）
3. 仮定と解釈: 「入力の上限」の must-fix は round 4 に続いて 2 回目なので、本文を扱う経路（ワイヤへの変換・解析・保持・経路の処理）のすべてで上限の判定が先に来ることを決めて直した。判定は `fetch` の先頭の 1 か所だけで、上限を超えた要求は応答差し替え（`responder`）にも渡さず要求履歴にも残さない。重複キーの走査は再帰をやめ、契約の `PostMessageRequest` と同じ形（先頭のオブジェクトの直下の値が文字列か null）だけを見て、値が入れ子なら 400 にした。実サーバー（`pelway-http` の `serve_with_store`）との差分（一時的な道具で、コミットしていない）は 340 要求のうち 338 要求が一致した。深い入れ子は修正前の偽サーバーでは `fetch` が `RangeError` で拒否され（3 要求）、実サーバーは 400 だった。残る 2 要求は、実サーバーがフィールド順の配列 `["c-1","本文",null]` を 200 で受け付けるのに対して偽サーバーは 400 にする点（serde_json が構造体を配列からも読むため）。契約の型はオブジェクトで通信層は配列を送らないことと、受け付けるようにすると pr-size の上限を超えることから、偽サーバーには入れていない
4. 足りなかった情報・検証手段: 前の round の差分には配列形式の投稿本文が無かったので、実サーバーが受け付けることにこの round の途中まで気付かなかった。`scanPostBody` はランダムに生成した JSON 60,000 件（重複 17,569 件・入れ子 22,731 件）で、`utf8LengthExceeds` はランダムな文字列と上限の組 160,000 通りで、期待と一致した（同じく一時的な道具）
5. 改善案: `crates/pelway-contract` の `PostMessageRequest` が配列形式（フィールド順の 3 要素）も受け付けることが意図したものかを確認する（意図でなければ実サーバーの側で拒む。意図なら偽サーバーも同じに受け付ける）。`docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」に、`deny-check` の advisory DB の取得失敗は再実行で通るか確かめるだけでよいことを書く

使ったスキル: implement-issue、write-pull-request、ja-text-communication

## PR-2b（通信層 `LiveSession`）

分割計画の PR-2b の受け入れ条件（b-1〜b-5）を引き継ぎ、今の main の上で書き直した。T3 側の手元にあったコミットは push されていなかったので使っていない。

Slint 版の `live.rs` と変えたところ:

- 投稿の宛先と名義は、`client_msg_id` ごとの表ではなく `PendingPost` の値に固定する。表が長時間の稼働で増え続ける繰越 nit は、これで無くなる。
- `channel_id` は path の成分としてエンコードする（繰越 nit のもう 1 件）。
- 途中で中断した取得を続きから再開する仕組みと、応答の大きさに応じて件数を減らす仕組みは移していない。デモの履歴の量では要らないため。
- 4xx で断られた投稿は切断と扱わない。Slint 版は「つながっていません」にしていたが、サーバーは応えているため。

確かめ方は `client/packages/core/src/live.test.ts`。

## PR-2c（画面結線）

分割計画の PR-2c の受け入れ条件（c-1〜c-8）は `client/apps/desktop/src/renderer/App.test.tsx` で確かめる。

- 失敗した投稿と同じ本文・宛先・名義で押し直したときは、同じ `client_msg_id` で送る。表示ユーザーを替えたあとは、新しい名義の別の投稿になる。
- 土台の確認用だった `FoundationGreeting`・`Greeting` は、チャンネルの画面に替わったので消した。
- 画面は素のまま（`packages/ui` の `components.css` も読み込んでいない）。見た目は #820 で作る。
- 実サーバーでの確認は、Xvfb 上の Electron（本番ビルドと開発版）を Playwright で動かし、`pelway-demo-server` につないで行った。起動時の表示、投稿、表示ユーザーの切り替え、別のクライアントからの投稿の反映、サーバー停止での「つながっていません」、再起動での復帰が通った。
