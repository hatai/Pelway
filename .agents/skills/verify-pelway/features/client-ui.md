# クライアント画面からの操作

状態: 失敗（依存機能が未完成）。Electron の開発版からデモサーバーにつなぎ、#案件B の会話の表示・投稿・メンション候補からの入力・表示ユーザーの切り替え・メールの承認カードの操作はできるが、利用者の道筋の残り（判断待ちカードで案を選ぶ操作）はまだ通せない。会話の部分の Electron E2E は `mise run client:e2e` にあり、残りは #762 で足す。

## Sub-features

- チャンネルの表示と投稿（作成欄・タイムライン）: できる
- 判断待ちカードでの A/B の選択: 失敗（画面が未完成）
- メール下書きの確認と、直す・承認・疑似送信: カードが出た後はできる（決定までは HTTP で進める。`approval-flow.md`）

## How to get to it (user POV)

利用者はデスクトップのクライアントで #案件B を開き、ハルにメンションし、判断待ちカードで案を選ぶ。現時点ではこの道筋は失敗であり、#案件B の会話の表示・投稿・メンションと、決定を HTTP で進めた後の承認カードの操作を別途確かめられる。

## Driving it with verify-run

`verify-run` からは呼ばない。run の合否にも入れない。CDP での起動・入力・DOM 観測・スクリーンショット取得が技術的に可能なことは `docs/research/verify-pelway-driving.md` に記録したが、駆動方式は未決定で、`verify-run` には組み込んでいない。GUI を出せるデスクトップ環境で、人が次を確かめる補助手順だけを置く。

```bash
mise run client:bootstrap
PELWAY_UI_LOCALE=ja mise run client:dev
```

確かめるのは、Electron の窓に #案件B の会話が出ること、投稿が一覧に足されること、日本語入力の変換を確定する Enter では送られないこと、`@` で参加者の候補が出ること、`pelway-demo-server` のプロセスだけを `kill` で止めると「つながっていません」と出て、会話は残ること。復帰したときのトーストは `client/apps/desktop/src/renderer/App.test.tsx` が確かめる。英語での見え方は `client/README.md` の言語ごとの表示確認で確かめる。確認したら、`PELWAY_UI_LOCALE=ja mise run client:dev` を実行した端末で Ctrl+C を押して終え、`pelway-demo-server` のプロセスが残っていないことを `ps` で見る。この手順は観察手順であり、証拠ファイルの形式やスクリーンショットの必須ルールは設けない。正式な E2E の証拠は #762 の自動化で作る。画面の文言の取得・撮影・クリック・入力は、`client/README.md` の「動いている開発版を外から読む・撮る・操作する」のコマンドでもできる。

## Gotchas

- `mise run client:dev` はローカルの Pelway サーバーも一緒に起動する。`pelway-demo-server` を先に手で起動しておくと、同じポートを取り合って `client:dev` が失敗する。
- 上の確認ができても、D1 台本を合格にしない。利用者の道筋全体は、#821・#762 が済むまで失敗のままにする。
- `PELWAY_SERVER_URL` の形が正しくないと、「つながっていません」の下に理由と参照番号が出る。main が返す種類・キー・参照番号は `client/apps/desktop/src/main/server-config.test.ts` が、それを訳した表示は `client/apps/desktop/src/renderer/App.test.tsx` が確かめる。
- `pelway-demo-server` は標準入力の EOF で終わる。スクリプトから起動するときは標準入力を開いたままにする（閉じると、起動の行を出した直後に終わり、画面は「つながっていません」になる）。
- Linux/WSL の `verify-run` は GUI の起動を自動確認しない。CDP での起動確認は調査済みだが、駆動方式は未採用である。Windows の実機での起動と確認項目は `docs/testing/windows-client-dev.md` にある。
- 起動の期待値は `client/packages/ui/src/features/conversation/ChannelView.tsx` の表示に合わせている。画面の文言を変える変更では、この手順の期待値も同じ PR で直す。
