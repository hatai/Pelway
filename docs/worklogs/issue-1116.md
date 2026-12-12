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

## 失敗の筋（round 2 の最終）

- 失敗の筋: 調査文書が内部実装や外部資料と食い違い、骨格が間違った前提のまま残る。確かめ方: `docs/research/verify-pelway-driving.md` の現状・実測・出典を分けて読み、Playwright の制約は pin した起動実装の出典と照合する。
- 失敗の筋: Playwright Electron を第一候補にすると書くだけで、sandbox・環境継承・Node inspector の隔離条件が抜ける。確かめ方: 比較表と採用判断のたたき台にその 3 条件があり、`references/command-surface.md` の起動契約が同じ条件を FAIL 側にしていることを読む。
- 失敗の筋: ネットワーク証拠がスナップショット観測なのに「外部通信が無い」まで断言し、観測区間外を未検証のまま隠す。確かめ方: `references/evidence-format.md` の `network.txt` と `network.jsonl` の記述が観測区間・対象・方式・欠測を要求し、範囲外の否定を禁じていることを読む。
- 失敗の筋: `SHA256SUMS` だけを証拠と同じ場所に置き、証拠一式の差し替えを検出できない。確かめ方: 一覧と実ファイル集合の照合、run の報告に残した `evidence_sha256` との照合、照合不能を FAIL にする記述を読む。
- 失敗の筋: 骨格だけを読むと、まだ無い `launch` / `drive` / `prove` / `cleanup` を実行できると誤解する。確かめ方: `SKILL.md` と `references/command-surface.md` の冒頭で、現在の実行入口が `verify-run` だけであることを確かめる。
- 失敗の筋: CDP の probe で入力が通ったことを、アプリの利用者経路が通る証拠と誤読する。確かめ方: 調査文書の protocol 疎通確認と機能証明の区別、`features/client-ui.md` の利用者経路が失敗のままであることを確かめる。
- 失敗の筋: skip 規則が緩く、required な未検証を PASS に畳める。確かめ方: `references/skip-reporting.md` が `SKIP` を PASS に数えず、required skip を未証明として扱うことを確かめる。
- 失敗の筋: UI 証拠が screenshot や内部状態の操作中心になり、利用者経路の証明にならない。確かめ方: `references/evidence-format.md` で screenshot を補助証拠、内部状態の変更を fixture/診断に限定していることを確かめる。
- 失敗の筋: 将来の駆動実装が remote debugging port や Node inspector を外部へ公開したり、利用者プロファイルに接続したりする。確かめ方: `references/command-surface.md` で loopback 限定、起動後の debug 用 listen address と所有の確認、run 専用プロファイル、未知のインスタンスへの接続拒否を確かめる。

外した筋: 既存 `verify-run` の実行を壊す筋は、実行本体に変更を入れない差分なので最終版から外した。代わりに full verify で退行が無いことを確かめる。実際の Playwright 起動や Node inspector の bind 先を確かめないまま事実として書く筋は、公開 API 文書の記述と pin した起動実装の確認に限定し、未実測であることを明記して外した。

## 実装者メモ（round 2）

対象 head: c6c420dcc0d8a863b0ab6da4f66e8087271b514b

1. 詰まった箇所: PR #1127 round 1 の Codex must-fix で、Playwright Electron の公開 API 文書だけでは起動時の Chromium sandbox、環境継承、main process の Node inspector が見えないことが分かった。pin した `electron.ts` を読んで制約を比較表と起動契約へ足し、ネットワーク観測と証拠ハッシュの契約が現行 `verify-run` の実測範囲を超えていた分も狭めた。
2. 曖昧だった文: 「共通形式では、観測区間、対象プロセス、通信方式、欠測の有無を記録し、その範囲内で検出した結果に判定を限定してください。」（PR #1127 round 1 の Codex must-fix）
3. 仮定と解釈: これらは将来の駆動実装が満たす契約であり、現行 `verify-run` が連続して通信を観測する、または独立した manifest で余分なファイルまで照合すると主張する意味にはしない。sandbox を維持できない環境は例外的に許すより FAIL にする方を選んだ。`[文書のずれ]` の無い nit は implement-issue の決まりどおり直していない。
4. 足りなかった情報・検証手段: Playwright Electron 自体の起動と Node inspector の実際の bind 先は未実測で、今回は pin した起動実装の確認どまり。最初の CDP probe は listen address を記録していないため、後から推測で補わず未計測と書いた。
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 4 の詳細」に「driver や起動基盤を比較するときは、公開 API 文書だけでなく起動実装の既定引数・環境継承・開く待ち受けを一次実装で確かめる」を足す。

使ったスキル: implement-issue、receiving-code-review、writing-for-agents、ja-text-communication、stop-ai-slop-jp

## 失敗の筋（round 3 の最終）

- 失敗の筋: 調査文書が内部実装や外部資料と食い違い、骨格が間違った前提のまま残る。確かめ方: `docs/research/verify-pelway-driving.md` の現状・実測・出典を分けて読み、Playwright の制約は pin した起動実装の出典と照合する。
- 失敗の筋: Playwright Electron を第一候補にすると書くだけで、sandbox・環境継承・Node inspector の隔離条件が抜ける。確かめ方: 比較表と採用判断のたたき台にその 3 条件があり、`references/command-surface.md` の起動契約が同じ条件を FAIL 側にしていることを読む。
- 失敗の筋: 証拠の既定の置き場を worktree metadata と誤記し、worktree の除去や prune で消える場所を選ぶ。確かめ方: `references/evidence-format.md` の置き場が共有 git dir の `pelway/evidence/` を既定とし、worktree metadata を避けることを読む。
- 失敗の筋: 共通証拠の表が現行実装の記録と将来の要件を混ぜ、現行 `verify-run` に無い確認があると誤読する。確かめ方: `env-check.txt`、`network.txt`、`SHA256SUMS` の行で「現行」「将来の surface」「証拠を読む側」が分かれていることを読む。
- 失敗の筋: ネットワーク証拠がスナップショット観測なのに「外部通信が無い」まで断言し、観測区間外を未検証のまま隠す。確かめ方: `references/evidence-format.md` の `network.txt` と `network.jsonl` の記述が観測区間・対象・方式・欠測を要求し、範囲外の否定を禁じていることを読む。
- 失敗の筋: `SHA256SUMS` だけを証拠と同じ場所に置き、証拠一式の差し替えを検出できない。確かめ方: 一覧と実ファイル集合の照合、run の報告に残した `evidence_sha256` との照合、照合不能を FAIL にする記述を読む。
- 失敗の筋: 骨格だけを読むと、まだ無い `launch` / `drive` / `prove` / `cleanup` を実行できると誤解する。確かめ方: `SKILL.md` と `references/command-surface.md` の冒頭で、現在の実行入口が `verify-run` だけであることを確かめる。
- 失敗の筋: CDP の probe で入力が通ったことを、アプリの利用者経路が通る証拠と誤読する。確かめ方: 調査文書の protocol 疎通確認と機能証明の区別、`features/client-ui.md` の利用者経路が失敗のままであることを確かめる。
- 失敗の筋: skip 規則が緩く、required な未検証を PASS に畳める。確かめ方: `references/skip-reporting.md` が `SKIP` を PASS に数えず、required skip を未証明として扱うことを確かめる。
- 失敗の筋: UI 証拠が screenshot や内部状態の操作中心になり、利用者経路の証明にならない。確かめ方: `references/evidence-format.md` で screenshot を補助証拠、内部状態の変更を fixture/診断に限定していることを確かめる。
- 失敗の筋: 将来の駆動実装が remote debugging port や Node inspector を外部へ公開したり、利用者プロファイルに接続したりする。確かめ方: `references/command-surface.md` で loopback 限定、起動後の debug 用 listen address と所有の確認、run 専用プロファイル、未知のインスタンスへの接続拒否を確かめる。

外した筋: 既存 `verify-run` の実行を壊す筋は、実行本体に変更を入れない差分なので最終版から外した。代わりに full verify で退行が無いことを確かめる。`HOME` の引き渡しと共有ホスト上の loopback 接続元に関する印の無い nit は、implement-issue の決まりどおりこの round では直さない。

## 実装者メモ（round 3・印の nit だけを直す round。通算 1 回目）

対象 head: 67173d7146ff2c75c81b5ebc25135210a4cde84c
PR: #1127

レビュー指摘（run 7588250051 codex approve・`[文書のずれ]` の印付き nit 2 件、run 7588250982 claude approve・印付き nit 1 件。ともに head 4043929e855688ffcd400c0d847ad77ca19bb445）への対応。両者とも approve のため、印の nit だけを直す round（レビューのラウンド数に数えない。この PR では通算 1 回目）として入った。

1. 詰まった箇所: PR #1127 round 2 は両担当とも approve だったが、両方のレビューに `[文書のずれ]` の nit が残っていた。`evidence-format.md` の既定の置き場を worktree metadata と誤記していたことと、共通証拠の表で現行実装の記録・将来の surface の要件・証拠を読む側の確認が混ざっていたことを、現行 `verify-run` の evidence root・`env-check.txt`・`network.txt`・`publish_verdict` に照合して直した。
2. 曖昧だった文: 「置き場の説明と 13 行目の規則にこの例外を反映してください。」（PR #1127 round 2 の Codex nit）
3. 仮定と解釈: この例外は、現行 `verify-run` が共有 git dir の下の `--evidence-root` を許し、それ以外では worktree 内を拒否することを説明する意味と解釈した。現行の run が行わない余分なファイルの照合は、現行実装へ遡及させず、証拠を読む側または将来の surface の検証に置いた。`[文書のずれ]` の無い nit は implement-issue の決まりどおり直していない。
4. 足りなかった情報・検証手段: worktree metadata が除去・prune で消えることは git の worktree の構造からの整理で、今回の差分では実際に worktree を消して再確認していない。現行 `verify-run` の保存先判定・起動確認・通信観測・証拠確定は実装を直接読んで確認した。
5. 改善案: 証拠形式やコマンド契約を書くときは、最初から「現行」「将来」「読む側」の列またはラベルを付け、1 つの表に時制の違う要件を無印で混ぜない。

使ったスキル: implement-issue、receiving-code-review、writing-for-agents、ja-text-communication、stop-ai-slop-jp

## 失敗の筋（round 4 の最終）

- 失敗の筋: 調査文書が内部実装や外部資料と食い違い、骨格が間違った前提のまま残る。確かめ方: `docs/research/verify-pelway-driving.md` の現状・実測・出典を分けて読み、Playwright の制約は pin した起動実装の出典と照合する。
- 失敗の筋: Playwright Electron を第一候補にすると書くだけで、sandbox・環境継承・Node inspector の隔離条件が抜ける。確かめ方: 比較表と採用判断のたたき台にその 3 条件があり、`references/command-surface.md` の起動契約が同じ条件を FAIL 側にしていることを読む。
- 失敗の筋: 証拠の既定の置き場を worktree metadata と誤記し、worktree の除去や prune で消える場所を選ぶ。確かめ方: `references/evidence-format.md` の置き場が共有 git dir の `pelway/evidence/` を既定とし、worktree metadata を避けることを読む。
- 失敗の筋: 共通証拠の表が現行実装の記録と将来の要件を混ぜ、現行 `verify-run` に無い確認があると誤読する。確かめ方: `env-check.txt`、`network.txt`、`SHA256SUMS` の行で「現行」「将来の surface」「証拠を読む側」が分かれていることを読む。
- 失敗の筋: `network.txt` の説明が集計行と未検証注記を無条件に読ませ、失敗時の記録の欠落を証拠の欠損と誤認させる。確かめ方: 集計処理まで進み集計行の書き込みに成功した場合だけ集計行が残り、開いているファイルの検査・inode 突き合わせ・未知のソケットで早期に失敗した場合はそれまでの観測行を残したまま集計行の代わりに失敗の印が残ること、`network_check` まで進まない run では集計行・`network_check` の失敗の印・ネットワーク判定行が無く、最初の HTTP 要求の前に止まった run では `network.txt` 自体も無いこと、未検証注記が `summary.txt` の PASS 行に限られることを `verify-run` の観測・集計処理と判定行に照合して読む。
- 失敗の筋: ネットワーク証拠がスナップショット観測なのに「外部通信が無い」まで断言し、観測区間外を未検証のまま隠す。確かめ方: `references/evidence-format.md` の `network.txt` と `network.jsonl` の記述が観測区間・対象・方式・欠測を要求し、範囲外の否定を禁じていることを読む。
- 失敗の筋: `SHA256SUMS` だけを証拠と同じ場所に置き、証拠一式の差し替えを検出できない。確かめ方: 一覧と実ファイル集合の照合、run の報告に残した `evidence_sha256` との照合、照合不能を FAIL にする記述を読む。
- 失敗の筋: 骨格だけを読むと、まだ無い `launch` / `drive` / `prove` / `cleanup` を実行できると誤解する。確かめ方: `SKILL.md` と `references/command-surface.md` の冒頭で、現在の実行入口が `verify-run` だけであることを確かめる。
- 失敗の筋: CDP の probe で入力が通ったことを、アプリの利用者経路が通る証拠と誤読する。確かめ方: 調査文書の protocol 疎通確認と機能証明の区別、`features/client-ui.md` の利用者経路が失敗のままであることを確かめる。
- 失敗の筋: skip 規則が緩く、required な未検証を PASS に畳める。確かめ方: `references/skip-reporting.md` が `SKIP` を PASS に数えず、required skip を未証明として扱うことを確かめる。
- 失敗の筋: UI 証拠が screenshot や内部状態の操作中心になり、利用者経路の証明にならない。確かめ方: `references/evidence-format.md` で screenshot を補助証拠、内部状態の変更を fixture/診断に限定していることを確かめる。
- 失敗の筋: 将来の駆動実装が remote debugging port や Node inspector を外部へ公開したり、利用者プロファイルに接続したりする。確かめ方: `references/command-surface.md` で loopback 限定、起動後の debug 用 listen address と所有の確認、run 専用プロファイル、未知のインスタンスへの接続拒否を確かめる。

外した筋: 既存 `verify-run` の実行を壊す筋は、実行本体に変更を入れない差分なので最終版から外した。代わりに full verify で退行が無いことを確かめる。`HOME` の引き渡し、共有ホスト上の loopback 接続元、`SHA256SUMS` を読む側の手順、worktree metadata の下を指す上書きに関する印の無い nit は、implement-issue の決まりどおりこの round では直さない。

## 実装者メモ（round 4・印の nit だけを直す round。通算 2 回目）

対象 head: a399271bb4a39fa92499015fd98bc7e9a6001d41
PR: #1127

レビュー指摘（run 7595435039 codex approve・`[文書のずれ]` の印付き nit 1 件、run 7589540403 claude approve・印付き nit 0 件。ともに head f180a924193e23ef81da27a6431d4d4339c0f58a）への対応。両者とも approve のため、印の nit だけを直す round（レビューのラウンド数に数えない。この PR では通算 2 回目）として入った。

1. 詰まった箇所: PR #1127 round 2 再確認の Codex nit で、現行 `verify-run` が `network_check` の早期失敗では `network.txt` の集計行まで進まず、`summary.txt` の未検証注記も PASS 行にしか書かないことが分かった。`verify-run` の集計処理と判定行に照合し、成功時と失敗時の記録条件を `evidence-format.md` に分けて書いた。
2. 曖昧だった文: 「失敗時の証拠を読む人が記録の欠落を誤認しないよう、現行の集計行と未検証の注記が残る条件を明記してください。」（PR #1127 round 2 再確認の Codex nit）
3. 仮定と解釈: 実行本体を変えず、現行の失敗時の記録条件を証拠形式に明示する意味と解釈した。将来の surface に観測区間・対象・方式・欠測の記録を求める契約は維持し、現行 `verify-run` に将来の記録まで遡及させない。`[文書のずれ]` の無い nit は implement-issue の決まりどおり直していない。
4. 足りなかった情報・検証手段: `network_check` の早期失敗時に実際の証拠一式を生成したわけではなく、失敗経路は `verify-run` のコードを読んで確認した。full verify では既存の成功経路の退行が無いことを確かめる。
5. 改善案: 証拠形式を書くときは、成功時に残る記録と失敗時に残る記録を最初から分け、判定行の注記が PASS/FAIL のどちらに出るかも併記する。

使ったスキル: implement-issue、receiving-code-review、writing-for-agents、ja-text-communication、stop-ai-slop-jp

## 失敗の筋（round 5 の最終）

- 失敗の筋: 調査文書が内部実装や外部資料と食い違い、骨格が間違った前提のまま残る。確かめ方: `docs/research/verify-pelway-driving.md` の現状・実測・出典を分けて読み、Playwright の制約は pin した起動実装の出典と照合する。
- 失敗の筋: Playwright Electron を第一候補にすると書くだけで、sandbox・環境継承・Node inspector の隔離条件が抜ける。確かめ方: 比較表と採用判断のたたき台にその 3 条件があり、`references/command-surface.md` の起動契約が同じ条件を FAIL 側にしていることを読む。
- 失敗の筋: 証拠の既定の置き場を worktree metadata と誤記し、worktree の除去や prune で消える場所を選ぶ。確かめ方: `references/evidence-format.md` の置き場が共有 git dir の `pelway/evidence/` を既定とし、worktree metadata を避けることを読む。
- 失敗の筋: 共通証拠の表が現行実装の記録と将来の要件を混ぜ、現行 `verify-run` に無い確認があると誤読する。確かめ方: `env-check.txt`、`network.txt`、`SHA256SUMS` の行で「現行」「将来の surface」「証拠を読む側」が分かれていることを読む。
- 失敗の筋: `network.txt` の説明が集計行と未検証注記を無条件に読ませ、失敗時の記録の欠落を証拠の欠損と誤認させる。確かめ方: 集計処理まで進み集計行の書き込みに成功した場合だけ集計行が残り、開いているファイルの検査・inode 突き合わせ・未知のソケットで早期に失敗した場合はそれまでの観測行を残したまま集計行の代わりに失敗の印が残ること、`network_check` まで進まない run では集計行・`network_check` の失敗の印・ネットワーク判定行が無く、最初の HTTP 要求の前に止まった run では `network.txt` 自体も無いこと、未検証注記が `summary.txt` の PASS 行に限られることを `verify-run` の観測・集計処理と判定行に照合して読む。
- 失敗の筋: ネットワーク証拠がスナップショット観測なのに「外部通信が無い」まで断言し、観測区間外を未検証のまま隠す。確かめ方: `references/evidence-format.md` の `network.txt` と `network.jsonl` の記述が観測区間・対象・方式・欠測を要求し、範囲外の否定を禁じていることを読む。
- 失敗の筋: `SHA256SUMS` だけを証拠と同じ場所に置き、証拠一式の差し替えを検出できない。確かめ方: 一覧と実ファイル集合の照合、run の報告に残した `evidence_sha256` との照合、照合不能を FAIL にする記述を読む。
- 失敗の筋: 骨格だけを読むと、まだ無い `launch` / `drive` / `prove` / `cleanup` を実行できると誤解する。確かめ方: `SKILL.md` と `references/command-surface.md` の冒頭で、現在の実行入口が `verify-run` だけであることを確かめる。
- 失敗の筋: CDP の probe で入力が通ったことを、アプリの利用者経路が通る証拠と誤読する。確かめ方: 調査文書の protocol 疎通確認と機能証明の区別、`features/client-ui.md` の利用者経路が失敗のままであることを確かめる。
- 失敗の筋: skip 規則が緩く、required な未検証を PASS に畳める。確かめ方: `references/skip-reporting.md` が `SKIP` を PASS に数えず、required skip を未証明として扱うことを確かめる。
- 失敗の筋: UI 証拠が screenshot や内部状態の操作中心になり、利用者経路の証明にならない。確かめ方: `references/evidence-format.md` で screenshot を補助証拠、内部状態の変更を fixture/診断に限定していることを確かめる。
- 失敗の筋: 将来の駆動実装が remote debugging port や Node inspector を外部へ公開したり、利用者プロファイルに接続したりする。確かめ方: `references/command-surface.md` で loopback 限定、起動後の debug 用 listen address と所有の確認、run 専用プロファイル、未知のインスタンスへの接続拒否を確かめる。

外した筋: 既存 `verify-run` の実行を壊す筋は、実行本体に変更を入れない差分なので最終版から外した。代わりに full verify で退行が無いことを確かめる。`HOME` の引き渡し、共有ホスト上の loopback 接続元、`SHA256SUMS` を読む側の手順、worktree metadata の下を指す上書きに関する印の無い nit は、implement-issue の決まりどおりこの round では直さない。

## 実装者メモ（round 5・印の nit だけを直す round。通算 3 回目）

対象 head: b2fec282618a577da577538a269a32fd7d3a1c9f
PR: #1127

レビュー指摘（run 7596612070 codex approve・`[文書のずれ]` の印付き nit 1 件、run 7596613064 claude approve・`[文書のずれ]` の印付き nit 1 件。ともに head b1af52ecedcde994cf2d2a900306f5c9194850bf）への対応。両者とも approve のため、印の nit だけを直す round（レビューのラウンド数に数えない。この PR では通算 3 回目）として入った。

1. 詰まった箇所: PR #1127 round 2 再確認の Codex と Claude の nit で、round 4 の説明が早期失敗時に観測行まで消えるように読めることと、`network_check` に到達しない run の欠け方を書いていないことが分かった。`observe_sockets`、`network_check`、seed 読み取りと操作後の判定行に照合し、観測行・失敗の印・集計行・判定行の残る条件を分けて書いた。
2. 曖昧だった文: 「`network_check` まで進まずに止まった run では、集計行・`network_check` の失敗の印・判定行は無く、最初の HTTP 要求の前に止まった run では `network.txt` も無い」を足す。（PR #1127 round 2 再確認の Claude nit）
3. 仮定と解釈: 実行本体を変えず、現行の失敗時の記録条件を証拠形式に明示する意味と解釈した。証拠表を中断位置ごとの完全な状態一覧には広げず、レビューで指摘された `network_check` 内の早期失敗、`network_check` 未到達、最初の HTTP 要求前の停止、集計行の書き込み失敗に限定して現行実装へ合わせた。`[文書のずれ]` の無い nit は implement-issue の決まりどおり直していない。
4. 足りなかった情報・検証手段: 早期失敗や中断時の証拠一式を実際に生成したわけではなく、失敗経路は `verify-run` のコードを読んで確認した。full verify では既存の成功経路の退行が無いことを確かめる。
5. 改善案: 証拠形式を書くときは、検査の中で失敗した場合・その検査に進む前に止まった場合・証拠の書き込み自体に失敗した場合を分けて確認する。

使ったスキル: implement-issue、receiving-code-review、writing-for-agents、ja-text-communication、stop-ai-slop-jp
