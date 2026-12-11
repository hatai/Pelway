# Issue #1121 の作業ログ

調査の記録は `docs/worklogs/2026-12-11-rust-analyzer-mcp-audit.md`（PR #1129）に置く。このファイルは Issue #1121 の実装者メモと失敗の筋の記録で、PR #1129 が持つ。`mise.toml` の変更（PR #1132）の分は `docs/worklogs/2026-12-11-mise-rust-components-memo.md`（PR #1132）に置く。

## 失敗の筋（実装前）

- 失敗の筋: worklog に秘密（トークン・鍵）や攻撃に使える詳細が紛れる。
  確かめ方: `git diff origin/main...HEAD -- docs/worklogs/` を読み、トークンらしき文字列が無いこと。
- 失敗の筋: worklog の数値が、消えた証拠と照合できなくなる。
  確かめ方: worklog の 3.1 に手順、3.2 に数値、11 節に証拠の場所を書き、手順どおりに再計測できること。

この節は round 2 で遡って書いた。round 1 の時点では PR 本文の「失敗の筋」にだけ書いていた。

## 失敗の筋（最終）

- 上の 2 つ。内容と確かめ方は同じ。
- 失敗の筋: worklog に開発機のホスト名など、外に出す必要のない環境情報が残る（レビュー round 1 で見つかった）。
  確かめ方: `git diff origin/main...HEAD -- docs/worklogs/` に開発機のホスト名が無いこと。
- 失敗の筋: 監査の結論が、同じ worklog に書いた証拠と矛盾する（レビュー round 2 で見つかった）。
  確かめ方: `set_workspace`・build script・proc-macro・`file_path` の制限について書いた節と、監査条件との照合・推奨を読み合わせ、読み取り専用と言える条件が結論と同じであること。
- 失敗の筋: 「sandbox の内側」という条件が、資格情報の読める本体側の wrap と、コマンド側のネストした隔離を取り違え、監査条件を誤って満たす（レビュー round 3 で見つかった）。
  確かめ方: 監査条件との照合・推奨・残りの確認が、MCP サーバーとその子プロセスについて、ファイルの資格情報と T3 の接続用環境変数を隠す隔離の確認を試行前の必須条件にしていること。
- 失敗の筋: 資格情報の遮蔽を確認する前に通常の Devin 環境で最初の照会を行い、解析の子プロセスが資格情報を読める状態で処理を始める（レビュー round 4 で見つかった）。
  確かめ方: 監査報告の推奨・残りの確認と、統合手順がともに、資格情報を持たない検証環境で起動経路と子プロセスの隔離を確認し、合格してから通常環境で設定を有効にして照会する順になっていること。あわせて、通常の起動経路と作業ディレクトリで実際に参照する設定を確定し、両サーバーの有効な定義が検証済みと一致しなければ止めること、環境変数の遮蔽を無害な代替値または明示的な除去の根拠で確かめることが書かれていること。

## 実装者メモ（round 1）

対象 head: 38d0f907e5b9954e14df200255e3021fa93a85fc

1. 詰まった箇所: 手順 6 の `mise run verify`: この sandbox では `.agents/skills/verify-pelway/verify-run.test.sh` が変更なしでも失敗するため、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「保存したら、`mise run verify` を成功させて印を残してから」（`docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」）。この sandbox では成功させられないため、skip の条件を満たす確認の仕方を迷った。
3. 仮定と解釈: 保存先を `docs/worklogs/bugs/<slug>/report.md` から日付付きの worklog に変えてよいと解釈した（不具合の調査ではないため）。選ばなかった解釈は、既定どおり `bugs/` の下に置くこと。
4. 足りなかった情報・検証手段: 「報告や再現のための変更が無い状態でも同じ失敗が起きること」の確認は、失敗した試験を変更を退避した木で単独に実行する形で行った。verify 全体を変更なしの木で再実行はしていない（20 分以上かかるため）。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に、verify を成功させられない sandbox での確認の形（失敗した試験の単独実行）を書く。

使ったスキル: `investigate-bug`、`write-pull-request`、`ja-text-communication`

## 実装者メモ（round 2）

対象 head: b3c22ddb4be67f05a2a1ec6ddb4e7363c0ece462

1. 詰まった箇所: 手順 6 の `mise run verify`: `scripts/tests/conductor-watch-patrol-state.test.sh` が失敗した。変更を退避した木でも単独実行で同じ試験 16 が失敗するため、環境起因として `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「`docs/worklogs/issue-1121.md` を追加し、実装前と最終の失敗の筋を記録してほしい。」（PR #1129 のレビュー round 1 の must-fix）。調査の記録（日付付き worklog）と実装者メモを 1 つにまとめるかどうか。
3. 仮定と解釈: 調査の記録は変えず、実装者メモと失敗の筋だけを `docs/worklogs/issue-1121.md` に置くと解釈した。選ばなかった解釈は、日付付き worklog をこのファイルへ移すこと。
4. 足りなかった情報・検証手段: 調査の報告 PR の「対象」に `Implementer:` 行があるときに実装者メモが要るかの規則。`write-pull-request` の「対象」には、実装担当の PR のときの書き方だけがある。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に、報告 PR の「対象」と実装者メモの要否を書く。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`

## 実装者メモ（round 3）

対象 head: b12f45ad799ddb9fa92b43985f81f2885edd96b0

1. 詰まった箇所: レビュー round 2 の must-fix は、worklog が証拠として書いていた `set_workspace` と build script・proc-macro の経路を、監査条件の結論へ反映できていなかった点だった。結論を「満たさない」に倒すか、試行の前提を足すかの取り方を迷った。手順 6 の `mise run verify` では、初回は target の競合で cargo が `couldn't create a temp dir` で落ち、再実行ではそれが消えたが `.agents/skills/verify-pelway/verify-run.test.sh` が失敗した。この sandbox では `/tmp` が root ではなく nobody 所有で、round 3 の変更を含まない `HEAD` から取り出した同じ試験を単独実行しても同じ 6 件が失敗するため、環境起因として `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push する。
2. 曖昧だった文: 「読み取り専用で切れること。書き込み系ツールを無効化できるかを監査で確認し、レビュー環境の fail-closed 問題（#1089）を悪化させない」（親 Issue #1085 の spec、worklog の「監査条件との照合」に引用）。サーバー自身にファイルを書き換えるツールが無いことまでなのか、sandbox の外側で任意の build script を動かせる経路まで含めるのか。
3. 仮定と解釈: sandbox の内側で動くならエージェント自身が `cargo check` をするのと同じ信頼関係になるが、sandbox の外なら読み取り専用とは言えない、と解釈した。選ばなかった解釈は、サーバー自身の直接の書き込みだけを見て読み取り専用と判定すること。
4. 足りなかった情報・検証手段: Devin が起動する MCP サーバーのプロセスが `devin-impl` の bwrap の内側で動くか。レビュー担当も未確認としていたため、worklog では試行の前提として残した。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に「監査系の報告では、ツール自身の直接の入出力だけでなく、起動する子プロセスと切り替え可能な対象が sandbox の内外のどちらで動くかを、結論の表と同じ節で照合する」を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`、`receiving-code-review`

## 実装者メモ（round 3・[文書のずれ] の nit のみ）

対象 head: af29e26904f1e88c287a1c95796be468050c762b

1. 詰まった箇所: 手順 9「Approve のとき」: round 3 の Approve に `[文書のずれ]` nit 3 件が残った。初回報告のあとに hatai の決定が記録されたため、worklog を現在の状態に合わせるか、初回報告時点の記録だと明示するかの取り方を迷った。修正後の `mise run verify` は exit 1（実時間 7 分 07 秒）。失敗は `script-test` の 99 件中 1 件（`.agents/skills/verify-pelway/verify-run.test.sh` の同じ 6 件）だけで、`scripts/red-check origin/main -- bash .agents/skills/verify-pelway/verify-run.test.sh` も exit 1 で同じ 6 件に失敗した。この sandbox では `/tmp` が uid 65534（nobody）所有で mode 1777、`dir_chain_safe` がユーザーまたは root 所有を求める親ディレクトリの条件に合わないため、差分に関係なく失敗すると切り分けた。
2. 曖昧だった文: 「`devin_review` も main から作る worktree で動く」とありますが、引用先の `docs/dev-environment.md:545` は委託のレビューが PR の head の checkout で動くとしています。（PR #1129 review 6294343290 の `[文書のずれ]` nit）
3. 仮定と解釈: 印の nit だけを直す round とし、レビューのラウンド数には数えない。8 節には初回報告時点であることと後続の決定への参照の両方を残し、同じずれが出ていた 0 節・1 節・7 節の「配り方の判断待ち」も現在の待ち理由に合わせた。選ばなかった解釈は、8 節にだけ時点を書き、ほかの節の古い表現を残すこと。
4. 足りなかった情報・検証手段: 委託のレビューが PR の head の checkout で動くことを示す一次情報の位置。`docs/dev-environment.md:545` にその旨があった。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に「判断待ちを書いた監査報告では、後続の決定が出たら節に時点と決定への参照を足す」を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`、`receiving-code-review`

## 実装者メモ（round 3・must-fix 再対応）

対象 head: 1b6a0b4162d594307a4cacf4354a1d28f44ed1cf

1. 詰まった箇所: 手順 9「Request changes のとき」: codex の must-fix は資格情報の遮蔽で、監査報告だけでなく Issue #1122 の統合手順への反映も求めていた。bot 作成の手順コメントを直接編集してよいか、補足コメントにするかを迷った。手順 6 の `mise run verify` は exit 1（実時間 6 分 40 秒）。失敗は `script-test` の 99 件中 1 件（`.agents/skills/verify-pelway/verify-run.test.sh` の同じ 6 件）だけで、`scripts/red-check origin/main -- bash .agents/skills/verify-pelway/verify-run.test.sh` も exit 1 で同じ 6 件に失敗した。この sandbox では `/tmp` が uid 65534（nobody）所有で mode 1777、`dir_chain_safe` がユーザーまたは root 所有を求める親ディレクトリの条件に合わないため、差分に関係なく失敗すると切り分けた。このため `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「その確認を試行前の必須条件として、結論・推奨・236 行目の残作業と、参照する統合手順にも反映してください。」（PR #1129 review 6295129688 の must-fix）
3. 仮定と解釈: 「参照する統合手順」は Issue #1122 comment 7607650040 の bot 作成の手順書と解釈し、決定コメントではないため本文を訂正した。選ばなかった解釈は、旧手順を残したまま新しい補足コメントだけを足すこと。印の無い 100 行目の nit は対象外とも読めたが、確認範囲を狭めるだけの修正だったため併せて直した。
4. 足りなかった情報・検証手段: Devin が MCP サーバーを起動するときに、ファイルの資格情報と T3 の接続用環境変数を隠すネストした sandbox を掛けるかの実測。この PR では未確認のまま試行前の必須条件として残した。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に「sandbox の内側という条件を書くときは、本体側の wrap とコマンド側のネストした隔離を分け、資格情報の遮蔽まで条件に含める」を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`、`receiving-code-review`

## 実装者メモ（round 4）

対象 head: b902d43e0f870df637dfe6b16e0bccb102dfa906

1. 詰まった箇所: 手順 9「Request changes のとき」: must-fix は統合手順の実行順で、資格情報を持たない検証環境の作り方をどこまで具体化するか迷った。hatai 決定（comment 7616745333）の範囲で統合手順 comment 7607650040 を編集した。手順 6 の `mise run verify` は exit 1（実時間 6 分 31 秒）。失敗は `script-test` の 99 件中 1 件（`.agents/skills/verify-pelway/verify-run.test.sh` の同じ 6 件）だけで、`scripts/red-check origin/main -- bash .agents/skills/verify-pelway/verify-run.test.sh` も exit 1 で同じ 6 件に失敗した。この sandbox では `/tmp` が uid 65534（nobody）所有で mode 1777、`dir_chain_safe` がユーザーまたは root 所有を求める親ディレクトリの条件に合わないため、差分に関係なく失敗すると切り分けた。このため `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「資格情報を持たない検証環境で起動経路と子プロセスの隔離を確認し、合格してから通常の Devin 環境で設定を有効にして照会する順にしてください。」（PR #1129 review 6295910504 の must-fix）
3. 仮定と解釈: 「資格情報を持たない」は有効な認証情報も置かないと解釈し、無効なダミーでは MCP サーバーまで起動できない場合は手順を進めないことにした。検証環境の形は VM・container・専用ユーザーに限定せず、満たす条件と合格条件を書いた。試行の binary は監査・計測と同じ上流 lock のものを使い、依存の更新は採用時に行うと監査報告と統合手順をそろえた。選ばなかった解釈は、検証用の有効な使い捨て資格情報を許すことと、試行の binary にも依存更新を必須にすること。
4. 足りなかった情報・検証手段: Devin が無効な認証情報で MCP サーバーまで起動するかの実測。この PR では実行せず、統合手順の事前条件に残した。`MCP_CONFIG_PATH` を足した登録 script は、一時ファイルへの新規作成と既存 2 項目を変えずに終了することを確認した。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に「隔離の確認を要する導入手順では、資格情報を持たない検証環境での確認を通常環境での有効化より先に置く」を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`、`receiving-code-review`

## 実装者メモ（round 5）

対象 head: 678b60ddfbe7ad1a6dd604e293bc05bd4df98e29

1. 詰まった箇所: 手順 9「Request changes のとき」: must-fix は、既存の同名項目を保持する登録 script が検証済みと違う起動設定を通常環境に残し得る点と、検証環境の親に T3 の変数が無いと継承の遮断を判定できない点だった。既存項目を自動で上書きするか、不一致なら止めるかを迷い、後者にした。手順 6 の `mise run verify` は exit 1（実時間 414.79 秒、6 分 54 秒）。失敗は `script-test` の 99 件中 2 件。`.agents/skills/verify-pelway/verify-run.test.sh` は同じ 6 件で、`scripts/red-check origin/main -- bash .agents/skills/verify-pelway/verify-run.test.sh` も exit 1 で同じ 6 件に失敗した。この sandbox では `/tmp` が uid 65534（nobody）所有で mode 1777、`dir_chain_safe` がユーザーまたは root 所有を求める親ディレクトリの条件に合わない。`scripts/tests/conductor-rebuild.test.sh` は `first read at zero limit: returns at the floor` の 1 件だけが失敗したが、origin/main への `red-check` と今の木での単独実行 2 回はすべて pass した。この test は 8 秒の遅延を 1 秒で打ち切る処理全体を wall clock 6 秒未満に制限するもので、verify 並行時の負荷で落ちる timing の失敗と切り分けた。このため `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「環境変数の遮蔽は、検証環境の親プロセスに置いた無害な代替値がサーバーと子プロセスに渡らないこと、または通常環境と同じ起動経路で変数が明示的に除去される根拠で確かめてください。」（PR #1129 review 6297205712 の must-fix）
3. 仮定と解釈: 「既存分を含む有効な起動設定が検証済みの設定と一致する」は、登録 script が 2 項目を object として完全一致させることと解釈し、同名項目が違うときは警告ではなく何も書かず exit 1 にした。環境変数の確認は、手順に挙げた 6 変数へ本物でない canary を親に置く方法を既定とし、置けないときだけ明示的な除去の根拠を認めることにした。印の無い nit（推奨節の番号順）は hatai 決定 comment 7616745333 が許可した同種の順序・前提条件の指摘と解釈して併せて直した。選ばなかった解釈は、既存項目を script で自動上書きすること、親に変数が無いだけの確認を証拠に数えること、印の無い nit を残すこと。
4. 足りなかった情報・検証手段: Devin が実際に MCP サーバーと子プロセスへ掛ける隔離の実測。この PR では実行せず、統合手順の事前条件に残した。登録 script は、新規作成・既存 2 項目が一致する no-op・不一致で変更せず exit 1・`mcpServers` の無い既存ファイルへの追記を一時ファイルで確認した。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に「資格情報に関わる登録手順では、既存の同名設定が検証済みと違うとき警告で進めず、一致するまで起動できない fail-closed にする」を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`、`receiving-code-review`、`diagnosing-bugs`

## 実装者メモ（round 6）

対象 head: 19a6a71538640923e515336eaa4a4457efe5a584

1. 詰まった箇所: 手順 9「Request changes のとき」: must-fix は、`~/.config/devin/mcp_config.json` のファイル照合と `mcp list` の名前確認だけでは、`XDG_CONFIG_HOME` などで通常の起動経路が別の設定を参照する場合を排除できない点だった。ファイルの照合を強くするだけにするか、通常の起動経路で Devin CLI が解決する定義の照合まで必須にするかを迷い、後者にした。手順 6 の `mise run verify` は exit 1（実時間 7 分 00.59 秒）。失敗は `script-test` の 99 件中 1 件（`.agents/skills/verify-pelway/verify-run.test.sh`）だけで、`scripts/red-check origin/main -- bash .agents/skills/verify-pelway/verify-run.test.sh` も exit 1 で同じ 6 件（`make_run_dir` 4 件、`locks_dir_ready` 2 件）に失敗した。この sandbox では `/tmp` が uid 65534（nobody）所有で mode 1777、`dir_chain_safe` がユーザーまたは root 所有を求める親ディレクトリの条件に合わないため、差分に関係なく失敗すると切り分けた。このため `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「§3.3 で最初のスレッドを起動する前に、通常の起動経路と作業ディレクトリで実際に参照する設定を確定し、両サーバーの有効な定義を §2.3 で使った最終形と照合してください。」（PR #1129 review 6297524339 の must-fix）
3. 仮定と解釈: 「実際に参照する設定」は、参照される `mcp_config.json` のパスの確定と、通常の起動経路で Devin CLI が解決する定義の両方と解釈した。確定した参照先が `~/.config/devin/mcp_config.json` でないときは、この手順のレビュー担当 3 系統からの隔離の前提が変わるため、別ルートへ登録するのでなく手順を止めることにした。有効な定義の照合は名前の表示では足りず、`command`・`args`・`env`・`disabledTools` を含む定義全体が必要と解釈した。選ばなかった解釈は、ファイルの完全一致だけを根拠にすること、別の設定ルートでも同じ内容なら進めること、名前が表示されれば起動経路の確認にするとすること。
4. 足りなかった情報・検証手段: T3 が実装担当を起動するときの実際の環境と、Devin CLI の `mcp get` が定義全体を表示しサーバーへ接続しないかの実測。この PR では通常環境に接続せず、統合手順の起動前の fail-closed 条件として残した。
5. 改善案: `docs/agents/investigate-bug-details.md` の「手順 5 の詳細: 報告と Draft PR」に「設定ファイルを置く導入手順では、書いたファイルの照合と起動経路が実際に参照する設定の照合を分け、後者が確かめられないときは起動しない」を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`investigate-bug`、`write-pull-request`、`ja-text-communication`、`receiving-code-review`

## 失敗の筋の見直し（round 8）

round 7 の approve と Draft 解除の後に、必須チェックの static が `owned_ttf_parser` の yank で失敗した。見張りからの修正指示を受け、round 8 の筋をここに記録する。

- 失敗の筋: yank を回避するために依存検査や CI 側の確かめ方を弱める。
  確かめ方: PR の差分に `deny.toml`・`deny-warn.toml`・`.github/workflows/`・`mise.toml`・`mise.lock`・`crates/*/Cargo.toml` が無いこと。
- 失敗の筋: `cargo update` が必要な 2 クレート以外まで更新し、監査 PR と関係ない依存更新が `Cargo.lock` に混ざる。
  確かめ方: `git diff origin/main...HEAD -- Cargo.lock` が `ab_glyph` と `owned_ttf_parser` の version と checksum だけの変更であること。
- 失敗の筋: yank の直後に公開された版を、上流のタグと crate の内容の対応や差分を確かめずに入れる。
  確かめ方: `.cargo_vcs_info.json` の commit が上流のタグと一致すること、crate の `src/` と `Cargo.toml.orig` が上流タグの内容と一致すること、0.25.1 から 0.25.3 と 0.2.32 から 0.2.33 の差分を確認した記録が実装者メモにあること。
- 失敗の筋: `owned_ttf_parser` だけを更新し、`ab_glyph` 0.2.32 が参照する公開フィールドの廃止でコンパイルできない組み合わせにする。
  確かめ方: `cargo check -p pelway-client-ui -p pelway-dev-client-probe` が終了コード 0 で終わること。

## 失敗の筋（round 8 の最終）

- 上の 4 つ。内容と確かめ方は同じ。

## 実装者メモ（round 8）

対象 head: 373dd5298491ca22be61656ea6ca188247bb50b5

1. 詰まった箇所: 手順 9「修正依頼」: round 7 の approve と Draft 解除の後、必須チェックの static が `error[yanked]: detected yanked crate (try cargo update -p owned_ttf_parser)` で失敗した。今の木で `mise run deny-check` は終了コード 1、`scripts/red-check origin/main -- mise run deny-check` も終了コード 1 で、どちらも `owned_ttf_parser 0.25.1` が `ab_glyph 0.2.32` 経由で入る同じ失敗だった。この PR のそれまでの差分は `docs/worklogs/` だけだったため、main 側の既存問題と切り分けた。`cargo update -p owned_ttf_parser` は 0.25.3 を選んだが、crate の差分で `PreParsedSubtables.face` が公開フィールドではなくなり、`ab_glyph` 0.2.32 がそのフィールドを直接参照していることを確認した。crates.io では 0.25.3 に続いて `ab_glyph` 0.2.33 が公開され、その changelog は `owned_ttf_parser` の下限を 0.25.3 に上げた版だった。`cargo update -p ab_glyph` も行い、`Cargo.lock` の差分は 2 クレートの version と checksum の 8 行に収まった。`TMPDIR=/dev/shm/pelway-1129-tmp mise run verify` は終了コード 0（実時間 6 分 43.55 秒）。`grep -nE 'FAIL|ERROR' .pelway-verify/resume-1121/verify-ci-fix.log` は該当行なしだった。
2. 曖昧だった文: 「変更が Cargo.lock の更新程度に収まり pr-size 等の関門を壊さないなら、修正して push」（見張りからの継続指示）
3. 仮定と解釈: `owned_ttf_parser` だけでなく `ab_glyph` も要る更新でも、`Cargo.lock` の差分がこの 2 クレートに限られるなら「Cargo.lock の更新程度」と解釈した。0.25.0 と 0.25.1 はどちらも yank 済みで、`ab_glyph` 0.2.33 は 0.25.3 を下限にするため、yank されていない古い版へ戻す選択肢は取らなかった。公開から間もない版なので、そのまま信用せず、`.cargo_vcs_info.json` の commit（`owned_ttf_parser` は 74ba37b4fedac573f78982e83ed434c9121a82fe、`ab_glyph` は 91b8e46a772ee99fc05427eb9f45b4a8a7a674c3）が上流タグと一致すること、crate の `src/` と `Cargo.toml.orig` が上流タグの内容と一致すること、`src/` の差分に `std::process`・ネットワーク・ファイル書き込みなどの追加が無いことを確認した。`owned_ttf_parser` の実質的な差分は `face` を非公開にして `face()` と `into_face()` を足す変更、`ab_glyph` の実質的な差分はそのアクセサに合わせる変更と `use` 宣言の並び替えだった。永続の退行試験は足さず、外部の yank 状態を検査する既存の `mise run deny-check` をこの修正の確認に使う形にした。選ばなかった解釈は、`deny.toml` に例外を足すこと、公開から日数の浅い版を一切使わず main 側修正待ちにすること、依存の更新を別 Issue に回すこと。
4. 足りなかった情報・検証手段: 上流が 0.25.0 と 0.25.1 を yank した理由の一次情報。crate の差分からは、公開フィールドが自己参照の構造を外部から崩せる状態を直した可能性は読めたが、上流の説明は確認できなかった。
5. 改善案: `docs/agents/implement-issue-details.md` の「巡回から定型の指示を受けたとき」に「必須チェックの yank されたクレートの失敗では、main で再現するかを切り分け、公開直後の修正版を使うときは上流タグと crate 内容の対応・依存側の互換版・lock 差分の範囲を確かめる」を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9 を参照）、`write-pull-request`、`ja-text-communication`、`diagnosing-bugs`、外部スキル `ax`
