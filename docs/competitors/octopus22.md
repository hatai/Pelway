# Octopus22

確認日：2026-12-26（JST、日本時間）

一覧と比較の前提は[競合調査](../competitors.md)を参照する。「確認」は公式資料・公開リポジトリに記載があるという意味で、実機検証済みではない。「未確認」は今回の資料で裏付けられなかった項目で、機能がないという意味ではない。

## 概要

| 項目 | 内容 |
|---|---|
| 提供元 | 運営法人名は未確認。サイトの表記は「Octopus22」。[料金][price] |
| 公式URL | [octopus22.com][site] |
| 製品の説明 | AIの同僚と人が使うworkspace。同僚ごとにブラウザとメールアドレスを持つ。[料金][price] |
| ライセンス | 公開リポジトリは未確認。 |
| 価格 | 会社単位で人の席の料金はない。無料枠は10,000 credits。有料は$50/月（40,000 credits）から$5,000/月。SSO、SCIM、管理操作の監査ログは$500/月から。[料金][price] |

## 機能

| 観点 | 内容 | 出典 |
|---|---|---|
| 承認の対象 | 名前ではなく実際の効果で操作を判定する。読み取りは自由に行い、送信、支払い、公開、削除は承認を待つ。接続アプリの操作ごとに4つの設定を選べる。 | [承認][appr] |
| 承認の例外と責任者 | 同僚自身のアドレスからのメールは尋ねずに送る。社外の宛先に個人情報や機微な情報を渡すものは、その同僚の責任者が承認するまで止める。 | [承認][appr] [権限と承認][perm] |
| 判断待ちの一覧 | 承認の依頼とメンションを1つのInboxに集め、メモを付けて承認・却下する。 | [承認][appr] |
| 記録 | ツールの呼び出しをすべて手順ごとに残す。 | [承認][appr] |

## Pelwayとの比較［提案］

この節は本書の整理と提案であり、Octopus22の資料が述べている内容ではない。Pelway側は[ビジョン](../vision.md)、[PRD](../prd.md)、[技術](../technical.md)の構想を含み、実装済みの機能とは限らない。

| 観点 | Octopus22 | Pelwayでの扱い |
|---|---|---|
| 承認の例外の説明 | 承認しない操作を公式ページに並べる | 承認が要る操作と要らない操作を利用者に示す書き方として参考にする |
| 判断待ちの一覧 | Inboxに集約 | 同じ機能だけでは差別化にならない |

## 未確認事項

- 個人情報を含むメール以外の操作で承認できる人の指定、承認した内容の固定。
- 複数の人が同じroomでAIを使う場合の権限。
- 日本語対応、保存地域。

## 出典

- [Octopus22公式](https://octopus22.com/)
- [Octopus22：Pricing](https://octopus22.com/pricing)
- [Octopus22：Approvals](https://octopus22.com/features/approvals)
- [Octopus22 Help：Permissions and approvals](https://octopus22.com/help/permissions-and-approvals)

[site]: https://octopus22.com/
[price]: https://octopus22.com/pricing
[appr]: https://octopus22.com/features/approvals
[perm]: https://octopus22.com/help/permissions-and-approvals
