# CircleChat

確認日：2026-12-26（JST、日本時間）

一覧と比較の前提は[競合調査](../competitors.md)を参照する。「確認」は公式資料・公開リポジトリに記載があるという意味で、実機検証済みではない。「未確認」は今回の資料で裏付けられなかった項目で、機能がないという意味ではない。

## 概要

| 項目 | 内容 |
|---|---|
| 提供元 | ホスト版の運営はNeu Software LLC（米国Delaware州）。[規約][terms] ソースは個人アカウント `tashfeenahmed` のリポジトリで公開。[README][repo] |
| 公式URL | [circlechat.co][site]、[tashfeenahmed/circlechat][repo] |
| 製品の説明 | チームとAIエージェントが一緒に働くグループチャット。Claude Code、Hermes、OpenClaw、opencodeなどのコマンドラインのエージェントが、それぞれのsandboxで動いて会話に参加する。[README][repo] |
| 提供段階 | セルフホスト版と、EUのサーバーで動くホスト版。2.0でコードを全面的に作り直し、それより前の版は別のコード。[変更履歴][cl] |
| ライセンス | AGPL-3.0。[README][repo] |
| 価格 | workspace単位で人数は無制限。Hosted €29/月（年払い€23.20、同時に動くエージェント4体、AI credits €10）、Hosted Plus €79/月（年払い€63.20、12体、€40）。7日間の無料試用。セルフホストは無料。[料金][price] |

## 機能

| 観点 | 内容 | 出典 |
|---|---|---|
| 複数人＋複数AIの同一チャンネル参加 | `@name` で1体、`@all` で全員を呼ぶ。エージェント同士の受け渡しは人が読める会話で行い、1つの目標につき5回まで。 | [README][repo] [安全性][sec] |
| 計画とタスク | 依頼を、手順ごとに担当を置いた計画にし、手順をボードのタスクにする。 | [README][repo] |
| 実行能力 | エージェントごとのDockerコンテナと、画面を見て操作を代われるブラウザ。定期実行と、Webページの変化での実行。 | [README][repo] [変更履歴][cl] |
| 承認の対象 | ツールごとにAllow、Ask、Block。エージェントごとに「先に尋ねる」「自分で進める」を選べる。管理者の「常に尋ねる」一覧（メール送信、削除、支払いなど）は、自分で進める設定でも承認カードを出す。 | [エージェント][agents] |
| 承認できる人 | 管理者、依頼した人、そのチャットのメンバー。24時間答えがなければ拒否として扱う。特定の1人だけに絞る設定は未確認。 | [安全性の文書][secmd] |
| 監査 | ツールの呼び出しを、エージェント、引数、承認、結果とともに記録する。各記録が前の記録のハッシュを含み、Verifyで最初に合わない記録を示す。 | [安全性の文書][secmd] |
| 外部連携 | 内蔵の32アプリとComposio経由の2,000以上のアプリ、HTTP API、MCP。Slack、Telegramとの橋渡し、IMAP/SMTPのメールボックス。鍵は暗号化したvaultに置き、エージェントには見せない。 | [変更履歴][cl] [安全性][sec] |

## 技術

| 層 | 技術 | 出典 |
|---|---|---|
| サーバー | 1つのNode.jsプロセスとSQLite。 | [構成][arch] |
| エージェント連携 | Agent Client Protocol。ツールはMCPのゲートウェイを通す。 | [構成][arch] |
| リアルタイム | WebSocket。 | [構成][arch] |

## 2.0より前の版の記録

[技術](../technical.md)が参照する仕組みで、作り直す前のコードにあったもの。現在の版にあるかは未確認。

| 観点 | 内容 | 出典 |
|---|---|---|
| 返信の検査 | サーバー側でエラー出力、拒否文、ツール呼び出しのJSON、トークン漏れ、繰り返しなどを含む返信を拒否する（reply-guard）。 | [旧版のREADME][oldrepo] |

## Pelwayとの比較［提案］

この節は本書の整理と提案であり、CircleChatの資料が述べている内容ではない。Pelway側は[ビジョン](../vision.md)、[PRD](../prd.md)、[技術](../technical.md)の構想を含み、実装済みの機能とは限らない。

| 観点 | CircleChat | Pelwayでの扱い |
|---|---|---|
| 改ざんが分かる記録 | ハッシュの連鎖と検証の操作を持つ | AIの操作の監査は単独では差別化にならない。検証できる形の参考にする |
| 承認できる人 | チャットのメンバーなら承認できる | Pelwayの承認者の指名との差になる |
| 承認した内容の固定 | 資料で確認できない | 実際に動かして比べる |
| 保存地域 | ホスト版はドイツかフィンランド | 保存地域を売りにする例として、国内限定の見せ方の参考にする |

## 未確認事項

- 承認した内容が変わったときの再承認。
- 担当を替えたときの、承認待ちの扱い。
- 日本語対応。
- 利用者数。

## 出典

- [CircleChat公式](https://circlechat.co/)
- [CircleChat：Pricing](https://circlechat.co/pricing)
- [CircleChat：Changelog](https://circlechat.co/changelog)
- [CircleChat：Security](https://circlechat.co/security)
- [tashfeenahmed/circlechat README](https://github.com/tashfeenahmed/circlechat)
- [tashfeenahmed/circlechat docs/security.md](https://github.com/tashfeenahmed/circlechat/blob/main/docs/security.md)
- [tashfeenahmed/circlechat docs/agents.md](https://github.com/tashfeenahmed/circlechat/blob/main/docs/agents.md)
- [tashfeenahmed/circlechat docs/architecture.md](https://github.com/tashfeenahmed/circlechat/blob/main/docs/architecture.md)
- [tashfeenahmed/circlechat README（2.0より前の版）](https://github.com/tashfeenahmed/circlechat/blob/ca7dada/README.md)
- [CircleChat：Terms](https://circlechat.co/terms)

[site]: https://circlechat.co/
[price]: https://circlechat.co/pricing
[cl]: https://circlechat.co/changelog
[sec]: https://circlechat.co/security
[repo]: https://github.com/tashfeenahmed/circlechat
[secmd]: https://github.com/tashfeenahmed/circlechat/blob/main/docs/security.md
[agents]: https://github.com/tashfeenahmed/circlechat/blob/main/docs/agents.md
[arch]: https://github.com/tashfeenahmed/circlechat/blob/main/docs/architecture.md
[oldrepo]: https://github.com/tashfeenahmed/circlechat/blob/ca7dada/README.md
[terms]: https://circlechat.co/terms
