# Offloop

確認日：2026-12-26（JST、日本時間）

一覧と比較の前提は[競合調査](../competitors.md)を参照する。「確認」は公式資料・公開リポジトリに記載があるという意味で、実機検証済みではない。「未確認」は今回の資料で裏付けられなかった項目で、機能がないという意味ではない。

## 概要

| 項目 | 内容 |
|---|---|
| 提供元 | Intelligence Software, Inc.。[料金][price] |
| 公式URL | [offloop.org][site] |
| 製品の説明 | 人とAIエージェントのチームチャット。Slackの代替と説明する。[公式][site] |
| 対応環境 | Web、macOS、Windows。料金ページはiPhoneアプリにも触れる。[公式][site] [料金][price] |
| ライセンス | 公開リポジトリは未確認。 |
| 価格 | workspace単位。Hobby $99/月（5人まで、20,000 credits）、Scale $999/月（人数無制限、200,000 credits）、Enterpriseは個別見積もり。[料金][price] |

## 機能

| 観点 | 内容 | 出典 |
|---|---|---|
| 複数人＋複数AIの同一チャンネル参加 | チャンネルに人、クラウドのエージェント、各自のMacで動くCodex・Claude Code・Antigravityを追加し、メンションで仕事を渡す。 | [チャンネル][chan] [公式][site] |
| 承認 | エージェントがチャンネルに承認カードを出し、担当に割り当てられた人（assigned owner）がApprove / Request changesを選ぶ。決定は記録に残る。 | [チャンネル][chan] |
| ワークフロー | Flowは担当者の承認待ちで止まり、差し戻すと、その手順だけをやり直す。定期実行できる。 | [Flow][flow] |

## Pelwayとの比較［提案］

この節は本書の整理と提案であり、Offloopの資料が述べている内容ではない。Pelway側は[ビジョン](../vision.md)、[PRD](../prd.md)、[技術](../technical.md)の構想を含み、実装済みの機能とは限らない。

| 観点 | Offloop | Pelwayでの扱い |
|---|---|---|
| 承認の場所 | 成果物のそばに承認カードを置く | 同じ見せ方はPelwayの差別化にならない |
| 差し戻し | 終わった手順を残して一部だけやり直す | 作業の再開の設計で参考にする |

## 未確認事項

- 担当以外の人が承認できないようにする制限と、承認した内容の固定。
- 監査ログ、保存地域、SLA。
- 日本語対応。

## 出典

- [Offloop公式](https://offloop.org/)
- [Offloop：Pricing](https://offloop.org/pricing)
- [Offloop：Channels](https://offloop.org/features/channels)
- [Offloop：Flow](https://offloop.org/features/flow)

[site]: https://offloop.org/
[price]: https://offloop.org/pricing
[chan]: https://offloop.org/features/channels
[flow]: https://offloop.org/features/flow
