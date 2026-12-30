# AI 開発チームの運用仕様

指揮役（正本は Grok Bot）・T3 Code・opencode・Devin CLI・Codex・Claude で組む開発チームの運用ルール。人間の手間を最小にし、品質を保ち、指揮役のトークン消費を抑えることを目的とする。この文書は体制の正本で、共有の不変ポリシー・fleet 外の参加名義の正本は `agent-team.policy.toml`、マシンごとの使える担当・provider インスタンス名（implement/investigate）・モデル・同時数の上限・優先順位は追跡しない `agent-team.toml`（テンプレートは `agent-team.toml.example`）に置く。イベントごとの対応は `docs/agents/grokbot-runbook.md`、指揮役の判断の手順は skill `command-team` に置く。

この文書の記述、手順書、skill のどれかが AGENTS.md「Hard rules」の「Agent workflow」と食い違うときは、AGENTS.md を優先する。

## 役割と GitHub 上の名義

| 役割 | 実体 |
|---|---|
| 人間 | タスクを定義し、方針を決める。開発・レビュー・マージもできる |
| 指揮 | Grok Bot（クラウド）。動かないときは人間が指名したエージェントが代行する（runbook の「代行」）。T3 Connect 経由の MCP で動く |
| 実装 | T3 スレッド・opencode・Devin CLI・Claude（共有ポリシーは `agent-team.policy.toml`、マシン設定は `agent-team.toml` の `[agents]`） |
| レビュー | PR の作成者が委託する AI のレビュー担当（通常は 1 人。2 人にする PR と、担当に数えない自動レビューは AGENTS.md「Hard rules」の「Agent workflow」） |

GitHub の操作は、人もエージェントも、その環境でログインしている普通の `gh` と `git` で行う。専用のラッパー、役割ごとの bot 名義、コミットの再署名は要らない。個人の環境では、T3 Code で指揮役・実装担当・レビュー担当・QA 担当のスレッドが分かれているワークフローのときだけ、コメントと approve に役割ごとの bot 名義を使ってもよい（条件の正本は `AGENTS.md`「Hard rules」の「GitHub access」）。プロバイダー自身の sandbox のために `gh` が通信できないエージェントの例外も、同じ節に従う。普通の `gh` では人の操作とエージェントの操作が GitHub 上で同じ名義になるため、エージェントは人の判断を、その人が文言か選択肢を明示的に選んだときだけ書く。

役割の変更は、同じ主体への役割の追加として行わない。担当を変える必要があるとき（調査から実装への引き渡しなど）は、別の担当への割り当て替えとして扱う。

人間が通常の運用で必ず直接行うのは次の 3 つだけ。1 の `ready-for-agent` の付与と 3 は日常の判断者が行う。日常の判断者と hatai に残す判断は AGENTS.md「Hard rules」の「Agent workflow」が正本。これらとは別に、hard rule または個別の Issue が hatai の判断とする例外決定は hatai が行う。

1. タスク定義: Issue Form `agent-task` で Issue を書き、`ready-for-agent` を付ける（GitHub Projects のボードの Backlog に載る）
2. 処理の合図: ボードで、処理してよい Issue のカードを Backlog から Todo へ動かし、作業を任せる指揮役の持ち主を担当者（assignee）に付ける
3. 人の判断: `needs-human` が付いたときに、その PR や Issue を判断する

それ以外の PR のマージに、人間の許可は要らない。`mise run verify` と `pr-size` が通り、必要な数の担当のレビュー結果のコメントがあり、指摘の扱いが済んだら、PR の作成者か、作成者が任せたエージェントが自分で判断して投入する（「マージキュー」参照）。

## タスクの入口と流れ

タスクは 4 つの入口のどれかで始まり、どの入口も起票後は同じ流れ（起票 → 実装 → レビュー → マージ）に合流する。入口B と入口C では、起票の前に調査の段階が入る。

| 入口 | 対象 | 始まり |
|---|---|---|
| A: 通常の開発 | 機能追加・改善・原因が分かっている修正 | 人間が skill `write-issue` で起票し `ready-for-agent` を付ける（ボードの Backlog に載る）。人間がカードを Todo へ動かすと処理が始まる |
| B: バグ・インシデント | 原因が未理解のバグ・インシデントの報告 | 指揮役が調査スレッド（skill `investigate-bug`）を立てる |
| C: 定期検出 | nightly 検証と eval ケースの自動検出 | 検出された異常の報告を入口B と同じ扱いにする |
| D: 週次の棚卸し | 長命 PR の棚卸しと作業ログの定期キュレーション | 指揮役が週 1 回棚卸し Issue を起票して棚卸し担当スレッドを立てる（`ready-for-agent` は付けずボードにも載せない。`docs/agents/command-team-details.md`「週次: 長命 PR の棚卸し」） |

入口の対象範囲:

- 原因が分かっている修正、既存 Issue への修正依頼、実装中に見つかったバグは、入口A（通常の起票）で扱う。調査スレッドを立てない
- 入口C は自動検出が有効になった後の入口で、有効になるまでは異常の報告を受けた時点で入口B と同じ扱いにする

### 入口A（通常の開発）の流れ

1. `ready-for-agent` の付いた Issue は、ボードの組み込みワークフロー（Auto-add、フィルタ `is:issue label:ready-for-agent`）で Backlog に載る。人間がカードを Backlog から Todo へ動かしたものが処理対象になる（Todo が処理の待ち行列を兼ねる）
2. 指揮役は巡回で、ボードの Todo のカードを並び順に読み、`ready-for-agent` が付き、担当者が自分の GitHub アカウント 1 人だけのものから順に `agent:working` を付けて実装スレッドへ割り当てる（`ready-for-agent` は着手後も Issue が閉じるまで外さない。巡回の手順は runbook の「ボードと巡回」）
3. 実装スレッドは skill `implement-issue` に従い、ブランチ `agent/<issue番号>-<slug>` に push し、Draft PR（本文に `Closes #<issue番号>`）を作る
4. 実装スレッドは、Draft PR では verify.yml のドラフト抑止で必須チェックが `skipping` になるため、CI の完了を待たず、ローカルの verify と pr-size を通した head で自分でレビューを委託する（`delegate_task`）。レビュー担当は指摘に分類を付けて PR のコメントに残す。担当の数は AGENTS.md「Hard rules」の「Agent workflow」に従う
5. PR の作成者は指摘の分類を確かめて決め、「この PR で直す」ものを直して push し、2 回目のレビューを同じ担当に委託する。「別の Issue」に分けたものは 1 件の Issue にまとめる。レビューは 2 回までで、分類の基準・2 回目の範囲・2 回目の後の扱いは AGENTS.md「Hard rules」の「Agent workflow」が正本
6. レビューの指摘の扱いが済んだら、実装担当が自分で `pr ready` で Draft を解除し、終わりの報告をする。人間のレビューの指摘は、指揮役が `t3 thread send` で実装スレッドに伝える
7. 必須チェック（`mise run verify` と `pr-size`）が通ったら、PR の作成者か、作成者が任せたエージェントが Trunk Merge Queue に投入する。画面や動作が変わる PR では、作成者が必要と判断したときに投入の前に動作を確かめる
8. 終わった worktree は pitchfork のデーモン `agent-worktree-prune` が毎時消す（settle されていないスレッドの worktree、生きているプロセスのカレントディレクトリが中にある worktree、最後の変更から 6 時間以内の worktree、追跡ファイルに変更が残っている worktree は残す。残ったものは人間が `mise run agent-worktree-prune` で整理する。ディスクが逼迫したときの指揮役の検知と人間への依頼は `docs/agents/grokbot-runbook.md` の「9. 片付け」）

### 入口B（バグ・インシデント）の調査と起票

1. 指揮役は原因が未理解の報告を受けたら、調査スレッド（skill `investigate-bug`）を立てる。調査スレッドは担当の枠に数える（下の「制約」）
2. 調査スレッドは原因の調査と報告（skill `investigate-bug` の手順 5）までを担い、修正のコードは書かない。報告は `docs/worklogs/bugs/<slug>/report.md` に書き、そのファイルだけの Draft PR（ブランチ `agent/investigate-<slug>`）として残す
3. 指揮役は報告の PR で報告を確認して起票可否を判断し、起票するときは skill `write-issue` で行う（判断の詳細は `docs/agents/command-team-details.md` の「調査（入口B）」）。人間は `ready-for-agent` で承認し、入口A の流れに合流する。報告の PR は起票の可否にかかわらずレビューを経てマージされ、報告が main に残る。このレビューは、作成者が委託する決まりの例外として、指揮役がレビュースレッドを立てて行う（実装担当のレビュー委託の対象外。調査スレッドは調査に専念させる）
4. 実装は、調査を担ったスレッドへの役割の追加としては行わない。実装スレッドとして割り当て替える（「役割と GitHub 上の名義」の役割の変更の原則）

## レビュー指摘の作法

レビュー指摘の粒度の正本はこの節とする。レビュー担当と PR の作成者はこの節に従う。

- 指摘はパターン単位で付ける。同じ原因で同じ直し方になる実例は 1 件の指摘に束ね、代表例と確認した範囲を書く。実例ごとに指摘を分けない。個別の手順が実例ごとの判定を求めるときは、束ねた 1 件の指摘の中に該当する実例をすべて列挙し、実例ごとの判定を明記する。
- 2 回目のレビューでは、1 回目の指摘が直ったかと、修正で変えた箇所だけを見る。
- 指摘は「この PR で直す」「別の Issue」「対応しない」の 3 つに分ける。基準は AGENTS.md「Hard rules」の「Agent workflow」が正本。PR の差分の外にもとからある欠陥は「別の Issue」にする

## 制約

- GitHub の操作は普通の `gh` と `git` で行い、専用のサンドボックスと専用のプロバイダー設定を使わない。コメントと approve の bot 名義は任意である（「役割と GitHub 上の名義」「レビュー担当の権限」「実装担当の権限」）
- fork の PR と、書き込み権限の無い人が書いた Issue・コメントは、書き込み権限のある人が読んで認めるまでエージェントに渡さない。自動の検査は無く、手順だけの決まりである。隔離が無いため、外部の人が書いた悪意のある指示をエージェントが読むと、手元の秘密を送ったり作業場所の外のファイルを変えたりする可能性が残る
- `.github/workflows/` の変更も、ほかのパスと同じ条件でレビューとマージをする。push には、使っている GitHub の認証に workflow を変える権限（`gh` では `workflow` スコープ）が要る。Dependabot が onboard 済み workflow の action 更新で `actions.lock` を同じ PR に更新する通常の場合、再生成は要らない。`actions.lock` を再生成するのは、workflow の追加・改名・削除、step-level の `uses:` の追加・削除・手動変更、step-level の action を更新する Dependabot の PR で lockfile entry の更新が欠けた場合（reusable workflow の呼び出しだけを更新する PR を除く）などである
- PR 1 本の差分の目安は追加 800 行・削除 2000 行（`mise run pr-size` が追加行と削除行を分けて数える）。`.gitattributes` で `linguist-generated` を付けたファイルは数えない。目安を超えても、追加 1000 行・削除 2500 行までは pr-size が警告だけを出し、そのまま進める。それを超えると pr-size が失敗するので PR を分割する。分割の仕方は PR の作成者が決め、hatai の承認は要らない。Issue の見積もりと PR の計画は 800 行で立て、1000 行を前提にしない
- 実装と調査のスレッドの同時枠の上限は、`agent-team.toml` の `[developers.<login>.slots]` が正本（GLM と Claude は実装と調査の合算、Devin CLI は実装の枠）。枠の消費数は、open な Issue の `agent:working` の数から、実際の停止を確認できるもの（補助記録の作業状態の印が停止中・再開処理中・再開待ちのもののうち、runbook の「ボードと巡回」の「枠の数え方」の手順で停止を確認できたものだけ。確認できないものは使用中として数える）を除いた数に、割り当て表から足す調査（対象の Issue の有無によらない。定義は同じ「枠の数え方」）の稼働中スレッド数（巡回記録の割り当て表から数える）を加えたもの。担当ごとの内訳は、Issue に付いた割り当てラベル（`agent-team.policy.toml` の `assign_label`）で判定し、どれも付いていなければ GLM の分とする。割り当て表から足す調査は、行の担当の分とする（担当が Devin CLI の調査は Devin CLI の枠に足す）。実装の枠を超えた分は指揮役が順番待ちにする（満杯時の優先の判断は `docs/agents/command-team-details.md` の「調査（入口B）」）
- GitHub Projects のボードの読み取りは、ホスト側の見張りが書き出すスナップショット経由で行い、Status の書き込みはボード Status 更新キューに渡してホスト側の見張りに処理させる。この経路にする理由と、書き出しの内容を信じる範囲は ADR `docs/adr/0015-board-snapshot-readonly-boundary.md` のとおり。スナップショットが読めない・古いとき、巡回はボードの状態に依存する処理だけを止め、手元の確定情報で進められる処理は続ける。止める条件と報告先は runbook の「ボード読み取りスナップショット」に従う
- レビューの同時数の目安は、`agent-team.toml` の `[developers.<login>.review_limits]` が正本で、順番待ちの管理をしない。レビューは PR の作成者が委託するため全局管理はしない。待ち時間や利用上限に実害が出たら、改善ループで見直す
- GLM は終日使う。時間帯による使用制限はない。Devin CLI のセッションに時間帯・時間量の上限はない
- Devin CLI のスレッドは `mode` を `smart` までに限って立てる（`bypass` は使わない）
- 実装の振り分け: 条件（定型・小規模、通常、曖昧で長い調査・デバッグ系、「Devin CLI のハーネスごと任せる」チケット。判定と effort は skill `command-team` に置く）ごとの担当の優先順位は、`agent-team.toml` の `[developers.<login>.priority.implement]`（開発者ごとの表）が正本。担当の登録情報（T3 の provider インスタンス名・モデル・effort の option と段）は `[agents.<id>]` に置く
- 割り当てた Issue には、担当の割り当てラベル（`agent-team.policy.toml` の `assign_label`。Devin CLI は `agent:devin`、Claude は `agent:claude`、GLM は無し）を付け、GitHub 上で担当が見えるようにする（`agent:working` と同じタイミングで付け外し。閉じた Issue に残ったものは、割り当て直す指揮役か、Issue を取る実装担当が外す。一覧は `docs/agents/triage-labels.md`）
- SWE-2 は Devin CLI のプランの無料枠で使う。プランの無料モードの同時セッション上限（現在 2 本）は Devin Cloud のセッションの制限で、Devin CLI 経由のスレッドには適用されない。無料枠を超える利用が必要になったら、有料枠の追加か上限の見直しを改善ループで判断する
- Issue の書き方（タイトル、本文の見出し、受け入れ条件、分割、`ready-for-agent` の前のゲート、差し戻されたときの直し方）は skill `write-issue` に置く。`.github/ISSUE_TEMPLATE/agent-task.yml` はその写しで、空の Issue は作れない（`blank_issues_enabled: false`）
- 指揮役が渡すプロンプトは Issue 番号と使う skill 名だけにする。作業ルールは AGENTS.md と skill に置く。例外として、スレッドを立てる指示には担当・モデル・effortを示す定型の割り当ての行を入れ、実装担当は PR 本文に `Implementer:`、レビュー担当はレビュー本文に `Reviewer:` の定型の行で写す（書式は skill `command-team`）
- 指揮役が T3 で立てるスレッドには、必ず「役割・対象の番号・日本語の要約」を含むタイトル（例 `[実装] #101 …`、`[レビュー] PR #132 …`）を立てるときに付ける。タイトルが形式に合わないまま作業を始めさせない。形式と直し方は skill `command-team` の「スレッド名」
- 実装とレビューのモデル・effort は、pr-size の行数、変更パス、ラベルで振り分ける。しきい値は skill `command-team` に置き、改善ループで調整する
- 指揮役が T3 のスレッドとして動いているとき、作業をさせるスレッド（実装・調査・レビュー）の作成はネイティブの `t3_thread_launch` で行う（T3 Connect の MCP や CLI のサブプロセスを経由しない）。指揮役が Grok Bot（クラウド）のときは T3 Connect の MCP の同じ操作を使う。実行中のスレッドへの指示送信（`t3_thread_send`）はこの限りではない
- 終わったスレッドの片付け（settle）: PR を作ったスレッドはその PR をスレッドに紐付け（T3 の PR リンク）、マージで自動的に settle される。それ以外は、指揮役が毎回の巡回で、状態で決めた条件（`docs/agents/grokbot-runbook.md` の「9. 片付け」）に当たるものを `t3_thread_organize`（`action: settle`）で settle する。`needs-human` 中のスレッドは settle しない（人間が再開しうるため）
- main はルールセットで守る。API で確認できた現在値は「マージキュー」の表に置く。必須承認の数は 0 のままにし、書き込み権限は信頼できる人にだけ渡す。手順上の必須チェックは `mise run verify` と `pr-size` の成功とする。GitHub 側に登録されていない項目をルールセットの必須として扱わない
- マージの条件は、だれが作った PR でも同じである。`mise run verify` と `pr-size` が通り、必要な数の担当のレビュー結果のコメントがあり、指摘の扱いが済んでいれば投入できる。文書だけの PR でも同じで、Pullfrog などの自動レビューは担当に数えない。bot の Approve と QA の合格は条件にしない。変更したパスやレビューの回数を理由に、hatai の admin マージに限ることはしない
- 必ず止めるのは、`mise run verify` か `pr-size` が失敗している PR のマージ、main への force push と main の削除、元に戻せない操作（本番データの削除、秘密の公開など）の 3 つとする。環境や権限の確認ができないだけのときは、警告を残して続ける

## 共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）

共有の不変ポリシーは git で追跡する `agent-team.policy.toml` に置き、マシンごとの使える担当・モデル・同時数の上限・優先順位は `.gitignore` 対象の `agent-team.toml` に置く（テンプレートは `agent-team.toml.example`）。`agent-team.toml` は `mise run agent-team:init` で利用可能な CLI とモデルから生成し、`mise run agent-team:update` で利用者設定を保ったまま更新する。`scripts/agent-team-config` の `validate`・`slots`・`effective` が常に共有ポリシーとマシン設定を合成した結果を読む。手順書・skill 側の参照は、`review_instance` など共有ポリシー固定項目を除き、toml の直接読みではなく合成結果（`effective` の出力）を正とする。

`agent-team.toml` を置く場所: 本体の checkout に置くと worktree 作成時に `scripts/worktree-setup`（T3 の `runOnWorktreeCreate` または `conductor-rebuild` から起動）が worktree に持ち越す。worktree ごとに別の値にしたいときはその worktree に置く。追跡しないため、`.worktreeinclude` にも `agent-team.toml` を列挙してある（Claude Code・Codex の worktreeinclude 機構用。`agent-team.policy.toml` は追跡ファイルのため列挙しない）。

`agent-team.toml` で設定できる項目・`agent-team.policy.toml` 固定の項目:

| 項目 | 扱い |
|---|---|
| `developers.<login>.use` | 上書き可（`agent-team.toml` で設定。実装・レビューそれぞれ 1 つ以上要る） |
| `developers.<login>.slots.<担当>` | 上書き可（1 以上の整数・use・役割の整合は合成結果の検証が掛ける） |
| `developers.<login>.review_limits.<担当>` | 上書き可（同上） |
| `developers.<login>.priority.<役割>.<既存の条件名>` | 上書き可（共有ポリシーに無い役割・条件名は警告して無視） |
| `agents.<既存の担当>.models` | 上書き可（一覧は丸ごと設定） |
| `agents.<既存の担当>.effort.raise` | 上書き可（option の名前自体は共有ポリシー固定） |
| `agents.<既存の担当>.instance.implement`・`.investigate` | 上書き可（共有ポリシーでその担当が担う役割の provider インスタンス名をその環境に合わせる。共有で担わない役割の追加は警告して無視） |
| `agents.<既存の担当>.review_instance`（`instance.review`） | 上書き不可（`agent-team.policy.toml` のみ） |
| `agents.<既存の担当>.effort_option`（`effort.option`） | 上書き不可（委託の引数の組み立て規則は `agent-team.policy.toml` のみ） |
| `agents.<既存の担当>.assign_label` | 上書き不可（割り当てのラベルは `agent-team.policy.toml` のみ） |
| `agents.<新しい id>`・`priority_conditions`・`constraints` | 追加不可（警告して無視。`agent-team.policy.toml` の PR で変更する） |
| `external_participants` | 上書き不可（fleet 外の参加名義の認可は `agent-team.policy.toml` のみ。指揮役は main の承認済みの版を読む） |
| 上記以外のキー・知らない最上位キー | 警告して無視 |

合成と検証の扱い:

- 共有ポリシー固定の項目・知らないキーが `agent-team.toml` にあれば「`<file>: warning: <キー>: <理由>`」を標準エラーに出して無視する。警告と検証エラーには `agent-team.toml` の値を出さず、キー名と理由だけを出す（`effective` などの正常な出力には合成結果の値が入る）。黙って適用も黙って無視もしない
- 合成結果は検証を通す。通らなければ `validate`・`slots`・`effective` は非 0 で止まる（共有ポリシーの制約を `agent-team.toml` が下げることはできない）。`agent-team.toml` の `agents` に無い担当は合成結果に入らず、一部の CLI だけが入ったマシンでも検証を通る
- 共有ポリシーで必須の役に当たる担当（`constraints.required_agents`。現在は `codex`）が `use` で使えないときは、キー名と直し方（codex を `use` に戻すか、人が担当を割り当て直す）つきの警告を出す（自動で別の担当に回さない）。足りない必須の担当は、`slots` の標準出力の `missing <担当>` の行から見張りが `slots.json` の `missing` と watch.log の `SLOTS missing <担当>` の行に写す（機械向けの経路は標準出力の行。警告のキー名には設定ファイルのキー名が入るため、見張りは標準エラーからは拾わない）。codex が使えないあいだ、指揮役は高リスク・security=yes の仕事の着手を止める（それ以外の優先順位の仕事は止めない。正本は skill `command-team` の「割り当ての可否（blocker の確認）」）。不足の扱いは指揮役が持ち、指揮役への routing を伴う決定待ちとして指揮役が `needs-decision` を付ける。実装役は `needs-decision` を付けない

## マージキュー

マージキューとして Trunk Merge Queue を採用する。マージ待ち・検査用の merge branch の検査・マージ実行をキューに任せ、投入した人やエージェントがマージ完了まで張り付く負担をなくす。App・org 設定とルールセットの変更は hatai の操作であり、リポジトリに届けるのは設定ファイルと文書である。Trunk の動作の公式文書は https://docs.trunk.io/merge-queue/using-the-queue/reference.md と https://docs.trunk.io/merge-queue/getting-started.md 。管理設定は https://docs.trunk.io/merge-queue/administration/advanced-settings.md を参照する。main への追いつき方・`/trunk cancel` の効果はこのリポジトリでは未確認である。

- 投入は PR への `/trunk merge` コメントで行う。投入するのは PR の作成者か、作成者が任せたエージェントである。投入の前に、`mise run verify` と `pr-size` の成功、必要な数の担当のレビュー結果のコメント、指摘の扱いが済んだことを確かめる
- キューに入ったことは `trunk-io[bot]` のコメントで確かめ、マージされたことは PR の `merged: true` で確かめる
- `.trunk/trunk.yaml` は `mise run verify` を Trunk Merge Queue の required status に登録している（リポジトリ内で確認できる）。手順上はこれに加えて `pr-size` も投入条件として確かめる
- Trunk が投入を断ったときは、断られた理由を読んで直し、もう一度投入する。キューに入った後で外れたときは「キューから外れたとき」に従う。Trunk そのものが動かないときの手作業のマージは hatai が行う

ルールセットの値（`repos/hatai/Pelway/rulesets/26958258` を読んで確認できたものだけを書く。読めなかった値は未確認）:

| 設定 | 現在値 |
|---|---|
| ルールセット `main`（id 26958258） | `active`・対象はデフォルトブランチ・rules は `deletion`・`non_fast_forward`・`required_status_checks`・`pull_request` |
| required status checks | `mise run verify`（integration_id 15368）。`strict_required_status_checks_policy` は `false`。`pr-size` は ruleset の required status checks には無く、失敗すると `mise run verify` のジョブも失敗する |
| pull request reviews | required approving review count は 0、Code Owners 必須は `false`、新しい push での stale review の取り消しは `false` |
| マージ方法 | `merge`・`squash`・`rebase` を許可 |
| classic branch protection・`enforce_admins` | hatai の設定。未確認 |

### キューから外れたとき

原因が一時的な環境エラーだと確かめられた PR だけ、人の判断を待たずに 1 回だけ投入し直す（自動再投入）。それ以外は人の判断に回す。作成者も指揮役もこの節に従う。投入し直すのは、初めの投入と同じく PR の作成者か、作成者が任せたエージェントである。指揮役が自分で行うのは、skill `command-team` の `references/merge.md` の「だれが投入するか」に挙がる PR だけである。

回数: 自動再投入は、だれが行ったかを問わず、同じ PR につき合計 1 回までとする。head が変わっても回数を戻さない。人が決めた再投入は、この回数に数えない。

手順:

1. PR のコメントを読み、1 行目が `<!-- merge-queue-retry -->` の記録を探す。数えるのは、書き込み権限のある人と `pelway-dev[bot]` の記録で、編集されていても数える。記録があれば自動再投入は使い終わっているので、新しい記録も `/trunk merge` も投稿しない。記録より後に正規の投入があり、`trunk-io[bot]` のコメントが処理中と示す間は結果を待ち、それ以外（再び外れた、記録の後の投入を確かめられない）は、原因を問わず人の判断に回す
2. 外れた回の実行を決める。`trunk-io[bot]` のコメントにある検査用の SHA と失敗した実行のリンクを読み、その実行の `head_branch` が `trunk-merge/pr-<PR番号>/` で始まり、`head_sha` がその SHA と同じことを確かめる
3. その実行で `success`・`skipped` 以外に終わった全ジョブについて、ログ（`gh run view <実行 ID> --job <ジョブ ID> --log-failed`）とチェックのアノテーション（`gh api repos/hatai/Pelway/check-runs/<ジョブ ID>/annotations`）を読み、下の基準で判定する
4. 下の「再投入の前の確認」を満たすことを確かめ、PR に記録を投稿する
5. コメントと「再投入の前の確認」を読み直す。自分の記録が最も古い記録で、確認をすべて満たすときだけ、`/trunk merge` を投稿する。満たさなければ投稿せず、先に別の記録があればその投稿者に任せ、ほかは人の判断に回す

正規の投入は、次のどちらかである。手順 1 では、記録より後のものだけを数える（記録の `created_at` と比べる）。「再投入の前の確認」では、外れた回の後のものを数える。

- 書き込み権限のある人が投稿した、本文が `/trunk merge` だけのコメント
- チェックボックスからの投入: `trunk-io[bot]` のコメントの編集履歴（GraphQL の `userContentEdits`）の一番新しい `Submitted to Merge` の `editedAt` が、記録の `created_at` より後（チェックボックスからの投入は `/trunk merge` のコメントを残さないため）

`trunk-io[bot]` のコメントが処理中と示すとは、本文の先頭の絵文字と空白を除いた部分が、`Submitted to Merge`・`Waiting to start tests`・`Running tests`・`Re-running tests`・`Returned to waiting`・`Pull request will be merged soon` のどれかで始まることである（例: `🧪 Running tests on this pull request`）。外れた回（`This pull request was removed from the merge queue`・`could not start testing`）と `Merged successfully` は処理中ではない。投入者は、マージできた後の本文の `Submitted by …` で読む。外れた回の本文には現れない。`Submitted to Merge` の表示のまま進まず `gh api repos/hatai/Pelway/pulls/<N> --jq .mergeable` が `false` のときは、main と競合しているので、結果を待たずに人の判断に回す。

記録や `/trunk merge` の投稿結果が分からないときは、投稿し直さず、GitHub のコメントとキューの状態（`trunk-io[bot]` のコメント）を読み直して確かめる。それでも投稿できたと確かめられなければ、人の判断に回す。

判定の基準: 一時的な環境エラーとするのは、すべての失敗が次のどれかに当たり、ログかアノテーションで原因を確かめられるときだけである。

- CI の準備・ツールの取得・通信での一時的な HTTP エラー（例: `HTTP status server error (503 Service Unavailable)`、502、504）
- Setup mise での一時的なダウンロード・取得の失敗（例: 503 に続く `Failed to install …`）
- ランナー自体の喪失・停止（例: `The hosted runner lost communication with the server.`、`The runner has received a shutdown signal.`）

文言は例であり、一致しただけで判定しない。失敗したステップが何をしていたかと、その原因のためにステップが終わったことを、ログの前後を読んで確かめる。試験の出力の中の 503 や、再試行で回復した警告は、環境エラーの根拠にしない。集約ジョブ `mise run verify` の失敗（`検査ジョブが成功していません`）と、それに伴う `pr-size` の `skipped` は、それ自体を原因とせず、元の失敗したジョブを調べて判定する。

次のどれかなら人の判断に回す:

- テスト・ビルド・lint の失敗、mise の設定の誤り、チェックサムの不一致、401・403・404、競合、人によるキャンセル
- 環境エラーとほかの失敗が混ざっている
- テストの揺らぎ（flaky）と思われる
- ログを読めない（ランナーの喪失でログが残らず、アノテーションが原因を示すときを除く）、外れた回の実行が決まらない、または原因が分からない

再投入の前の確認（1 つでも満たさないか読めなければ、投入しない）:

- PR が open で Draft でなく、キューに入っていない（`trunk-io[bot]` のコメントが外れた回の結果のままで、その後に正規の投入（上の「正規の投入」のどちらか）が無い）
- PR の head が、外れた回の投入時と同じである。次の 2 つがどちらも今の head のときだけ同じとみなし、確かめられなければ人の判断に回す
  - 検査用の SHA の親コミットの 1 つ
  - 投入時の head: PR の head のリポジトリとブランチで、投入時刻までに作られた `pull_request` の実行のうち最も新しいものの `head_sha`（`gh api -X GET repos/hatai/Pelway/actions/runs -f event=pull_request -f branch=<headRefName> -f created='<=<投入時刻>'`。`head_repository` が PR の head のリポジトリと同じものだけを見る）。投入時刻は、`trunk-io[bot]` のコメントの編集履歴（GraphQL の `userContentEdits`）で、外れた回の検査より前にある最後の `Submitted to Merge` の `editedAt` から読む（チェックボックスからの投入は `/trunk merge` のコメントを残さないため）
- PR と元の Issue のどちらにも `needs-human` が無い。元の Issue が無い PR（依存更新の bot の PR、調査の報告の PR など）では、無いことを PR の本文と `closingIssuesReferences` で確かめ、PR 自身だけを見る
- 担当者が自分の GitHub アカウント 1 人だけである（読み方は `docs/agents/grokbot-runbook.md` の「割り当て・停止・再開」）
- 今の head が、skill `implement-issue` の `references/results.md` の「マージする」の 2 と 3（`mise run verify` と `pr-size` の成功、必要なレビュー結果のコメント）を満たし、指摘の扱いが済んでいる

記録の書式:

```markdown
<!-- merge-queue-retry -->
マージキューの自動再投入（この PR で 1 回だけ）
- head: <40 桁の SHA>
- 失敗した実行: <URL>
- 判定理由: <失敗したジョブごとに、ステップ・原因を示すログの行・当たる基準>
```

人の判断に回すときは、投入せず、外れた回の実行の URL・失敗したジョブ・原因・勧める対応を書いて `needs-human` を付ける。実装担当は skill `implement-issue` の「止まる条件」、指揮役は `docs/agents/grokbot-runbook.md` の「7. エスカレーションと停滞」に従う。人が決めた後の投入でも、「マージする」の条件を確かめ直す。

## 状態の表し方

- 正本は GitHub Issues と GitHub Projects のボード（`users/hatai/projects/7`「Pelway agent team」）
- 指揮役スレッドのコンテキスト圧縮は、状態の正本が GitHub と巡回記録にあるため、外部化と復元検証を伴う手順として仕組み化できる。詳細は skill `command-team` の「コンテキスト管理」
- ボードの Status（Backlog・Todo・Working・In review・Changes requested・Ready to merge・Needs human・Done）が Issue の処理状態を表す。Status は巡回が導出規則（runbook の「ボードと巡回」）で補正した後の確定状態が正
- ラベルは `ready-for-agent`（人間が付ける入場の条件。ボードへの自動追加の合図で、着手後も外さない。Issue が閉じると `.github/workflows/issue-closed-labels.yml` が `agent:working` と一緒に外す。改善ループの候補にも指揮役は自動では付けず、`docs/agents/command-team-details.md` の「候補への事前承認と割り当て」に従って日常の判断者に頼む）、`agent:working`（割り当て中。指揮役が割り当てで付け、実装スレッドが着手時に自分の占有として引き継いで、誰が・何時（JST）に取ったかを Issue にコメントする。付いていなければ実装スレッドが付ける。すでに付いている Issue は取らない。手放すときは実装スレッドが外してコメントする。放置時の期限は未定。手順は skill `implement-issue` の手順 2）、`agent:devin`・`agent:claude`（Devin CLI・Claude に割り当てたときに指揮役が付ける）、`needs-human`（人間の判断待ち。実装担当の通常の停止もこちら）、`needs-decision`（workflow が指揮役への routing を伴う決定待ちで止まっているときだけ指揮役が使う限定的な運用ラベル。実装担当の通常の停止には使わない）の 6 つ。このほか PR のマージ投入は `/trunk merge` コメントで表す（「マージキュー」参照）
- 「レビュー待ち」「修正待ち」「マージ待ち」は PR の Draft 状態・レビュー状態・CI 結果と委託記録から、巡回が Status に反映する

## 見張り役と通知

エージェントの状態の通知は、見張り役 `pelway-agent-watch`（`crates/pelway-agent-watch`、pitchfork で常駐）が一元的に出す。エージェントごとのフック（OpenCode プラグイン、Codex / Claude の hooks）は使わない。

- 30 秒ごとに `t3 thread list --json` を読み、状態が変わったスレッド、実行中のスレッド、承認や入力を待っているスレッドを `t3 thread show` で詳しく見る
- 送るイベント（`heartbeat` のほかは、すべて即時対応）
  - `finished` / `failed` / `cancelled`: スレッドの実行が終わった
  - `waiting`: 承認や入力の待ちが発生した
  - `stalled`: 次のどれか。理由を `stall_reason` に入れる
    - `no-activity`: 実行中のまま 45 分更新がない
    - `waiting-unanswered`: 承認や入力の待ちが 15 分答えられない（同じ待ちには 1 回だけ出す。委託の子の完了待ちは数えない）
    - `ci-failed-twice`: `agent/` ブランチで verify が 2 回続けて失敗した（5 分ごとに `gh run list` で確かめる）
    - `patrol-state-too-large` / `patrol-state-unreadable`: `patrol-state.json` を読めず、指揮役への起こしが止まり続けている
  - `heartbeat`: 見張り役が動いている。起動した最初の周回と、その後 30 分ごとに webhook にだけ送る（受信箱と送信待ちの列には入れず、指揮役も起こさない）。2 回続けて来なければ、Grok Bot が部屋で人間に知らせる
- payload は `pelway.agent-watch/v1`。スレッド ID、ブランチ、`issue_number`（`agent/<番号>-` から取る）、`round`（スレッドの実行回数）、`report`（最後の返答が `キー: 値` 形式 8 行以内のときだけ、その本文）を含む
- 同じ出来事からイベントを作るのは 1 回だけ（この項と次の項は `heartbeat` を除く）。送れなかったものは送信待ちの列に残して送り直す（受け手には重複して届きうる）。受け手が直らない失敗（HTTP 400・404・413）を返したものは送り直さずに列から外す（受信箱には書かれる。受信箱に書けなかったものは、書けるまで状態に残して書き直す。上限 100 件で、超えたら古いものから捨てる）。送り直せる失敗が続く間は、送り直しの間隔を 30 秒から失敗のたびに倍にし、上限は 15 分（`docs/dev-environment.md`「pitchfork について」）。状態は `~/.local/state/pelway/agent-watch.json`（既定の場所。`XDG_STATE_HOME` を設定したときの場所は `docs/dev-environment.md`「pitchfork について」を参照）に置く
- 同じ知らせを、T3 のスレッドとして動く指揮役のための受信箱（共有の git dir の `pelway/conductor-inbox.jsonl`）にも 1 行ずつ書き、ホストの登録ファイルに登録された指揮役のスレッドへ決まった文を送って起こす（Issue #555。人間が立てたスレッドの知らせで起こすのは `failed`・`waiting`・`stalled`・報告のある `finished` のときだけで、それ以外は受信箱に書くだけ。Issue #727。形は `docs/agents/notify-payloads.md`「指揮役の受信箱」、動き方は `docs/dev-environment.md`「pitchfork について」）
- レビューの回数と 2 回目の後の扱いは AGENTS.md「Hard rules」の「Agent workflow」のとおり

## 停止・迷走への対処

- `stalled` を受けたら、Grok Bot は状況を要約して Issue にコメントし、`needs-human` を付けて部屋で人間に知らせる。ただし `stall_reason` が `waiting-unanswered` のときは、Issue へのコメントと `needs-human` は要らず、待ちがまだ残っていれば部屋で人間に知らせるだけにする（手順は runbook の「停滞（`stalled`）」）
- しきい値は `docs/agents/grokbot-runbook.md` で調整する

## GitHub からの通知

- `notify-grokbot.yml` が送るのは、PR の作成（`opened`・`ready_for_review`）と push（`synchronize`）、クローズ（マージを含む）、レビューの投稿（OWNER / MEMBER / COLLABORATOR のもの）、verify と nightly（main の総点検）の完了だけ
- payload に `urgency` を付ける。`digest`（まとめにだけ反映）は workflow_run の成功（verify・nightly）、Approve のレビュー、PR への push（`synchronize`）。それ以外は `immediate`。`synchronize` は同じ PR・同じ head sha では 1 回だけ送る
- Grok Bot は `digest` を 9:00 と 18:00（日本時間）の 1 日 2 回のまとめにだけ反映する。部屋で聞かれたときはその場で答える

## レビュー担当の権限

- レビューは PR の作成者が委託する（入口B の報告の PR だけは指揮役が委託する）。T3 の実装スレッドでは `delegate_task`（`role: "review"`）で子タスクとして立てる。専用のサンドボックスと専用のプロバイダーのインスタンスは使わない。専用の GitHub 名義は要らず、「役割と GitHub 上の名義」の条件に合うときだけ、コメントと approve に使ってもよい
- レビュー担当は、指摘とその分類を PR のコメントで残す。GitHub の Approve は要らない
- レビュー担当は、この PR が変えた実装と合わなくなった文書を見つけたら、自分で直して PR のブランチに push し、直した箇所をレビューのコメントに書く。この修正はレビューの回数に数えず、見直しのレビューも要らない。push してよいのは文書の文章だけである。修正は、PR のブランチを手元に取り出さず、GitHub の API（`gh api --method PUT repos/<owner>/<repo>/contents/<パス>` に `message`・base64 にした `content`・`branch`・元のファイルの `sha` を渡す。`sha` は同じパスを `?ref=<ブランチ>` 付きで読んだ応答から取る）か GitHub の画面の編集でコミットする。手元に取り出してコミットや push をすると、Git フックが PR の版の `mise.toml` と `hk.pkl` を読み、PR のコードを実行しうるためである。この方法を使えないときは、直さずに通常の指摘にする。文書と実装のどちらが正しいか決められないとき、`AGENTS.md` の決まりか受け入れ条件が変わるとき、ブランチに push できないときは、直さずに通常の指摘にする。この PR と関係の無いずれは「別の Issue」にする
- レビュー担当は PR のコードを実行しない。verify と pr-size は PR のチェック（CI）の結果で判断する
- fork の PR は、書き込み権限のある人が読んで認めるまでレビュー担当に渡さない
- 実装した担当と同じ担当のレビューを付けない（Devin CLI と Claude は実装とレビューの両方を担う）。同じモデル系列が自分の出力を採点する偏りを避ける
- 指揮役はレビューを兼ねない。指揮役が作った PR もレビュー担当に回す
- CI 上で動かす助言セキュリティレビューの起動の認可と実行の隔離は `docs/agents/ci-security-review.md` に定める

## 実装担当の権限

- 実装スレッドは、普段使っているエージェントをそのまま使い、T3 の worktree で動かす。専用のサンドボックスと専用のプロバイダー設定は使わない
- 権限モード（runtimeMode）は、スレッドを立てる人が選ぶ
- 作業場所の外のファイルを誤って変えたり消したりする事故を防ぐ仕組みは無い。実装担当は自分の worktree の中で作業し、自分が作っていないものを消す前に中身を見る

## 役割別スキルの呼び出し

- 役割別スキルは、プロンプトで名前を指されたときだけ使う。対象は `command-team`・`implement-issue`・`review-pr`・`verify-pelway`・`investigate-bug` とし、description の明示指名限定の文を同じ意味として扱う
- 名前を指されたエージェントは `.agents/skills/<name>/SKILL.md` を読んで適用する。この読んで適用する形が呼び出しの契約であり、Skill ツールの一覧や起動可否に依存しない
- 名前を指された場合でも、役割ごとに定められた手順の取得元を優先する。委託レビューでは、worktree の版ではなく GitHub API で解決した main の承認済みの版に従う
- 適用中の手順が節を指定して参照するときは、その参照に従う。参照を読むことと、その参照先の役割としてスキルを呼び出すことは区別する
- `disable-model-invocation: true` は対象スキルに付けない。Claude Code 2.1.348 ではこのフラグがあるとスレッド内のモデルによる名前指しの Skill 呼び出しが拒否されるため、明示指名限定は description とこの節の契約で運用する

## 指揮役の運用ルール

- イベントごとの対応表は `docs/agents/grokbot-runbook.md`、毎サイクルの判断の手順は skill `command-team`
- Grok Bot のルーティンとメモリには「この runbook を読んで従う」とだけ書く
- 見張りと状態は、リポジトリのスクリプト（`pelway-agent-watch`、代行時は `scripts/conductor-watch.sh`）と `~/.local/state/pelway/` に置く。セッションの一時フォルダに置かない。巡回状態の補助記録 `patrol-state.json` と指揮役が持つ項目の記録 `patrol-items.json` は、見張りと指揮役が別の worktree で動いても同じファイルを読み書きできるよう、リポジトリの共有 git dir（`git rev-parse --git-common-dir`）内の `pelway/` に置く（git の管理対象外。Issue #477）

## 改善ループ

- 対象は指揮役・実装担当（opencode＋GLM、Devin CLI＋SWE-2、Claude）・レビュー担当（Codex、Devin CLI、Claude）の両側
- 材料は、実装担当が残す実装者メモ（元の Issue の implementer-record コメント、skill `implement-issue` の手順 5）を一次情報とし、レビューの指摘・差し戻しとセッションの記録で裏を取る。食い違ったら成果物とセッションの記録を優先する
- 学びとルールは両方のツールが読む共有層（`AGENTS.md`、`.agents/skills/`、`docs/`、`agent-team.policy.toml`、`agent-team.toml.example`）だけに書く。`.claude/skills/<name>` は `.agents/skills/<name>` へのシンボリックリンクにし、差分ゼロを確かめる
- 効果は GLM と SWE-2 の成果物でも測る（同じ種類のレビュー指摘・差し戻しの減少）。古い学び・矛盾する学びは改善のたびに直すか消す
- 手順は skill `command-team` の手順 4

## 導入の段階

1. リポジトリ側: AGENTS.md・skill・Issue Form・ラベル・PR サイズ検査・ブランチ保護・エージェント用アカウント
2. 見張り役と通知: 見張り役の常駐、旧来のフックの廃止、GitHub 通知の絞り込み
3. Grok Bot の runbook
4. 試運転: #59 と #62 を 800 行以下の積み重ね PR に分割する
