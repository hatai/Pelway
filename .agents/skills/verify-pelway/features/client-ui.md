# クライアント画面からの操作

状態: 動く。Electron の開発版からデモサーバーにつなぎ、#案件B の会話の表示・投稿・メンション候補からの入力・表示ユーザーの切り替え・判断待ちカードの決定・メールの承認カードの操作・担当の変更ができる。道筋の全体は、`mise run client:e2e` が偽のサーバーで通す。

## Sub-features

- チャンネルの表示と投稿（作成欄・タイムライン）: できる
- 判断待ちカードでの A/B の選択: できる
- メール下書きの確認と、直す・承認・疑似送信: できる（`approval-flow.md`）
- 担当の変更と引き継ぎ欄: できる（送信を始めた承認カードのすぐ下に出る。`ai-bot-handoff.md`）

## How to get to it (user POV)

利用者はデスクトップのクライアントで #案件B を開き、ハルにメンションし、判断待ちカードで案を選び、承認カードの「送る」を押し、引き継ぎ欄で担当を変える。人の役割は、左の列で表示ユーザーを切り替えて代わる。窓が狭いと左右の列はたたまれ、上の「サイドバー」「情報」のボタンで重ねて出す。

## Driving it with verify-run

`verify-run` からは呼ばず、run の合否にも入れない。台本の全体（`client/apps/desktop/e2e/demo-script.e2e.ts`）と、会話の表示・投稿・メンション・自動更新・切断は `mise run client:e2e` が、ビルドしたアプリと偽のサーバーで確かめる（`docs/client-ui-testing.md` の 5 節）。

本物のデモサーバーとつないだ動きと見た目は、開発版を動かして確かめる。画面の無い Linux では、2 行目の `mise` の前に `xvfb-run -a -s '-screen 0 2400x1700x24'` を付ける。root で動く環境（クラウドのセッションなど）では `NO_SANDBOX=1` も要る。無いと Electron が起動の直後に終わる。

```bash
mise run client:bootstrap
PELWAY_CLIENT_DEBUG=1 PELWAY_UI_LOCALE=ja mise run client:dev
```

確認は 2 回の起動に分ける。1 回の中で先にサーバーを止めると、終了のときにサーバーも一緒に止まることを確かめられない。どちらの起動でも、操作の前に、端末に出る `pelway-demo-server ready` の行が `llm=script store=memory mail=simulated` であることを確かめる。違えば、本物の接続先につながっているので、操作せずに `mise run client:stop` で終える。

**1 回目（表示と操作、切断）。** 確かめるのは、Electron の窓に #案件B の会話が出ること、左上の「デモ・模擬応答」の印が「今日」に切り替えても出ていること、投稿が一覧に足されること、日本語入力の変換を確定する Enter では送られないこと、`@` で参加者の候補が出ること、右の情報パネルに参加者が人と AI Bot に分かれて出ること、発言の下のボタンでスレッドを開いて返信すると、会話には並ばず件数が増えること。最後に、この起動の `pelway-demo-server` のプロセスだけを `kill` で止め、「つながっていません」と出て会話は残ることを見てから、窓を閉じるか `mise run client:stop` で `client:dev` を終える。復帰したときのトーストは `client/apps/desktop/src/renderer/App.test.tsx` が確かめる。英語での見え方は `client/README.md` の言語ごとの表示確認で確かめる。窓が見えない環境では、`client/README.md` の「動いている開発版を外から読む・撮る・操作する」のコマンドで、画面の文言の取得・撮影・クリック・入力をする。このコマンドでは日本語入力の変換を再現できないので、変換を確定する Enter は未検証と報告する。

**2 回目（終了）。** もう一度起動し、会話が出て「つながっていません」が出ていないことと、`pelway-demo-server` のプロセスが動いていることを `ps` で見る。そのまま、起動した端末で Ctrl+C を押すか `mise run client:stop` で終え、そのプロセスが残っていないことを `ps` で見る。

## Gotchas

- `mise run client:dev` はローカルの Pelway サーバーも一緒に起動する。`pelway-demo-server` を先に手で起動しておくと、同じポートを取り合って `client:dev` が失敗する。
- 上の確認ができても、D1 台本を合格にしない。E2E のサーバーは偽物で、ハルの返事も試験が足している。合否は、人が Windows の実機で台本を通して決める（`docs/testing/windows-client-dev.md` の「台本を通す」）。
- `PELWAY_SERVER_URL` の形が正しくないと、「つながっていません」の下に理由と参照番号が出る。main が返す種類・キー・参照番号は `client/apps/desktop/src/main/server-config.test.ts` が、それを訳した表示は `client/apps/desktop/src/renderer/App.test.tsx` が確かめる。
- `pelway-demo-server` は標準入力の EOF で終わる。スクリプトから起動するときは標準入力を開いたままにする（閉じると、起動の行を出した直後に終わり、画面は「つながっていません」になる）。
- Linux/WSL の `verify-run` は GUI の起動を自動確認しない。CDP での起動確認は調査済みだが、駆動方式は未採用である。Windows の実機での起動と確認項目は `docs/testing/windows-client-dev.md` にある。
- 起動の期待値は `client/packages/ui/src/features/conversation/ChannelView.tsx` の表示に合わせている。画面の文言を変える変更では、この手順の期待値も同じ PR で直す。
- 開発版を強制終了すると、次の起動で「前回、Pelway が正しく終了しませんでした。」で始まる知らせが出る。不具合ではないので、「閉じる」で消して続ける。画面が出る前に終わる起動が続くと、画面の代わりに復旧の窓が出る（`client/apps/desktop/src/main/start-attempts.ts`）。
