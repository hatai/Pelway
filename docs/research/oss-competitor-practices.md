# 公開ソースの競合から取り入れる設計と開発の進め方

ソースを公開している競合 8 つを読み、Pelway に取り入れる候補を選んだ調査。機能の比較は[競合調査](../competitors.md)にある。公式の文書とソースを読んだだけで、製品は動かしていない。

## 結論

| 取り入れるもの | 参考にした製品 | Pelway に足りないこと | Issue |
|---|---|---|---|
| 危ない既定値の呼び出しを lint で禁じ、禁止が効いていることも検査する | Buzz | `clippy.toml` が無い。LLM のゲートウェイはリダイレクトの扱いを決めていない | #1565 |
| 移行のロック待ちに上限を置き、移行の中で行を書き換えない | Buzz | `crates/pelway-db/MIGRATIONS.md` にどちらの決まりも無い | #1566 |
| 脆弱性を非公開の fork で直す | Rerun | 見つけて止まるところまでしか手順が無い | #1567 |
| 続けて出た承認の実行順と、先の依頼が却下されたときの扱い | agentes.chat | 承認の決まりが 1 枚のカードの中で閉じている | #1568 |
| 不在のときの、期限付きの代理承認 | agentes.chat | ADR 0002 では依頼者が 1 枚ずつ承認者を変える。コードでは、今の承認者しか移せない | #1569 |
| 発言がどの経路で来たかの記録 | agentes.chat | 発言から分かるのは送り主の種類（人、Bot、外部の agent とツール）までで、来た経路は残らない | #1570 |
| 承認カードを、決めるのに要る順で読ませる | agentes.chat | 画面の Issue が並び順を決めていない | #1571 |

## 読んだソースとライセンス

| 製品 | 読んだ版 | ライセンス | 扱い |
|---|---|---|---|
| [agentes.chat][agentes] | `09017d9` | AGPL-3.0 | 考え方だけを使う |
| [CircleChat][circle] | `f371732` | AGPL-3.0 | 考え方だけを使う |
| [Rerun][rerun] | `72ba5fe` | AGPL-3.0（`ee` は別） | 考え方だけを使う |
| [openbot][openbot] | `c1a100e` | PolyForm Noncommercial 1.0.0（OSS ではない） | 考え方だけを使う |
| [Buzz][buzz] | `82f5941` | Apache-2.0 | 考え方を使い、コードは新しく書く |
| [GoodStrata][good] | `82f28c6` | Apache-2.0 | 同上 |
| [Rakazo][rakazo] | `ed5775f` | Apache-2.0 | 同上 |
| [CopilotKit の OpenBot][copilot] | `cfe2bdb` | MIT | 同上 |

## 根拠

### Buzz：lint と移行

- [`clippy.toml`][bzclippy] は、`reqwest` のクライアントを直接作ること、`unbounded_channel`、`dbg!`・`todo!`・`unimplemented!` などを禁じ、理由に代わりの書き方を書く。例外は `#[expect]` で書き、不要になるとビルドが落ちる。
- Clippy は、解決できないパスの禁止を警告だけで無視する。[確認用のコード][bzwitness]は、禁止した呼び出しを `#[expect]` 付きで 1 つずつ置き、禁止が効かなければ落ちる。
- [データベースの決まり][bzdb]は、移行の先頭に `SET LOCAL lock_timeout` を求める。移行に行の書き込みを入れず、固定の初期行だけを認める。[検査][bzlint]は SQL を文字として読み、データベースを使わない。

### Rerun：脆弱性の修正

- [`security-fix`][rrsec] は、GitHub の security advisory の一時的な非公開 fork で直す。作業中の worktree だけ、公開側への push 先を使えなくする。
- 非公開 fork では GitHub Actions が動かないので、検査を手元で行うと書いている。コミットの文の語を見る push 前の検査は補助で、語を避けた文は通ると書いている。

### agentes.chat：承認と発言の経路

- [ADR 0182][ag182]（文書の状態は Proposed）：決めるのは好きな順、実行は依頼の順。先の依頼が却下か期限切れになると、その前に承認された後の操作は実行しない。待つのは、開始時に知らされていた同じ会話の依頼だけに狭め、30 分を超えて放置された依頼は他を止めない。
- [ADR 0139][ag139]：代理は 1 人に 1 人で、常時か不在の間だけ。代理は自分の依頼を承認できず、別の人へ渡せない。危険な操作は別に許したときだけ。記録に、承認した人と代わられた人の両方を残す。
- [ADR 0250][ag250]：発言の経路はサーバーが付ける。記憶・決まり・定期実行・事前の承認の根拠になるのは、本人が画面で打った発言、本人が連携した外部チャットから打った転送ではない発言、管理の権限を持つ外部アプリや個人トークンからの発言。
- [ADR 0273][ag273]：承認は、操作と対象、場所、理由、書き込む本文、ボタンの順に読ませる。注意はカードの面ではなく詳細に置く。残り時間は数えて見せない。「本番」は本文の語ではなく、操作と環境の値で決める。

## 取り入れない、または今は起票しないもの

| 候補 | 理由 |
|---|---|
| 責任者に代わって AI が承認する（agentes.chat の ADR 0139 の後半） | AI の経路から承認に答えられないようにする #800 と反対の方向 |
| 確認用トークンによる二段の実行（[GoodStrata][goodconfirm]） | Pelway の承認は、内容の hash と版をサーバーに持つので、同じことが既にできる |
| チャンネルの機密区分と AI の閲覧資格（[Buzz の構想][bzifc]） | ADR 0003 が読者の範囲で止める。Buzz も未実装と書いている |
| 外部の文章から隠れた文字を除く処理（[agentes.chat の ADR 0117][ag117]） | Web やメールを読む機能がまだ無い。作るときに #182 の規則と合わせて見る |
| レビューで繰り返す欠陥の一覧を先に読ませる（[Buzz の AGENTS.md][bzagents]） | 分類表と週次の集計があり、機械で止められるものは #1090 が扱う |
| 重複した試験を削る手順（[Rakazo][rkprune]） | 試験の量が問題になったという記録が無い |
| 決まった指示で動く試験用のエージェント（[CircleChat][ccdev]） | `verify-pelway` の台本モードがある |
| 出荷済みのスキーマからの移行の試験、安全モードなど openbot の進め方 | #789、#790 などで起票済み |

[agentes]: https://github.com/agentes-chat/agentes-chat/tree/09017d9
[circle]: https://github.com/tashfeenahmed/circlechat/tree/f371732
[rerun]: https://github.com/rerun-build/rerun/tree/72ba5fe
[openbot]: https://github.com/openbot-hub/openbot/tree/c1a100e05edf9c019edd7257712c6c53170fee63
[buzz]: https://github.com/block/buzz/tree/82f5941
[good]: https://github.com/goodstrata/goodstrata/tree/82f28c6
[rakazo]: https://github.com/elie222/rakazo/tree/ed5775f
[copilot]: https://github.com/CopilotKit/OpenBot/tree/cfe2bdb
[bzclippy]: https://github.com/block/buzz/blob/82f5941/clippy.toml
[bzwitness]: https://github.com/block/buzz/blob/82f5941/crates/buzz-relay/src/clippy_ban_witness.rs
[bzdb]: https://github.com/block/buzz/blob/82f5941/docs/database.md
[bzlint]: https://github.com/block/buzz/blob/82f5941/crates/buzz-migration-lint/src/lib.rs
[bzifc]: https://github.com/block/buzz/blob/82f5941/VISION_INFORMATION_FLOW.md
[bzagents]: https://github.com/block/buzz/blob/82f5941/AGENTS.md
[rrsec]: https://github.com/rerun-build/rerun/blob/72ba5fe/.claude/skills/security-fix/SKILL.md
[ag117]: https://github.com/agentes-chat/agentes-chat/blob/09017d9/docs/adr/0117-injection-hardening.md
[ag139]: https://github.com/agentes-chat/agentes-chat/blob/09017d9/docs/adr/0139-delegated-approvals.md
[ag182]: https://github.com/agentes-chat/agentes-chat/blob/09017d9/docs/adr/0182-approvals-keep-their-order.md
[ag250]: https://github.com/agentes-chat/agentes-chat/blob/09017d9/docs/adr/0250-message-origin-and-whose-words-count.md
[ag273]: https://github.com/agentes-chat/agentes-chat/blob/09017d9/docs/adr/0273-requests-read-by-what-matters-to-decide.md
[goodconfirm]: https://github.com/goodstrata/goodstrata/blob/82f28c6/apps/api/src/mcp/confirm.ts
[rkprune]: https://github.com/elie222/rakazo/blob/ed5775f/.agents/skills/prune-tests/SKILL.md
[ccdev]: https://github.com/tashfeenahmed/circlechat/blob/f371732/docs/development.md
