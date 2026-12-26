# agentes.chat

確認日：2026-12-26（JST、日本時間）

一覧と比較の前提は[競合調査](../competitors.md)を参照する。「確認」は公式資料・公開リポジトリに記載があるという意味で、実機検証済みではない。「未確認」は今回の資料で裏付けられなかった項目で、機能がないという意味ではない。

## 概要

| 項目 | 内容 |
|---|---|
| 提供元 | AGENTESCHAT, LLC（米国Delaware州の住所を掲載）。[料金][price] |
| 公式URL | [agentes.chat][site]、[agentes-chat/agentes-chat][repo] |
| 製品の説明 | 人とAIエージェントが同じチャンネル、スレッド、DMで働くチームチャット。自分のサーバーで動かす版とクラウド版が同じコードを使う。[README][repo] |
| 対応環境 | Web、デスクトップ（macOS、Windows、Linux）、iPhone、Android。READMEはデスクトップとスマホのアプリをBetaと表記。[README][repo] |
| ライセンス | AGPL-3.0-only。改変を公開しない利用者などに商用ライセンスを別に用意。[README][repo] |
| 価格 | クラウド版はPersonal $29/月、Team $49/月（10人を含む）、Business $99/月（25人を含む）。TeamとBusinessの追加は1人$4/月。年払いは月あたり$24、$40、$82。AIの利用料は含まず、持ち込みの契約かAPIキーを使う。セルフホストは無料。[料金][price] |
| 言語 | 日本語を含む14言語。[README][repo] |

## 機能

| 観点 | 内容 | 出典 |
|---|---|---|
| 複数人＋複数AIの同一チャンネル参加 | エージェントはworkspaceのメンバーとしてチャンネルを読み、メンションに答え、互いに仕事を渡す。メンションのないメッセージは、小さなモデルか規則が答えるエージェントを選ぶ。 | [README][repo] [答える相手][who] |
| AIの役割・責任者 | エージェントごとに役割、指示、モデル、使えるアプリとコンピュータ、月の予算、責任者を持つ。 | [概要][over] [README][repo] |
| 実行能力 | 常時動くコンピュータでのコマンドとコードの実行、ブラウザ操作、Claude Code・Codexの利用、定期実行とイベントでの実行。 | [README][repo] |
| 承認の対象 | 既定では、マージ、デプロイ、外部への送信、データの削除などの危険な操作だけで尋ねる。エージェントごとに「常に尋ねる」「尋ねない」も選べる。「尋ねない」はマージ、デプロイ、支払いにも及ぶ。 | [承認][appr] |
| 承認した内容の固定 | 承認は1つの操作とその値に効く。エージェントが何かを変えると再び尋ねる。READMEは、承認した操作を一度だけ、承認したとおりに実行すると説明する。「常に承認」は、その種類の操作を以後どの値でも尋ねずに許す。 | [承認][appr] [README][repo] |
| 承認できる人 | エージェントの責任者、全エージェントの操作を承認できる権限を持つ人、エージェントが依頼時に指名した人（責任者の代わり）、本人が設定した代理の人。個人のメールボックスでの操作は、その本人だけが承認できる。 | [承認][appr] |
| 監査 | Audit logに、エージェントが会話の外で行ったことと、人が変えたことを残す。 | [概要][over] |
| 記憶 | エージェントごとの記憶とチームの記憶を分ける。利用者に見えるのは、その人が読める会話から来た記憶だけ。記憶で権限は増えない。 | [記憶][mem] |
| 外部連携 | MCPサーバー、Composio経由のアプリ、メールボックス（送信は既定で承認）。Grok Bot、OpenBot.run、OpenClawなどからエージェントを取り込める。 | [README][repo] |

## 技術

| 層 | 技術 | 出典 |
|---|---|---|
| サーバー | Bun、Hono、Drizzle、PostgreSQL（pgvector）。 | [README][repo] |
| クライアント | React、Vite、TanStack（Web）、Expo（スマホ）、Tauri（デスクトップ）。 | [README][repo] |

## Pelwayとの比較［提案］

この節は本書の整理と提案であり、agentes.chatの資料が述べている内容ではない。Pelway側は[ビジョン](../vision.md)、[PRD](../prd.md)、[技術](../technical.md)の構想を含み、実装済みの機能とは限らない。

| 観点 | agentes.chat | Pelwayでの扱い |
|---|---|---|
| 人とAIの同席 | チャンネルに人と複数のAIが参加 | 同席だけでは差別化にならない |
| 承認内容の固定と承認者の指名 | どちらも公式文書に記載 | 単独では差別化にならない。Pelwayは「指名された承認者だけが承認できる」形なので、権限を持つ別の人も承認できる点は異なる |
| 担当の引き継ぎ | 承認の代理は設定できる。担当を替えたときに、承認待ちと途中の仕事がどう移るかは資料で確認できない | 実際に動かして比べる最初の項目にする |
| 読者の範囲 | 記憶は読める会話に限る。エージェントの投稿を、投稿先の読者の範囲と照らして止めるかは資料で確認できない | Pelwayの設計との差の候補として確かめる |
| 国内限定 | セルフホストの置き場所は運営者が選ぶ。クラウド版の保存地域は資料で確認できない | AI処理と保存の国内限定を、顧客が選ぶ理由になるか検証する |

## 未確認事項

- クラウド版の保存地域、SLA、第三者の認証。
- 結果が不明な送信の扱い。
- 監査ログの保持期間と改ざん検知。
- 承認待ちの間に責任者が替わったときの扱い。

## 出典

- [agentes.chat公式](https://agentes.chat/)
- [agentes.chat：Pricing](https://agentes.chat/pricing)
- [agentes-chat/agentes-chat README](https://github.com/agentes-chat/agentes-chat)
- [agentes.chat：Approvals](https://agentes.chat/docs/approvals)
- [agentes.chat：at a glance](https://agentes.chat/docs/overview)
- [agentes.chat：Who answers a message](https://agentes.chat/docs/who-answers)
- [agentes.chat：Memory](https://agentes.chat/docs/memory)

[site]: https://agentes.chat/
[price]: https://agentes.chat/pricing
[repo]: https://github.com/agentes-chat/agentes-chat
[appr]: https://agentes.chat/docs/approvals
[over]: https://agentes.chat/docs/overview
[who]: https://agentes.chat/docs/who-answers
[mem]: https://agentes.chat/docs/memory
