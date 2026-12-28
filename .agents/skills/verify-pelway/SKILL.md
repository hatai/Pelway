---
name: verify-pelway
description: "Internal role instructions. Do not invoke automatically. Use only when the exact skill name verify-pelway appears in the prompt."
---

# Pelway を検証する

変更が利用者の使い方で動くことを、実際に動かして確かめ、証拠を添えて報告する。サーバー、データベース、画面、見た目のどれを変えたときも、ここから確かめ方を選ぶ。

役割別スキルなので、プロンプトで名前を指されたときと、進行中の手順（skill `claude-code-projects` など）が参照したときに使う。名前を指されたら `.agents/skills/verify-pelway/SKILL.md` を読んで適用する。Skill ツールで起動できないときも同じ。

レビュー担当（review-pr）はこのスキルを使わない。PR のコードを実行しない決まりを優先する。

## 1. 確かめることを決める

1. `mise run verify:plan` で、差分に対して `mise run verify` が回す検査を見る。
2. 変えた振る舞いを、利用者の操作と、その後に見える結果の組で書き出す。Issue があれば受け入れ条件から取る。
3. `features/README.md` の表で、触れた領域のファイルを開く。利用者の道筋、今どこまで動くか、誤って合格に見える点（`Gotchas`）がある。
4. 次の表から、2 の組をすべて確かめられる方法を選ぶ。複数の行に当たれば全部行う。

| 変えたもの | 確かめ方 | 詳細 |
|---|---|---|
| 何でも | `mise run verify` | 整形・型・単体の試験。利用者の道筋を通した証拠にはならない |
| メンションから決定、下書きの承認カードができるまでの流れ | `verify-run --feature <decision か mail-draft>` | `references/verify-run.md` |
| ほかのサーバーの振る舞い（カードの改訂・承認・送信、引き継ぎ、監査など） | 触れた領域の `features/*.md` にある crate の試験 | `verify-run` はこの経路を呼ばないので、PASS でも証拠にならない |
| PostgreSQL に触れるコード・マイグレーション | `mise run test:db` | `mise run verify` は接続先が無いと DB の試験を飛ばし、合格と表示する |
| 画面の操作・表示、画面とサーバーの通信 | `mise run client:e2e -- --target electron,chromium` | `docs/client-ui-testing.md` の 5 節。試験の無い操作を変えたら、試験を足す |
| 見た目、文言、翻訳 | `mise run client:vrt` で変わった部品を見つけ、開発版を動かし、画面を撮って自分で見る | `client/README.md` の「動いている開発版を外から読む・撮る・操作する」と、言語ごとの表示確認、「部品の画像の比較（VRT）」 |
| 画面とサーバーの両方、CORS、契約の型 | 開発版を動かし、変えた操作を本物のデモサーバーに通す | `features/client-ui.md`。`client:e2e` のサーバーは偽物なので、両者の食い違いは見つからない |

どの行でも確かめられない組は、4 の「未検証」に書く。

## 2. 動かす

- 直す前の版か、変更を一時的に壊した版で、選んだ確かめ方が失敗することを見る。壊しても通るなら、その確かめ方は変更を見ていない。
- 落ちたら原因を直し、落ちた分だけをやり直す。待ち時間を延ばす、段を飛ばす、期待値を今の出力に合わせる、で通さない。
- AI とメールは台本と疑似送信だけを使い、外へ送らず、費用を出さない。秘密の環境変数がある環境や `fnox exec` の下で動かさない。`client:dev` のサーバーは環境変数しだいで本物の AI・メール・データベースにつながり、データベースには起動の行を出す前に書き込む。起動の前に、そのための環境変数（`crates/pelway-http/src/bin/pelway-demo-server.rs` の冒頭）が無いことを確かめる。操作の前にも、起動の行が `llm=script store=memory mail=simulated` であることを確かめ、違えば、操作せずに `client:dev` を終える。
- データは合成のデモの seed だけを使う。
- ログと証拠に秘密を出さない。
- 自分が起動したプロセスだけを、記録した PID で止める。

## 3. 証拠を見る

操作が成功を返しただけで合格にしない。操作の後の状態を、別の読み取り（API の取り直し、画面の表示）で確かめる。撮った画像は開いて見る。

`verify-run` の証拠の置き場と読み方は `references/verify-run.md` の 4 章、E2E の失敗の記録は `docs/client-ui-testing.md` の 5 節にある。

## 4. 報告する

1 で書き出した組ごとに 1 行で、次のどれかを書く。

- **合格**: 動かしたコマンドと、見えた結果。
- **失敗**: 動かした結果、利用者の道筋が通らなかった。どこで止まったかを書く。
- **未検証**: 動かせなかった、または確かめる方法が無い。理由を書き、合格に数えない（`references/skip-reporting.md`）。

確かめた commit の SHA も書く。公開の場所に貼るときは、絶対パスと利用者名を伏せる。

振る舞いが変わったら、`features/` の該当のファイルを同じ PR で直す。

## スキルを広げるとき

新しい駆動の道具や証拠の形を足すときは、`references/command-surface.md`（段ごとの責務）と `references/evidence-format.md` を先に読む。
