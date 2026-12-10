# Issue #1116 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 調査結果が、現在の Electron・Octane 土台や既存の `verify-run` の事実とずれ、未完成のクライアント通信まで「動く」と書いてしまう。
  確かめ方: `docs/research/` の調査記録に、確認したリポジトリ内ファイルと外部の先行例を分けて書く。PR 本文では、調査記録の該当箇所を引用して確認する。
- 失敗の筋: コマンド面が名前だけ並び、`launch`・`doctor`・`drive`・`prove`・`cleanup` の責務、入力、出力、既存 `verify-run` との関係が分からない。
  確かめ方: `.agents/skills/verify-pelway/` の骨格文書で、各コマンドの責務と現行 `verify-run` の対応を表で確認する。
- 失敗の筋: CDP、Playwright、WebdriverIO、OS の UI 自動化、API 駆動の比較が 1 方式だけ、または利点だけになり、推奨の根拠を追えない。
  確かめ方: 調査記録に 2 つ以上の先行例と、Pelway への適用制約を併記した比較表があることを確認する。
- 失敗の筋: skip の報告が曖昧で、未実施・未対応を合格と読み違える。
  確かめ方: skip の報告規則に、skip の理由分類、最も近い実経路の代わり方、合格に数えない条件が書かれていることを確認する。
- 失敗の筋: 証拠の形式が既存 `verify-run` の証拠と矛盾し、実装役と QA で置き場や読み方が分かれる。
  確かめ方: 証拠形式の骨格が既存の `summary.txt`、`steps/`、`SHA256SUMS` と、クライアント画面の証拠の追加候補を分けて定義していることを確認する。
- 失敗の筋: 対象外の feature map 作成や駆動の全面自動化まで実装し、最終決定権が hatai にある駆動方式を実装者が決めてしまう。
  確かめ方: 調査記録とスキル骨格に、今回作る範囲と hatai に残す決定を明記する。差分にドライバ本体や feature map の新規整備を入れないことを確認する。

実装前の確認: 2026-12-10 時点の作業ツリーには `docs/research/verify-pelway-driving.md` は無く、`.agents/skills/verify-pelway/` に `launch`・`doctor`・`drive`・`prove`・`cleanup` のコマンド面を定義した文書も無い。既存の `SKILL.md` は `verify-run` 1 コマンドの手順で、証拠の形式はあるが skip の報告規則は独立した置き場を持たない。

## 失敗の筋（最終）

- 調査文書が内部実装や外部資料と食い違い、骨格が間違った前提のまま残る。最終版では、実測・リポジトリ内の現状・一次資料・採用案を分け、外部参照は実在する commit pin に固定した。
- 出典の commit pin や path が実在せず、引用が根拠にならない。実装中に初期の控えの誤りが見つかったため、GitHub API で commit と path を照合して直した。
- 骨格だけを読むと、まだ無い `launch` / `drive` / `prove` / `cleanup` を実行できると誤解する。`SKILL.md` と `references/command-surface.md` の冒頭に、現在の実行入口が `verify-run` だけであることを書いた。
- CDP の probe で入力が通ったことを、アプリの利用者経路が通る証拠と誤読する。調査文書では protocol の疎通確認と機能証明を分け、feature ファイルでは利用者の道筋が失敗のままであることを保持した。
- skip 規則が緩く、required な未検証を PASS に畳める。`skip-reporting.md` で required skip は未証明、`SKIP` は PASS に数えない、optional skip は `coverage=partial` と残す形にした。
- UI 証拠が screenshot や内部状態の操作中心になり、利用者経路の証明にならない。`evidence-format.md` で screenshot を補助証拠、内部状態の変更を fixture/診断に限定し、利用者経路と読み戻しを要求する形にした。
- 将来の駆動実装が remote debugging port を外部へ公開したり、利用者プロファイルに接続したりする。`command-surface.md` で loopback 限定、起動後の listen address の確認、run 専用プロファイル、未知のインスタンスへの接続拒否を契約にした。

外した筋: 既存 `verify-run` の実行を壊す筋は、実行本体に変更を入れない差分なので最終版から外した。代わりに full verify で退行が無いことを確かめる。feature map 作成や駆動実装への範囲拡大は、差分が文書と骨格だけなので発生しなかった。

## 実装者メモ（round 1）

対象 head: a01812f88ae354608c1916b4c941f8e6bf72290a

1. 詰まった箇所: 手順 4: 受け入れ条件が文書確認型で red テストを書けないため、詳細文書どおり実装前の不在確認と PR 本文への引用に置き換えた。Electron の postinstall ブロック表示は README の遅延取得と一見矛盾し、`install.js` と `index.js` を読んで初回起動時と同じ取得処理だと確認した。出典の commit SHA を GitHub API で照合し、Playwright・wdio-electron-service・poteto の初期の控えが誤っていたため実在する commit pin に直した。
2. 曖昧だった文: 「駆動面の調査結果が記録される: Pelway のデスクトップ build を CDP 等で駆動できるか、代替（UI 自動化・API 駆動）の可否と制約。」（Issue #1116「受け入れ条件」）
3. 仮定と解釈: 「骨格」は実行可能な駆動実装の追加ではなく、将来の駆動実装が従う契約文書と置き場の整備と解釈した。feature map の新規作成は対象外だが、既存 `features/client-ui.md` の古い記述だけは調査結果と矛盾しないよう最小修正した。駆動方式は決めず、推奨にとどめた。
4. 足りなかった情報・検証手段: OS ネイティブ GUI 自動化と Windows/macOS の起動差はこの Linux/WSL 環境では実測できない。`script-test` は sandbox の `/tmp` が nobody 所有に見えるため素の TMPDIR では `verify-run.test.sh` が失敗したが、`.agents/skills/diagnosing-bugs` の Phase 2 に沿って単体テストと TMPDIR を切り分け、自分が所有する一時ディレクトリを TMPDIR に指定した実行では `script-test: 99 tests ok` を確認した。この差は環境起因で、対象コードの失敗ではない。
5. 改善案: `docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」に「`/tmp` が nobody 所有に見える環境では `verify-run.test.sh` の `make_run_dir` 系だけが落ちるかを先に確かめる」を足す。

使ったスキル: implement-issue、`.agents/skills/diagnosing-bugs`、research、writing-for-agents、documenting-with-sources、ja-text-communication、stop-ai-slop-jp
