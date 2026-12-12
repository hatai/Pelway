# Issue #486（競合調査: Switch AI）の調査

Issue #486 は不具合の報告ではなく、未着手の文書作成の依頼である。求められる `docs/competitors/switch.md` は main にも他の remote branch にも存在せず、#486 を扱う PR・ブランチ・重複する Issue は無い。修正のための起票は不要で、#486 をそのまま `implement-issue` に渡せばよい。実装の前に人間の判断が要る点が 3 つある（「未解決の問い」）。

調査は 2026-12-02 の 23 時台（JST）に、skill `investigate-bug` の手順 1〜5 に沿って行った。#486 が不具合ではないため、手順のうち「誤っている行」を特定する部分は当てはまらない（「根本原因」）。

## 報告の読み取り

- 期待: Issue #486 の受け入れ条件のとおり、`docs/competitors/switch.md` がある（冒頭に確認日 2026-11-19 JST、概要表 6 行、機能表の各行に commit `74e10ff` 固定の出典 URL、「サイトの宣伝と実装の食い違い」の節に 3 点）。`docs/competitors.md` の一覧に Switch の行がある。
- 実際: `docs/competitors/switch.md` が存在しない。`docs/competitors.md` に Switch の行が無い。
- 対象: リポジトリ hatai/Pelway の文書（`docs/competitors/` と `docs/competitors.md`）。報告者は hatai（Issue の OWNER）。
- 場所: リポジトリの文書。画面・API・コマンドは関わらない。
- 版: Issue の本文に版の記載は無い。調査時点の `origin/main` は `3a1c74049688b975293b80fbebaa6d377bd0c4ec`（2026-12-02 に fetch したあと）。作業ブランチ `agent/investigate-switch-ai` の起点は `2985f09645eaeae53d3f9c8382eaa88e377ba628` で、`origin/main` との差は 2 commit（#865・#872）だが、`docs/competitors` と `docs/competitors.md` に差は無い。
- 時刻: Issue の作成は 2026-11-19 08:25:55Z（17:25:55 JST）。調査は 2026-12-02 の 23 時台（JST）。
- 頻度: 毎回。ファイルが無い状態であり、断続的に起こる事象ではない。どの版でも結果は同じである（「再現」）。
- 回帰か: いいえ。`git log --all --oneline -- docs/competitors/switch.md` が出力しないため、このファイルは一度も作られていない。
- 最後に動いた版: 該当なし。
- 重さ: 軽い。文書の欠落であり、既存の機能も作業も妨げない。Issue 本文はこの文書を「後続の Issue が参照する根拠」と位置づけているが、題名から後続に当たる #488・#489・#490 はこの文書を参照せずに merged 済みである（「証拠」の 5 番）。

## 症状

Issue #486 が求める競合調査の文書 `docs/competitors/switch.md` と、`docs/competitors.md` の Switch の行が、main に存在しない。

## 修正済みか

該当なし。修正も対応中の PR も無い（「再現」の 3〜5 番）。`docs/worklogs/bugs/` にある過去の調査 3 件（`agent-watch-not-running`、`orphaned-impl-threads`、`verify-flaky-script-tests`）に同じ症状は無い。

## 再現

HEAD `2985f096` と `origin/main` `3a1c7404` で、受け入れ条件の確かめ方をそのまま実行した。すべて「未達」になった。

1. `ls docs/competitors/` → 19 ファイル（`bullpen.md` から `teams-copilot.md` まで）。`switch.md` は無い。
2. `grep -c -i 'switch' docs/competitors.md` → `0`
3. `git ls-tree --name-only origin/main docs/competitors/ | grep -i switch` → 出力なし（終了コード 1）。`git log --oneline origin/main -- docs/competitors/switch.md` → 出力なし。
4. `scripts/agent-gh dev git ls-remote --heads origin 'refs/heads/*486*' 'refs/heads/*switch*' 'refs/heads/agent/investigate-*'` → `agent/investigate-legacy-assignment-rows` と `agent/investigate-sandbox-host-exec-paths` の 2 行だけ（ほかの調査のブランチ）。`486`・`switch` を含むブランチは無い。
5. `scripts/agent-gh dev pr list --state all --search "switch"` → 12 件。すべて日本語・英語の切り替え（locale switch）など、Switch AI と無関係な PR だった。`scripts/agent-gh dev pr list --state all --search "486"` → 5 件。#486 に紐づくものは無い。`scripts/agent-gh dev issue list --state all --search "Switch"` → 題名が Switch AI のものは #486 だけ。

失敗する試験は書いていない。文書の有無は上のコマンドで確定し、コードの経路は関わらないため。

## 根本原因

欠陥ではない。誤っている行は存在しない。#486 は 2026-11-19 に起票された文書作成の依頼で、着手する PR が一度も作られていない。Issue のラベルは `documentation` と `ready-for-agent` の 2 つで、`agent:working`（誰かが着手している印）は付いていない。

トリガー（きっかけ）と原因の区別は当てはまらない。状態は「まだ誰も書いていない」だけである。

### 証拠

1. 上の「再現」1〜5。
2. 手本となる `docs/competitors/buzz.md` は 123 行で、節は「概要」「機能」「UI/UX」「技術」「Pelwayとの比較［提案］」「未確認事項」「出典」。概要表の行は「提供元」「公式URL」「製品の説明」「提供段階」「ライセンス」「価格」の 6 行で、Issue の受け入れ条件（6 行）と一致する。Issue が引く commit `87821f33b2aea566aba98916bd06dba2891dc42f` は存在する。`buzz.md` の変更履歴は `a51aa6d4`（作成）の 1 commit だけ。
3. Issue の出典の到達性（2026-12-02 の 23 時台 JST、curl で取得）:
   - `https://raw.githubusercontent.com/sandbox-quantum/switch/74e10ff51b58ba4cc222580e74155a6359bd15fa/README.md` → HTTP 200（261 行）。L145 は "Not a messaging app" で始まる行。L147 に Switch Cloud の "Coming soon" のバッジがある。
   - 同じ commit の `LICENSE` → HTTP 200（230 行）。L1 は "Software: Agent Switch"、L2 は "Copyright (c) 2026 SB Technology, Inc. dba SandboxAQ"。L4〜L6 は、Apache 2.0 License に "Commons Clause" の条件を付けており、その条件は元の版から改変されていると説明している。
   - 同じ commit の `CLAUDE.md` → HTTP 200（242 行）。L31 は `console/` を Electron の desktop app と説明する行。
   - `https://www.switchagents.ai/` → HTTP 200。`https://github.com/sandbox-quantum/switch-trust-cli` → HTTP 200。
   - 競合分析の Page（`https://cursor.com/canvas/store-c679acd1-6404-40c3-a071-eb9872de5b02/7637b5f6-f4f8-45c2-b21f-234987ea5f49`）→ HTTP 403。`authenticator.cursor.sh`（ログイン画面）への転送になった。
4. Issue が挙げる事実（"Not a messaging app"、Apache 2.0＋改変版 Commons Clause、Electron）は、上の 3 行で裏付けられた。
5. `grep -rn -i -E 'competitors/switch|switch\.md|switchagents|Switch Rooms|Switch AI|sandbox-quantum|SandboxAQ' --include='*.md' --include='*.toml' .` → 0 件（HEAD `2985f096`）。Issue #488（PR #496）、#489（PR #498）、#490（PR #497）はいずれも MERGED だが、`docs/competitors/switch.md` を参照していない。#487 は OPEN。

### 確認していないこと

- 「サイトの宣伝と実装の食い違い」の 3 点（Cloud が coming soon・呼び出し後の検査が未実装・承認の記録が監査に入らない）。これらは Page の所見で、Switch のコードは読んでいない。README L147 の "Coming soon" のバッジだけを確認した。
- Page の内容（要ログインのため読めない）。
- Issue が「後続の Issue」と呼ぶものと #487〜#490 の対応。題名（能力定義・表示名・監査）から判断した。

## 脆弱性の疑い

原因は文書の未作成であり、「権限の無い人が他人のデータを読める・変えられる」「認証・認可を迂回できる」「秘密が漏れる」の 3 つに触れない。判断はしていない。

## 同じ欠陥が他の場所に無いか

`docs/competitors.md` がリンクする 19 文書はすべて存在する（`docs/competitors.md` 内の `competitors/*.md` のリンク 19 件を `ls` で確認。欠落 0）。

## 修正案

新しい Issue は起票しない。Issue #486 を `implement-issue` に渡して、受け入れ条件どおりに実装する。

- `docs/competitors/switch.md` を `docs/competitors/buzz.md` と同じ節構成で新規に作る。
- `docs/competitors.md` の「サービス別の比較ドキュメント」の表に行を足す。
- Switch のライセンス（Apache 2.0＋改変版 Commons Clause）のため、Issue の指示どおりコードは写さず、ファイル名と行の参照だけを出典に書く。

リファクタリングは不要。

## 未解決の問い

1. **Page をだれが読むか。** 主資料の競合分析の Page は要ログインで、実装担当のエージェントは読めない。hatai が Page の内容を Issue に貼るか、公開資料（Switch の公開リポジトリ `74e10ff`・公式サイト・`switch-trust-cli`）だけから書くか。
2. **確認日の書き方。** 受け入れ条件は「冒頭に確認日 2026-11-19（JST）」で固定している。実装担当が別の日に公開資料を読み直す場合、確認日を 2026-11-19 のままにするか、読み直した日を併記するか。
3. **一覧のどちらの行に足すか。** `docs/competitors.md` の表は「既存チャットと個人・実行型エージェント」と「共有チャット・業務workspace」の 2 区分である。Switch は既存チャットに AI を中継する製品で、どちらにも属さない。

## 付帯所見（Issue #486 の外）

`scripts/agent-gh` が、実際の原因と違う案内を出す。新しい worktree では mise が `mise.toml` を信頼しておらず、mise の shim 経由の `fnox` が起動時点で失敗する。`scripts/agent-gh:234` は fnox の stderr を捨てているため、`scripts/agent-gh:235` の「fnox.toml から PELWAY_DEV_APP_ID を取れません（scripts/setup/agent-accounts.sh で登録する）」と出る。fnox.toml には値があり、登録は不要である。

```
$ fnox -c ~/.config/pelway-agent/fnox.toml get PELWAY_DEV_APP_ID
mise ERROR error parsing config file: ~/.t3/worktrees/Pelway/agent-investigate-switc-98bc19db72eb3a22/mise.toml
mise ERROR Config files in ~/.t3/worktrees/Pelway/agent-investigate-switc-98bc19db72eb3a22/mise.toml are not trusted.
Trust them with `mise trust`. See https://mise.jdx.dev/cli/trust.html for more information.
```

`MISE_TRUSTED_CONFIG_PATHS="$PWD/mise.toml"` をコマンドごとに付けると通った（`mise trust` は実行していない。mise の状態に記録を残さないため）。`docs/dev-environment.md:745` は sandbox 内で `scripts/agent-gh dev api /rate_limit` が成功することを確認手順に挙げるが、この前提には触れていない。

## 試行（開始手順の様式）の記録

- 起動時の版: `git rev-parse HEAD` = `2985f09645eaeae53d3f9c8382eaa88e377ba628`
- 読んだ文書: `.agents/skills/investigate-bug/SKILL.md`（skill ツールで全文）、`docs/agents/investigate-bug-details.md`（手順 3 の前に読んだ。読む条件には当たらなかった）、`docs/agents/start-procedure-format.md`、`docs/agents/principles.md`、`docs/agents/triage-labels.md`、`.agents/skills/write-pull-request/SKILL.md`、`docs/dev-environment.md`（704〜759 行）。外部スキル（`rust-testing`・`m07-concurrency`・`supabase-postgres-best-practices`・`sqlx-postgres`・`security-review`）は、読む条件に当たらないため読んでいない。
- 様式から外れた点 1: `docs/agents/principles.md` を開始時に読まず、Issue #486 のコメント（試行の割り当て）を読んだあとに読んだ。割り当ては指示文に書かれておらず、Issue のコメントで知ったため。
- 様式から外れた点 2: skill の骨格だけを読むところを、SKILL.md 全文を読んだ（skill ツールは部分読み込みに対応しない）。
- 様式から外れた点 3: 手順を todo に写していない。この実行環境（OpenCode）に todo の道具が無いため。
- 開始時のつまずき: `scripts/agent-gh` が終了コード 3 で止まり、Issue を読めなかった（「付帯所見」）。sandbox の外へ出る手段は使っていない。
- 題材: 競合調査の Issue であり、不具合ではない。手順 1 の「期待」「実際」「頻度」「回帰か」は受け入れ条件と文書の有無に読み替えた。手順 4 の「誤っている行」は当てはまらない。

## 使ったスキル

`investigate-bug`、`ja-text-communication`、`write-pull-request`。
