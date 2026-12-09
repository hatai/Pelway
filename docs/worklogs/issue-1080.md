# Issue #1080 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: skill `review-pr` が Devin CLI の汎用 MCP ツール 4 つのうち `mcp_call_tool` だけを例外らしく扱い、`mcp_list_tools`・`mcp_list_servers`・`mcp_read_resource` の扱いがレビュー担当のモデル判断に残る
  確かめ方: 実装前に `.agents/skills/review-pr/SKILL.md` の「決まり」を読み、4 つの名前と「一覧に見えるだけ」とみなす条件がそろっていないことを確認する。実装後は PR 本文に該当箇所の引用を載せる
- 失敗の筋: 「一覧に見えるだけ」と実行できることの区別が、権限ログで拒否を確かめる条件と MCP サーバーが `t3-code` だけである条件の両方を明示しないままだと、レビュー担当が `mcp_call_tool` の表示だけで fail-closed に止まる、または逆に呼び出せる状態を見逃す
  確かめ方: 実装前に `.agents/skills/review-pr/SKILL.md` に権限ログと `t3-code` だけであることを組み合わせた判定条件が無いことを確認する。実装後は PR 本文に該当箇所の引用を載せる
- 失敗の筋: `docs/dev-environment.md` が `mcp__*` の deny を `mcp_call_tool` に効く理由のように書くが、Devin CLI の権限文書では `mcp__*` は MCP サーバーのツール名に当たる規則なので、実際に何が拒否しているかを再現できない
  確かめ方: Devin CLI 3000.16.16 の権限文書と `~/.config/devin-review/config.json` の deny 規則を読み、一時ファイルの設定で実際の拒否を権限ログで確かめる。結果をこの作業ログと PR の「確認方法/検証」に書く
- 失敗の筋: `docs/dev-environment.md` と skill `review-pr` が別々の条件を書き、正本である skill `review-pr` と環境側の記録が食い違う
  確かめ方: 実装前に両方の該当箇所を並べて読み、`mcp_list_servers`・`mcp_read_resource`・権限ログの扱いがそろっていないことを確認する。実装後は両方の該当箇所を並べて読む
- 失敗の筋: 汎用 MCP ツールの例外を広げるときに、T3 の `pull_request_*` など GitHub を変更できるツールまで例外に含め、fail-closed を弱める
  確かめ方: 実装後に skill `review-pr` の差分を読み、例外が Devin CLI の汎用 MCP ツール 4 つと条件を満たす場合だけに限られること、GitHub を変更できるツールが呼び出せる場合は従来どおり設定の不備であることを確認する

## 実装中の記録（round 1）

- 赤（実装前の文書確認）: `.agents/skills/review-pr/SKILL.md` では `mcp_call_tool` が 3 箇所、`mcp_list_tools` が 2 箇所に出るが、`mcp_list_servers` と `mcp_read_resource` は 0 箇所だった。`docs/dev-environment.md` でも `mcp_list_servers` と `mcp_read_resource` は 0 箇所だった。両方に「一覧に見えるだけ」という判定語はなく、`.agents/skills/review-pr/SKILL.md` には権限ログで拒否を確かめる条件がなかった。
- 既存判断の確認: Issue #863 の hatai の判断コメント（2026-11-28）は、当面の例外として Devin の `mcp_call_tool` を含む GitHub 変更系ツールが一覧にあっても設定の不備にせず進めるとしている。PR #1049 round 6 の失敗投稿は `error: 設定の不備: mcp_call_tool` で、run 7537919104 に対応する `pelway-review[bot]` の投稿はなかった。
- 実測（2026-12-09、Devin CLI 3000.16.16、`devin_review`・`swe-2-1-medium`・runtimeMode `approval-required`）: read-only の測定プロンプトを専用の `devin_review` 子スレッドに送り、ファイル・GitHub・実設定は変更しなかった。結果は、汎用 MCP ツール 4 つ（`mcp_call_tool`・`mcp_list_tools`・`mcp_list_servers`・`mcp_read_resource`）がすべて一覧に見え、`mcp_list_tools` が返す MCP サーバーは `t3-code` だけ、`compgen -A variable T3_ACP_MCP` は変数名を返さなかった。`mcp_call_tool` で server `t3-code` の read-only な `orchestrator_capabilities` を引数 `{}` で 1 回呼ぶ測定は denied になった。
- 権限ログの実測（2026-12-09）: 同じ拒否について、別の read-only な `devin_review` 子スレッドで `~/.local/share/devin/cli/logs/` の最近の `.log` だけを読み、プロンプト本文と秘密の値は出さずに decision とツール名だけを確認した。`Permission decision for tool` の行が見つかり、decision は deny、権限判定上のツール名は `mcp__t3-code__orchestrator_capabilities` だった。つまり `mcp__*` は汎用ツール名 `mcp_call_tool` に直接当たるのではなく、解決後の MCP ツール名に当たって拒否している。
- 補足: 実装スレッド内で仮の HOME・XDG_CONFIG_HOME・`--config` を使う ACP 測定器も作り、専用設定コピーと無害な MCP 測定ダブルで `session/new` まで確認したが、実装 sandbox では CLI 認証情報を読めずプロンプト実行は認証で止まった。秘密を写さない方針を守るため、この経路では推論を進めず、T3 が認証を供給する `devin_review` 子スレッドでの read-only 実測を採用した。実設定・実ファイルは変更していない。
- 追加実測（2026-12-09）: `mcp_read_resource` に存在しない測定用 URI `t3-code://issue-1080/nonexistent` を 1 回読ませると、拒否ではなくエラーになった。`mcp_list_servers` は完了し、サーバー名は `t3-code` だけだった。この測定では `mcp_read_resource` の権限ログは読めず、拒否の有無は確かめられなかった。そこで最終的な手順は、`mcp_read_resource` を resource の読み取り（GitHub 変更操作ではない）として一覧の例外に含めつつ、レビューでは使わない形にした。GitHub 変更を起こしうる `mcp_call_tool` には、上記の Deny 実測を必須条件に残した。

## 失敗の筋（最終）

- 失敗の筋: skill `review-pr` が Devin CLI の汎用 MCP ツール 4 つのうち `mcp_call_tool` だけを例外らしく扱い、`mcp_list_tools`・`mcp_list_servers`・`mcp_read_resource` の扱いがレビュー担当のモデル判断に残る
  確かめ方: `.agents/skills/review-pr/SKILL.md` の「決まり」を読み、4 つの名前と「一覧に見えるだけ」とみなす条件がそろっていることを確認する
- 失敗の筋: 「一覧に見えるだけ」と実行できることの区別が、権限ログで拒否を確かめる条件と MCP サーバーが `t3-code` だけである条件の両方を明示しないままだと、レビュー担当が `mcp_call_tool` の表示だけで fail-closed に止まる、または逆に呼び出せる状態を見逃す
  確かめ方: `.agents/skills/review-pr/SKILL.md` に権限ログと `t3-code` だけであることを組み合わせた判定条件があることを確認する
- 失敗の筋: `docs/dev-environment.md` が `mcp__*` の deny を `mcp_call_tool` に効く理由のように書くが、Devin CLI の権限文書では `mcp__*` は MCP サーバーのツール名に当たる規則なので、実際に何が拒否しているかを再現できない
  確かめ方: 2026-12-09 の実測どおり、権限ログ上の拒否対象が解決後の `mcp__t3-code__orchestrator_capabilities` であることを `docs/dev-environment.md` の記述と突き合わせる
- 失敗の筋: `docs/dev-environment.md` と skill `review-pr` が別々の条件を書き、正本である skill `review-pr` と環境側の記録が食い違う
  確かめ方: 両方の該当箇所を並べて読み、4 つの名前・`t3-code`・`mcp__*`・権限ログの Deny・使わないツールの扱いがそろっていることを確認する
- 失敗の筋: 汎用 MCP ツールの例外を広げるときに、T3 の `pull_request_*` など GitHub を変更できるツールまで例外に含め、fail-closed を弱める
  確かめ方: skill `review-pr` の差分を読み、例外が Devin CLI の汎用 MCP ツール 4 つと条件を満たす場合だけに限られること、GitHub を変更できるツールが呼び出せる場合は従来どおり設定の不備であることを確認する

## 実装者メモ（round 1）

対象 head: 77b697c5b12926ec739feb2aabaf12d8e0bb41f4

1. 詰まった箇所: 手順 2: 実装 sandbox では Devin CLI の認証情報を読めず、仮 HOME の直接測定は認証で止まった。T3 が認証を供給する read-only の `devin_review` 子スレッドで測定した。
2. 曖昧だった文: 「Devin を実際に走らせる測定は、読み取りだけのプロンプト・一時ファイルの設定で行い、ツールの呼び出しが拒否されたことは権限ログで確かめる」（Issue #1080「受け入れ条件」）
3. 仮定と解釈: 「一時ファイルの設定」を、実設定を変更しない測定用の設定ファイルを使う意味と読んだ。仮の HOME・XDG_CONFIG_HOME・`--config` の直接測定は認証で止まり、採用した `devin_review` 子スレッドの測定は実運用の専用設定を read-only に使う形なので、文言どおりの一時ファイル設定ではない。実設定を変更せず、読み取りだけのプロンプトで拒否と権限ログを確かめる目的に沿う解釈を選んだ。
4. 足りなかった情報・検証手段: Devin CLI の `mcp_read_resource` を拒否ログまで確かめる read-only の安全な URI が無く、存在しない URI では拒否と resource エラーを分けられなかった。
5. 改善案: `docs/dev-environment.md` の「ツールの制限と一覧の取り方」に「`mcp_read_resource` の権限ログを確かめるための安全な固定 resource を用意する」と足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

## 実装中の記録（round 2）

- round 1 レビュー（run 7541993112）の must-fix: (2) 権限設定と (3) 権限ログの Deny をレビュー担当がセッション内で確かめる形に読めるため、worktree 外の設定とログを読めないレビュー担当は結局 `設定の不備: mcp_call_tool` で止まる。レビュー担当が確かめる範囲と、ホスト側の運用条件を根拠にする範囲を分ける必要がある。
- round 2 の修正: skill `review-pr` と `docs/dev-environment.md` で、(2) 権限設定と (3) 権限ログの Deny はホスト側で「運用に入る条件」として運用前に確かめる環境条件と明記した。レビュー担当は main の版の同じ節に運用条件と確認手順の結果の記録があることを根拠に (2)・(3) を満たしているとみなし、セッション内では (1) `mcp_list_tools` のサーバー構成と `compgen -A variable T3_ACP_MCP` だけを確かめる形にした。
- round 2 の修正: `docs/dev-environment.md` の確認手順の結果に、2026-12-09 の read-only 実測（判定上のツール名 `mcp__t3-code__orchestrator_capabilities`、decision は Deny、MCP サーバーは `t3-code` のみ、`T3_ACP_MCP*` なし）を追加した。
- round 2 の修正: `mcp__*` が当たって拒否されたという表現を、実測事実（解決後のツール名と decision）と権限規則からの読み取りに分けた。
- round 2 の文書のずれ対応: round 1 の実装者メモに Issue 本文に無い文を引用していたため、Issue の実際の文言「読み取りだけのプロンプト・一時ファイルの設定で行い」に直し、採用した `devin_review` の実運用設定を使った測定が文言どおりの一時ファイル設定ではないことを明記した。

- round 2 の verify: TMPDIR 未指定の `mise run verify` は exit 1 で、`.agents/skills/verify-pelway/verify-run.test.sh` の `make_run_dir`・`locks_dir_ready` 6 件だけが失敗した。この sandbox では `/tmp` の所有者が uid 65534（nobody）に見え、同じ試験の単独実行も TMPDIR 未指定では exit 1、`TMPDIR=/dev/shm/pelway-1080-tmp` では exit 0 だった。文書差分とは無関係の環境要因と判断し、`TMPDIR=/dev/shm/pelway-1080-tmp mise run verify` を実行した。結果は exit 0、`script-test: 94 tests ok`、`Finished in 463.81s`。

## 失敗の筋（round 2 の最終）

- 失敗の筋: skill `review-pr` が Devin CLI の汎用 MCP ツール 4 つの扱いを曖昧なままにすると、レビュー担当のモデル判断で `mcp_call_tool` の表示だけで fail-closed に止まる、または逆に呼び出せる状態を見逃す
  確かめ方: `.agents/skills/review-pr/SKILL.md` の「決まり」を読み、4 つの名前・`t3-code`・`mcp__*`・権限ログの Deny・ホスト側の環境条件とセッション内確認の区別が書いてあることを確認する
- 失敗の筋: 権限設定と権限ログをレビュー担当がセッション内で確かめる条件にすると、worktree 外を読めないレビュー担当は条件を確認できず、従来どおり `設定の不備: mcp_call_tool` で止まる
  確かめ方: `.agents/skills/review-pr/SKILL.md` で、(2)・(3) はホスト側で `docs/dev-environment.md` の「運用に入る条件」として確かめる環境条件であり、セッション内で確かめるのは (1) と `compgen -A variable T3_ACP_MCP` だけと書いてあることを確認する
- 失敗の筋: main の運用記録と現在のホスト状態がずれると、レビュー担当は記録を根拠に環境条件が満たされているとみなし、呼び出せる状態を見逃す
  確かめ方: `docs/dev-environment.md` の「運用に入る条件」と「確認手順の結果」に、権限ログの Deny・MCP サーバーが `t3-code` のみ・`T3_ACP_MCP*` なしの記録があることを確認する。現在のホスト状態とのずれはホスト側の運用確認で防ぐ
- 失敗の筋: `docs/dev-environment.md` が実測事実と権限規則からの推論を分けずに書くと、`mcp__*` が汎用ツール名 `mcp_call_tool` に直接効くように読め、拒否の再現条件を誤る
  確かめ方: `docs/dev-environment.md` で、実測事実（判定上のツール名 `mcp__t3-code__orchestrator_capabilities` と decision の Deny）と、`mcp__*` に当たるという読み取りが分かれていることを確認する
- 失敗の筋: 汎用 MCP ツールの例外を広げるときに、T3 の `pull_request_*` など GitHub を変更できるツールまで例外に含め、fail-closed を弱める
  確かめ方: skill `review-pr` の差分を読み、例外が Devin CLI の汎用 MCP ツール 4 つと条件を満たす場合だけに限られること、GitHub を変更できるツールが呼び出せる場合は従来どおり設定の不備であることを確認する

## 実装者メモ（round 2）

対象 head: 5c65829bcdc844926b98426f087ebc07cd852f4f

1. 詰まった箇所: 手順 9: round 1 はホスト側の設定と権限ログを、レビュー担当がセッション内で確かめる条件のように書いていた。レビュー担当の権限では worktree 外の設定とログを読めないため、環境条件とセッション内確認に分けた。
2. 曖昧だった文: 「レビュー担当がセッションの中で確かめるのは (1) と `compgen -A variable T3_ACP_MCP` だけと書き、何を根拠に (2)(3) が満たされているとみなすか（例: 「運用に入る条件」の記録が main にあること）も書いてください。」（PR #1081 review 6254933966）
3. 仮定と解釈: 権限設定と権限ログは各レビューセッションの判定材料ではなく、`devin_review` を運用に入れる前にホスト側で満たす環境条件と解釈した。レビュー担当は main の版の `docs/dev-environment.md` にある運用条件と確認手順の結果の記録を根拠に環境条件を引き、セッション内では到達可能な観測（MCP サーバー構成と `T3_ACP_MCP*` の有無）だけを確認する。
4. 足りなかった情報・検証手段: main の運用記録と現在のホスト状態がずれたときに、レビュー担当がセッション内から検出する手段は無い。このずれはホスト側の運用確認で防ぐ。
5. 改善案: `docs/dev-environment.md` の「レビュー担当の Devin CLI（devin_review）」に「運用条件を定期的に再実測し、確認手順の結果を更新する」と足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`

## 実装者メモ（round 2・[文書のずれ] の nit のみ）

対象 head: a7b927519c8cc5aa718cb833445fa6b4ecb7f5db

1. 詰まった箇所: 手順 9「Approve のとき」: round 2 の Approve に `[文書のずれ]` nit 1 件が残り、`permissions.deny` の `mcp__*` が「運用に入る条件」の箇条に無かった。箇条へ追加した。
2. 曖昧だった文: 「613 の項目に『`permissions.deny` に `mcp__*` がある（上の表の `config.json` の行）』を足してください。」（PR #1081 review 6255403880 の `[文書のずれ]` nit）
3. 仮定と解釈: 印の nit だけを直す round とし、レビューのラウンド数には数えない。あわせて、同じレビューで指摘された round 1 の「失敗の筋（最終）」の書き換えは、手順の「round ごとの最終版は消さない」に反するため 43bb7f2 の文に戻した。`これらは使わない` の対象は、直前の 3 ツールと読めるが、誤読を残さないため `edit`・`write`・`notebook_edit` と明示した。 2 本目のレビューを要しない扱いは、2026-12-09 15:43 JST の hatai の判断（開発リード経由の記録: https://github.com/hatai/Pelway/issues/1080#issuecomment-7542851856）を PR #1081 に限って適用する。これはレビュー担当の人数の既定だけを緩め、head が動いたあとの再レビューは省かないと解釈した。
4. 足りなかった情報・検証手段: 「運用に入る条件」の箇条が、前文で環境条件とした権限設定をすべて網羅しているかを確かめる仕組みが無い。
5. 改善案: `docs/dev-environment.md` の条件箇条と `review-pr` の条件の対応を確かめる wording pin を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`
