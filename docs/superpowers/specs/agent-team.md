# AI 開発チームの運用仕様

指揮役（正本は Grok Bot）・T3 Code・opencode・Devin CLI・Codex・Claude で組む開発チームの運用ルール。人間の手間を最小にし、品質を保ち、指揮役のトークン消費を抑えることを目的とする。この文書は体制の正本で、共有の不変ポリシー・fleet 外の参加名義の正本は `agent-team.policy.toml`、マシンごとの使える担当・provider インスタンス名（implement/investigate）・モデル・同時数の上限・優先順位は追跡しない `agent-team.toml`（テンプレートは `agent-team.toml.example`）に置く。イベントごとの対応は `docs/agents/grokbot-runbook.md`、指揮役の判断の手順は skill `command-team` に置く。

## 役割と GitHub 上の名義

| 役割 | 実体 | GitHub 名義 | 認証 |
|---|---|---|---|
| 人間（濱田さん） | — | `hatai` | 本人 |
| 指揮 | Grok Bot（クラウド）。動かないときは人間が指名したエージェントが代行する（runbook の「代行」） | — | T3 Connect 経由の MCP |
| 実装 | T3 スレッド・opencode・Devin CLI（共有ポリシーは `agent-team.policy.toml`、マシン設定は `agent-team.toml` の `[agents]`） | GitHub App `pelway-dev`（`pelway-dev[bot]`） | App のインストールトークン（`fnox` で呼び出しごとに発行、または `env` で短命トークンを注入） |
| レビュー | 実装担当からのレビュー委託（`delegate_task` の子タスク）・Codex・Devin CLI（通常の PR の Codex とのローテーションと高リスクの PR）と Claude（高リスクの PR と抜き取り。共有ポリシーは `agent-team.policy.toml`、モデル等は `agent-team.toml` の `[agents]`）。指揮役がレビュースレッドを立てるのは、指揮役自身の PR、認可条件を通った fleet 外の作成者の PR（`docs/agents/command-team-details.md` の「fleet 外の作成者の PR」）、外部投入（同じく「外部からのレビュースレッド投入」）の分だけ | GitHub App `pelway-review`（`pelway-review[bot]`） | App のインストールトークン（`fnox` で呼び出しごとに発行、または `env` で短命トークンを注入） |

実装とレビューの App は 2 つに分ける。同じ名義では自分の PR を Approve できないため。`fnox` プロバイダでは App の秘密鍵と ID を役割ごとの fnox 設定に age で暗号化して置き、`scripts/agent-gh` が呼び出しごとにトークンを発行する。役割ごとの設定先は `docs/dev-environment.md` を参照する。`env` プロバイダでは秘密鍵を配らず、実行環境の外で発行した短命のインストールトークンを `PELWAY_AGENT_TOKEN_FILE` または `PELWAY_AGENT_TOKEN` に注入する。インターフェースと検証の正本は `docs/dev-environment.md` の「agent-gh のトークンプロバイダ」。

役割の変更は、同じ主体への役割の追加として行わない。担当を変える必要があるとき（調査から実装への引き渡しなど）は、別の担当への割り当て替えとして扱う。

人間が通常の運用で直接行うのは次の 3 つだけ。これらとは別に、hard rule または個別の Issue が hatai の判断とする例外決定は hatai が行う。

1. タスク定義: Issue Form `agent-task` で Issue を書き、`ready-for-agent` を付ける（GitHub Projects のボードの Backlog に載る）
2. 処理の合図: ボードで、処理してよい Issue のカードを Backlog から Todo へ動かす
3. マージの委任: 指揮役が、`pelway-review` の Approve と必須チェックの通過と現在の head と同じ SHA の QA の合格コメント（`pelway-qa` 名義。形と数え方は `docs/agents/qa-checklist.md`）を確かめ、admin マージの対象に当たらない PR を Trunk Merge Queue に `/trunk merge` で投入することを認める。ケース A（`pelway-dev[bot]` 承認済み）では指揮役が投入し、ケース B（承認が外れた・投入が断られたときの予備。Trunk が未署名コミットを理由に拒否した場合はこの予備に進まず、skill `command-team` の「マージ」の停止と報告に従う）では hatai 本人が投入する（現在の承認状態の記録は skill `command-team` の「マージ」の 1 か所だけ。「マージキュー」参照）。判定が割れた PR は修正側の指摘を優先して対応する。ただし round 4 以降のセキュリティ停止（skill `command-team` の「レビューのラウンド」）に当たれば、その節のとおり止まる。admin マージの対象に当たる PR は hatai がマージし、`needs-human` の PR は人間が判断する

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
2. 指揮役は巡回で、ボードの Todo のカードを並び順に読み、`ready-for-agent` の付いたものから順に `agent:working` を付けて実装スレッドへ割り当てる（`ready-for-agent` は着手後も外さない。巡回の手順は runbook の「ボードと巡回」）
3. 実装スレッドは skill `implement-issue` に従い、`pelway-dev` の名義でブランチ `agent/<issue番号>-<slug>` に push し、Draft PR（本文に `Closes #<issue番号>`）を作る
4. 実装スレッドは、Draft PR では verify.yml のドラフト抑止で必須チェックが `skipping` になるため、CI の完了を待たず、ローカルの verify と pr-size を通した head で自分でレビューを委託する（`delegate_task`。手順は skill `implement-issue`）。主担当の継続の 2 週間試行が有効な期間は、PR ごとの主担当・副担当の指名、継続、交代理由、引き継ぎ台帳を skill `command-team` の「主担当の継続（Issue #1028 の試行）」に従って扱う。レビュー委託の子は skill `review-pr` に従い、PR に Approve か Request changes を投稿する。レビュー担当は開始時に fail-closed のツール一覧チェック（渡されたツール名の一覧を記録し、書き込み系ツールが含まれる、または一覧が読めないときは何もせず終了する。ただし `docs/dev-environment.md` の「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバー由来のツールは、一覧に見えることだけでは設定の不備にせず、レビューでは使わない。）を行い、チェックに失敗したレビューは結果を採用しない（投稿済みのレビューの数え方は skill `command-team` の「hatai のレビューの扱い」の「有効な Approve」が正本）
5. Request changes なら、実装スレッドが must-fix を直すか、読んで確かめられる根拠を付けて反論して（反論の形は skill `implement-issue` の手順 9、撤回の基準は skill `review-pr` の手順 2）、push し、レビューを再委託する（修正とレビューの繰り返しは実装スレッドの内側で回し、指揮役を経由しない）。must-fix が残る限りこの繰り返しを続け、ラウンドの回数では止めない（ラウンドの数え方は skill `command-team` の「レビューのラウンド」）。force push・PR のマージが必要なとき、`pelway-dev` に Workflows 権限が無いのに `.github/workflows/` の push が必要なときは、回数とは別に hatai の判断を待つ。round 4 以降のセキュリティ停止（skill `command-team` の「レビューのラウンド」）も回数とは別に止まる。セキュリティ領域の must-fix に反論して「残る」となったときも、回数に関わらず hatai の判断を待つ。止まり方は skill `implement-issue`
6. Approve されたら、実装担当は `pr ready` で Draft を解除する前に、Approve のレビューに残る `[文書のずれ]` の nit を skill `command-team` の「マージ」の「未署名コミットと nit の既定の扱い」に照らす。例外に当たるものがあれば別 Issue に切り出し、例外に当たらないものがあれば直してレビューを再委託する（skill `implement-issue` の手順 9）。Draft を解除する直前には、skill `implement-issue` の手順 9 に従って未署名コミットの照合を行う。対象外または確認不能なら Draft を解除せず hatai に戻す。例外に当たるものの起票を済ませ、例外に当たらないものの修正と再レビューで残る例外外の nit が無くなってから、実装担当が自分で `pr ready` で Draft を解除し（レビュー担当の App には Draft を解除する権限がない）、終わりの報告をする。人間（hatai）のレビューの指摘は、指揮役が `t3 thread send` で実装スレッドに伝える
7. Approve と必須チェックがそろったら、QA が同じ SHA で独立に確かめ、SHA と run を書いた合格コメントを PR に残す（`docs/agents/qa-checklist.md`）。skill `command-team` の「マージ」の「キューに投入する条件」（有効な Approve、その委託の結果の確定、PR に `needs-human` が無いこと、必須チェック、同じ SHA の QA の合格、admin マージの対象に当たらないことなど。条件の正本はその節）をすべて確かめてから、ケース A・ケース B のどちらの手順かで Trunk Merge Queue に投入する。admin マージの対象に当たる PR は投入せず hatai に回す。QA が確かめるまでは合格として扱わない
8. 終わった worktree は pitchfork のデーモン `agent-worktree-prune` が毎時消す（settle されていないスレッドの worktree、生きているプロセスのカレントディレクトリが中にある worktree、最後の変更から 6 時間以内の worktree、追跡ファイルに変更が残っている worktree は残す。残ったものは人間が `mise run agent-worktree-prune` で整理する）

### 入口B（バグ・インシデント）の調査と起票

1. 指揮役は原因が未理解の報告を受けたら、調査スレッド（skill `investigate-bug`）を立てる。調査スレッドは GLM の枠に数える（下の「制約」）
2. 調査スレッドは原因の調査と報告（skill `investigate-bug` の手順 5）までを担い、修正のコードは書かない。報告は `docs/worklogs/bugs/<slug>/report.md` に書き、そのファイルだけの Draft PR（ブランチ `agent/investigate-<slug>`）として残す
3. 指揮役は報告の PR で報告を確認して起票可否を判断し、起票するときは skill `write-issue` で行う（判断の詳細は `docs/agents/command-team-details.md` の「調査（入口B）」）。人間は `ready-for-agent` で承認し、入口A の流れに合流する。報告の PR は起票の可否にかかわらずレビューを経てマージされ、報告が main に残る。このレビューは指揮役がレビュースレッドを立てて行う（実装担当のレビュー委託の対象外。調査スレッドは調査に専念させる）
4. 実装は、調査を担ったスレッドへの役割の追加としては行わない。実装スレッドとして割り当て替える（「役割と GitHub 上の名義」の役割の変更の原則）

## レビュー指摘の作法

レビュー指摘の粒度と対象の正本はこの節とする。レビュー担当はこの節に従い、指揮役は収束判定でこの節を使う。

- 指摘はパターン単位で付ける。同じ原因で同じ直し方になる実例は 1 件の指摘に束ね、代表例と確認した範囲を書く。実例ごとに指摘を分けない。個別の手順が実例ごとの判定を求めるときは、束ねた 1 件の指摘の中に該当する実例をすべて列挙し、実例ごとの判定を明記する。
- 後続ラウンドで新たにレビューするのは新規変更とその影響先だけとする。未解消の指摘は解消確認に限り、解決済みの指摘は、根拠が変わったときだけ再び取り上げ、それ以外では蒸し返さない。この決まりは、差分外の場所に現れたとしても PR の変更で起きた正しさ・安全性の欠陥を黙認する意味ではない。受け入れ条件・必須チェック・PR の作成者の確認は毎ラウンド行い、round 2 以降の再確認と履歴が分岐したときの全体確認は skill `review-pr` の手順 2 の規則に従う。
- その PR の must-fix に数える問題は、PR が入れたものだけとする。既存問題は、この PR が悪化させたか受け入れ条件を壊した場合に限って must-fix にし、そうでなければ別 Issue または PR 外の所見として扱う。この箇条は must-fix の対象だけを定め、nit の対象は定めない。

round 2 以降の確認範囲の記録方法と nit の分類・処理はこの節では定義しない。再設計 v3 の段構成と nit 規則の運用手順への正本化は Issue #1031 の範囲とし、この節はその規則を置き換えない。`[文書のずれ]` を含む nit の現行の扱い（範囲外の所見の nit への併記を含む）は、skill `review-pr`・`implement-issue` と skill `command-team` の既存の節に従う。

## 制約

- AI 開発チームの役割として動くエージェント（実装・調査・レビュー・QA・指揮役）の GitHub への操作は `scripts/agent-gh <dev|review|qa>` で行い、素の `gh` は使わない。bot 名義が要るのは、dev 名義の実装 push と PR 作成、review 名義のレビュー、qa 名義の QA コメントである。hatai 本人の手操作はこの決まりの外にある。人間の共同開発者は自分の GitHub アカウントで開発する。外部サンドボックス／外部エージェントはプラットフォーム自身の GitHub 連携で入ってよい。その PR のレビューと QA は、fork でないこと・main の承認済みの版の `agent-team.policy.toml` の `[external_participants]` に作成者が載ること（同じ login を両方の一覧に入れない）・`agent/` 以外のブランチであること・hatai/Pelway の受け入れ条件のある関連 Issue がちょうど 1 つあることを確かめ、QA の委託とキューへの投入・再投入の前に同じ条件を最新の承認済み main で確かめ直したときだけ、fleet の bot（`pelway-review`・`pelway-qa`）が担う。ただし QA・認可の再確認・hatai の承認は指揮役がキューに投入するときの条件であって、書き込み権限を持つ作成者本人が自分でマージしたり `/trunk merge` でキューに投入したりすることは止めない。つまり、認可済みの作成者は fleet のレビュー・QA・承認ゲートを通らずに main へ入れうる。`[external_participants]` に名義を足す決定には、この残るリスクに対して GitHub 側で強制する方法を hatai が選ぶか、この残るリスクを hatai が受け入れるかのどちらかを含め、追加する login・どちらの一覧か・残るリスクへの選択は `agent-team.policy.toml` が定める hatai の未編集の決定コメントに結び付ける。個人トークンへの黙ったフォールバック禁止（#522）は、エージェントが人間の名義で無自覚に操作することの禁止であり続け、環境の身分を明示して使う経路とは区別する。エージェント運用での例外は次の 3 つだけ: GitHub Projects のボード操作（読み取りはホスト側の見張りが人間名義の `gh` で書き出すスナップショット、Status 更新はホスト側の見張りが人間名義の `gh` で処理するキュー。指揮役とエージェントは人間名義の `gh` を直接呼ばない。下の項）、hatai が決定または文面を明示した後に指揮役が hatai 名義で書く marker comment（`<!-- split-plan -->`）、`ci(deps):` の Action 更新 PR での `.github/workflows/actions.lock` の再生成とその push を人間が行う場合（Workflows 権限が無いとき。条件は次の項）。レビュー担当と実装担当がこの marker comment を信頼するのは、作成者が `hatai` で未編集のときだけとする。`gh search repos` / `gh search code` は検索 capability の名前で、エージェントは `scripts/agent-gh` 経由で呼ぶ（素の `gh` の例外ではない）
- `.github/workflows/` の変更と push は、`pelway-dev` に GitHub App の Workflows 権限が付いているときは実装担当が `pelway-dev` の名義で行う。権限が付いていないときは GitHub が push を拒むので、実装担当は止まって人間に回す（skill `implement-issue` の「止まる条件」）。権限の付与は人間の GitHub 側の操作で、付いているかの現状は `docs/agents/human-actions.md` の H13 に置く。push で動く workflow は承認前に secret を読めるため、`.github/` の下を変える PR は高リスクのレビューを受け、マージは hatai の admin マージで行う（skill `command-team` の「レビュー担当と effort」と「マージ」）。Dependabot が onboard 済み workflow の action 更新で `actions.lock` を同じ PR に更新する通常の場合、再生成は要らない。`actions.lock` を再生成するのは、workflow の追加・改名・削除、step-level の `uses:` の追加・削除・手動変更、step-level の action を更新する Dependabot の PR で lockfile entry の更新が欠けた場合（reusable workflow の呼び出しだけを更新する PR を除く）などで、再生成と結果の push は `.github/workflows/` の変更と同じ条件で行う
- PR 1 本の差分は追加 800 行・削除 2000 行まで（`mise run pr-size` が追加行と削除行を分けて数える）。`.gitattributes` で `linguist-generated` を付けたファイルは数えない。上限を超えたときはエージェントチームのフローで例外を設けず、必ず PR を分割する。実装担当は超過差分を push せずに止まり、レビュー担当と必須チェックは pr-size の fail をそのまま fail として扱う。hatai 本人の手操作はこの決まりの外にある。split-plan の採否は hatai が決め、指揮役は分析と分割案の作成・推薦・決定の記録を行えるが単独では承認しない。運用の手順の正本は skill `command-team`（「マージ」と「分割を認めるとき」）。pr-size の失敗したままの PR は必須チェックを通らないためキューでマージできず、投入しない
- 実装と調査のスレッドの同時枠の上限は、`agent-team.toml` の `[developers.<login>.slots]` が正本（GLM は実装と調査の合算、Devin CLI は実装の枠）。枠の消費数は、open な Issue の `agent:working` の数から、実際の停止を確認できるもの（補助記録の作業状態の印が停止中・再開処理中・再開待ちのもののうち、runbook の「ボードと巡回」の「枠の数え方」の手順で停止を確認できたものだけ。確認できないものは使用中として数える）を除いた数に、Issue を持たない入口B の調査の稼働中スレッド数（巡回記録の割り当て表から数える）を加えたもの。GLM 枠と Devin CLI 枠の内訳は Issue の `agent:devin` ラベルの有無で判定する。実装の枠を超えた分は指揮役が順番待ちにする（満杯時の優先の判断は `docs/agents/command-team-details.md` の「調査（入口B）」）
- GitHub Projects のボードの読み書きに使う人間名義の `gh` は、ホスト側の見張りだけが呼ぶ（読み取り `read:project`、書き込み `project` スコープ）。指揮役とエージェントは人間名義の `gh` を直接呼ばず、`scripts/agent-gh` も使わない。ボードの読み取りは、ホスト側の見張りが人間名義で書き出すスナップショット経由で行い、Status の書き込みはボード Status 更新キューに渡してホスト側の見張りに処理させる。真正性の境界は ADR `docs/adr/0015-board-snapshot-readonly-boundary.md` のとおり、指揮役側で `ST_RDONLY` と確認できる読み取り専用マウントに限る。スナップショットが読めない・古いとき（人間名義のスコープが無い・認証が切れたときも、書き出しが止まってスナップショットが古くなるため同じ扱いになる）、巡回はボードの状態に依存する処理だけを止め、手元の確定情報で進められる処理は続ける。止める条件と報告先（hatai への依頼）は runbook の「ボード読み取りスナップショット」に従う
- レビューの同時数の目安は、`agent-team.toml` の `[developers.<login>.review_limits]` が正本で、順番待ちの管理をしない。通常の PR のレビューは実装担当が委託するため全局管理はせず、実装担当は自分の PR のレビューを 1 件ずつ順に委託し、修正とレビューの繰り返しは直列に回す。指揮役が立てるレビュースレッド（指揮役自身の PR・fleet 外の作成者の PR・外部投入）の同時数はこの目安内に収める。待ち時間や利用上限に実害が出たら、改善ループで見直す
- GLM は終日使う。時間帯による使用制限はない。Devin CLI のセッションに時間帯・時間量の上限はない
- Devin CLI のスレッドは `mode` を `smart` までに限って立てる（`bypass` は使わない）。レビュー用の Devin CLI インスタンスではこの上限は要らず、sandbox のため権限モードは Autonomous 一択になる（「レビュー担当の権限」）。レビューへの使用は、OS レベル sandbox とドメイン許可リストで GitHub 以外への通信と任意コマンドの影響を実行時に遮断したレビュー用インスタンスに限る（手順上のルールだけでは外部通信を遮断できず、PR の説明や差分に埋め込まれた攻撃者制御の指示でレビュー環境の情報を外部へ送信しうるため）
- 実装の振り分け: 条件（定型・小規模、通常、曖昧で長い調査・デバッグ系、「Devin CLI のハーネスごと任せる」チケット。判定と effort は skill `command-team` に置く）ごとの担当の優先順位は、`agent-team.toml` の `[developers.<login>.priority.implement]`（開発者ごとの表）が正本。担当の登録情報（T3 の provider インスタンス名・モデル・effort の option と段）は `[agents.<id>]` に置く
- Devin CLI に割り当てた Issue には `agent:devin` ラベルを付け、GitHub 上で担当が見えるようにする（`agent:working` と同じタイミングで付け外し。一覧は `docs/agents/triage-labels.md`）
- SWE-2 は Devin CLI のプランの無料枠で使う。プランの無料モードの同時セッション上限（現在 2 本）は Devin Cloud のセッションの制限で、Devin CLI 経由のスレッドには適用されない。無料枠を超える利用が必要になったら、有料枠の追加か上限の見直しを改善ループで判断する
- Issue の書き方（タイトル、本文の見出し、受け入れ条件、分割、`ready-for-agent` の前のゲート、差し戻されたときの直し方）は skill `write-issue` に置く。`.github/ISSUE_TEMPLATE/agent-task.yml` はその写しで、空の Issue は作れない（`blank_issues_enabled: false`）
- 指揮役が渡すプロンプトは Issue 番号と使う skill 名だけにする。作業ルールは AGENTS.md と skill に置く。例外として、スレッドを立てる指示には担当・モデル・effort（レビューでは runtimeMode も）を示す定型の割り当ての行を入れ、実装担当は PR 本文に `Implementer:`、レビュー担当はレビュー本文に `Reviewer:` の定型の行で写す（書式は skill `command-team`）
- 指揮役が T3 で立てるスレッドには、必ず「役割・対象の番号・日本語の要約」を含むタイトル（例 `[実装] #101 …`、`[レビュー] PR #132 …`）を立てるときに付ける。タイトルが形式に合わないまま作業を始めさせない。形式と直し方は skill `command-team` の「スレッド名」
- 実装とレビューのモデル・effort は、pr-size の行数、変更パス、ラベル、修正の回数で振り分ける。しきい値は skill `command-team` に置き、改善ループで調整する。レビューの振り分け（通常・高リスク・抜き取りの条件と effort）は、実装担当がレビュー委託のときに同じ表で適用する
- 指揮役が T3 のスレッドとして動いているとき、作業をさせるスレッド（実装・調査・レビュー）の作成はネイティブの `t3_thread_launch` で行う（T3 Connect の MCP や CLI のサブプロセスを経由しない）。指揮役が Grok Bot（クラウド）のときは T3 Connect の MCP の同じ操作を使う。実行中のスレッドへの指示送信（`t3_thread_send`）はこの限りではない
- 終わったスレッドの片付け（settle）: PR を作ったスレッドはその PR をスレッドに紐付け（T3 の PR リンク）、マージで自動的に settle される。それ以外は、指揮役が毎回の巡回で、状態で決めた条件（`docs/agents/grokbot-runbook.md` の「9. 片付け」）に当たるものを `t3_thread_organize`（`action: settle`）で settle する。`needs-human` 中のスレッドは settle しない（人間が再開しうるため）
- main はルールセットで守る。API で確認できた現在値は「マージキュー」の表に置く。手順上の必須チェックは `mise run verify` と `pr-size` の成功とし、指揮役は両方を投入条件で確かめる。GitHub 側に登録されていない項目をルールセットの必須として扱わない
- エージェントの PR・指揮役が作った PR・hatai 自身が作った PR のいずれも、`pelway-review` の Approve と必須チェックと QA 合格コメントの後、admin マージの対象に当たらなければケース A・ケース B のどちらの手順かで Trunk Merge Queue に投入する。admin マージの対象に当たる PR は投入しない。hatai の admin マージの対象は、round 4 以降に達した PR（レビューのラウンド。round 4 以降も修正と再レビューを続けるが、マージは hatai の admin マージで行う）、`.github/` の下を変える PR、`fnox.toml` を変える PR の 3 つだけである（admin マージの対象はこれ以外に広げない。キューの切り戻しや、必須チェックが失敗したままの PR は対象に加えず、この 3 つのどれかに当たる PR だけが admin マージされる。`enforce_admins` の現在値は読めず、hatai の設定。未確認）。未署名コミットの既定の照合と、Trunk が未署名コミットを理由に拒否したときの停止・報告は skill `command-team` の「マージ」に従う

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
| `agents.<既存の担当>.review_instance`（`instance.review`） | 上書き不可（レビュー担当の隔離の前提。`agent-team.policy.toml` のみ。main の最新の版と dev-environment.md の照合に使う） |
| `agents.<既存の担当>.effort_option`（`effort.option`） | 上書き不可（委託の引数の組み立て規則は `agent-team.policy.toml` のみ） |
| `agents.<既存の担当>.assign_label` | 上書き不可（割り当てのラベルは `agent-team.policy.toml` のみ） |
| `agents.<新しい id>`・`priority_conditions`・`constraints` | 追加不可（警告して無視。`agent-team.policy.toml` の PR で変更する） |
| `external_participants` | 上書き不可（fleet 外の参加名義の認可は `agent-team.policy.toml` のみ。指揮役は main の承認済みの版を読む） |
| 上記以外のキー・知らない最上位キー | 警告して無視 |

合成と検証の扱い:

- 共有ポリシー固定の項目・知らないキーが `agent-team.toml` にあれば「`<file>: warning: <キー>: <理由>`」を標準エラーに出して無視する。警告と検証エラーには `agent-team.toml` の値を出さず、キー名と理由だけを出す（`effective` などの正常な出力には合成結果の値が入る）。黙って適用も黙って無視もしない
- 合成結果は検証を通す。通らなければ `validate`・`slots`・`effective` は非 0 で止まる（共有ポリシーの制約を `agent-team.toml` が下げることはできない）。`agent-team.toml` の `agents` に無い担当は合成結果に入らず、一部の CLI だけが入ったマシンでも検証を通る
- 共有ポリシーで必須の役に当たる担当（`constraints.required_agents`。現在は `codex`）が `use` で使えないときは、キー名と直し方（codex を `use` に戻すか、人が担当を割り当て直す）つきの警告を出す（自動で別の担当に回さない）。足りない必須の担当は、`slots` の標準出力の `missing <担当>` の行から見張りが `slots.json` の `missing` と watch.log の `SLOTS missing <担当>` の行に写す（機械向けの経路は標準出力の行。警告のキー名には設定ファイルのキー名が入るため、見張りは標準エラーからは拾わない）。codex が使えないあいだは skill `command-team` の「マージ」の codex 担当の条件を満たせないため、指揮役は高リスク・security=yes の仕事の着手を止める（それ以外の優先順位の仕事は止めない。正本は skill `command-team` の「割り当ての可否（blocker の確認）」）。不足の扱いは指揮役が持ち、指揮役への routing を伴う決定待ちとして指揮役が `needs-decision` を付ける。実装役は `needs-decision` を付けない

## マージキュー

マージキューとして Trunk Merge Queue を採用する。マージ待ち・検査用の merge branch の検査・マージ実行をキューに任せ、実装スレッドと指揮役がマージ完了まで張り付く負担をなくす。App・org 設定とルールセットの変更は hatai の操作であり、リポジトリに届けるのは設定ファイルと文書である。Trunk の動作の公式文書は https://docs.trunk.io/merge-queue/using-the-queue/reference.md と https://docs.trunk.io/merge-queue/getting-started.md 。管理設定は https://docs.trunk.io/merge-queue/administration/advanced-settings.md を参照する。main への追いつき方・競合時の通知・`/trunk cancel` の効果はこのリポジトリでは未確認である。

- 投入は PR への `/trunk merge` コメントで行う。ケース A（`pelway-dev[bot]` 承認済み）では指揮役が `[trunk-merge-request] head: <現在の head>` を残してコメントする。ケース B（承認が外れた・投入が断られたときの予備。Trunk が未署名コミットを理由に拒否した場合はこの予備に進まず、skill `command-team` の「マージ」の停止と報告に従う）では、指揮役が現在の head と最新の承認済み main で再確認して `[trunk-merge-precheck]` を残したあと、その確認の直後に hatai 本人が `/trunk merge` をコメントするか、trunk-io のコメントのチェックボックスに印を付ける。確認項目・記録の形・保留条件の正本は skill `command-team` の「マージ」。`pelway-dev[bot]` の現在の承認状態の記録は skill `command-team` の「マージ」の 1 か所だけに置き、ここには写さない
- キューに入ったことは `trunk-io[bot]` のコメントで確かめ、マージされたことはマージコミットの作者が `trunk-io[bot]` であることと PR の `closed`・`merged: true` の通知で確かめる。マージごとの投入記録と指揮役の巡回記録・有効な Approve・必須チェック・同じ SHA の QA 合格・admin マージ対象外の照合は skill `command-team` の「マージ」に従い、外れるものは手順違反として hatai に報告する。承認済みの bot が投入に成功したときのコメントの文言は未確認である
- `.trunk/trunk.yaml` は `mise run verify` を Trunk Merge Queue の required status に登録している（リポジトリ内で確認できる）。手順上はこれに加えて `pr-size` も投入条件として確かめる
- `.kodiak.toml` の削除は別の Issue（この Issue の対象外: #1102）。Trunk 移行前の運用に使った旧設定であり、現在の投入手順では使わない
- 役割分担: レビュー担当は従来どおり Approve・Request changes を投稿する。指揮役は Approve と必須チェックの通過と、現在の head と同じ SHA の QA の合格コメントと、admin マージの対象に当たらないことを確かめて（条件の正本は skill `command-team` の「マージ」。`[文書のずれ]` の nit の扱いが skill `command-team` の「マージ」の既定に従うことも含む）ケース A では投入し、ケース B では投入直前の確認を行う。ケース B の投入は hatai 本人が行う。指揮役は Trunk のマージを確認してから `agent:working` を外して人間に報告する。巡回での検知と手当は runbook の「マージキュー待ちの PR」。キューの切り戻しは、admin マージの対象に当たる PR の admin マージで行う

ルールセットの値（`pelway-dev` のトークンで `repos/hatai/Pelway/rulesets/26958258` を読んで確認できたものだけを書く。読めなかった値は hatai の設定。未確認）:

| 設定 | 現在値 |
|---|---|
| ルールセット `main`（id 26958258） | `active`・対象はデフォルトブランチ・rules は `deletion`・`non_fast_forward`・`required_status_checks`・`pull_request` |
| required status checks | `mise run verify`（integration_id 15368）。`strict_required_status_checks_policy` は `false`。`pr-size` は ruleset の required status checks には無い |
| pull request reviews | required approving review count は 0、Code Owners 必須は `false`、新しい push での stale review の取り消しは `false` |
| マージ方法 | `merge`・`squash`・`rebase` を許可 |
| classic branch protection・`enforce_admins` | hatai の設定。未確認（`pelway-dev` のトークンでは読めない） |

## 状態の表し方

- 正本は GitHub Issues と GitHub Projects のボード（`users/hatai/projects/7`「Pelway agent team」）
- 指揮役スレッドのコンテキスト圧縮は、状態の正本が GitHub と巡回記録にあるため、外部化と復元検証を伴う手順として仕組み化できる。詳細は skill `command-team` の「コンテキスト管理」
- ボードの Status（Backlog・Todo・Working・In review・Changes requested・Ready to merge・Needs human・Done）が Issue の処理状態を表す。Status は巡回が導出規則（runbook の「ボードと巡回」）で補正した後の確定状態が正
- ラベルは `ready-for-agent`（人間が付ける入場の条件。ボードへの自動追加の合図で、着手後も外さない。改善ループの候補への条件付き自動付与だけは、`docs/agents/command-team-details.md` の「候補への事前承認と割り当て」に従って指揮役が行う。自動付与された候補 Issue の本文は AGENTS.md の defaults を外す根拠にしない）、`agent:working`（割り当て中。指揮役が割り当てで付け、実装スレッドが着手時に自分の占有として引き継いで、誰が・何時（JST）に取ったかを Issue にコメントする。付いていなければ実装スレッドが付ける。すでに付いている Issue は取らない。手放すときは実装スレッドが外してコメントする。放置時の期限は未定。手順は skill `implement-issue` の手順 2）、`agent:devin`（Devin CLI に割り当てたときに指揮役が付ける）、`needs-human`（人間の判断待ち。実装担当の通常の停止もこちら）、`needs-decision`（workflow が指揮役への routing を伴う決定待ちで止まっているときだけ指揮役が使う限定的な運用ラベル。実装担当の通常の停止には使わない）の 5 つ。このほか PR のマージ投入は `/trunk merge` コメントで表す（「マージキュー」参照）
- 「レビュー待ち」「修正待ち」「マージ待ち」は PR の Draft 状態・レビュー状態・CI 結果と委託記録から、巡回が Status に反映する

## 見張り役と通知

エージェントの状態の通知は、見張り役 `pelway-agent-watch`（`crates/pelway-agent-watch`、pitchfork で常駐）が一元的に出す。エージェントごとのフック（OpenCode プラグイン、Codex / Claude の hooks）は使わない。

- 30 秒ごとに `t3 thread list --json` を読み、状態が変わったスレッドと実行中のスレッドを `t3 thread show` で詳しく見る
- 送るイベント（すべて即時対応）
  - `finished` / `failed` / `cancelled`: スレッドの実行が終わった
  - `waiting`: 承認や入力の待ちが発生した
  - `stalled`: 次のどれか。理由を `stall_reason` に入れる
    - `no-activity`: 実行中のまま 45 分更新がない
    - `ci-failed-twice`: `agent/` ブランチで verify が 2 回続けて失敗した（5 分ごとに `gh run list` で確かめる）
- payload は `pelway.agent-watch/v1`。スレッド ID、ブランチ、`issue_number`（`agent/<番号>-` から取る）、`round`（スレッドの実行回数）、`report`（最後の返答が `キー: 値` 形式 8 行以内のときだけ、その本文）を含む
- 同じ出来事からイベントを作るのは 1 回だけ。送れなかったものは送信待ちの列に残して送り直す（受け手には重複して届きうる）。受け手が直らない失敗（HTTP 400・404・413）を返したものは送り直さずに列から外す（受信箱には書かれる。受信箱に書けなかったものは、書けるまで状態に残して書き直す。上限 100 件で、超えたら古いものから捨てる）。送り直せる失敗が続く間は、送り直しの間隔を 30 秒から失敗のたびに倍にし、上限は 15 分（`docs/dev-environment.md`「pitchfork について」）。状態は `~/.local/state/pelway/agent-watch.json`（既定の場所。`XDG_STATE_HOME` を設定したときの場所は `docs/dev-environment.md`「pitchfork について」を参照）に置く
- 同じ知らせを、T3 のスレッドとして動く指揮役のための受信箱（共有の git dir の `pelway/conductor-inbox.jsonl`）にも 1 行ずつ書き、ホストの登録ファイルに登録された指揮役のスレッドへ決まった文を送って起こす（Issue #555。人間が立てたスレッドの知らせで起こすのは `failed`・`waiting`・`stalled`・報告のある `finished` のときだけで、それ以外は受信箱に書くだけ。Issue #727。形は `docs/agents/notify-payloads.md`「指揮役の受信箱」、動き方は `docs/dev-environment.md`「pitchfork について」）
- レビューのラウンドの数え方は skill `command-team` の「レビューのラウンド」、ラウンドサマリーの `<R>` の付け方（引き継いだスレッドと仕様見直しの数え直しのときを含む）は skill `implement-issue` の手順 9 のとおり。ラウンドの回数では止めず、must-fix が残る限り修正と再レビューを続ける。round 4 以降のセキュリティ停止は skill `command-team` の「レビューのラウンド」のとおり。レビューの effort は、セキュリティと仕様の PR では 1 回目から上げておく（3 回目で改めて上げる運用はやめる）。人間のレビューによる修正（指揮役が `t3 thread send` で伝える）の回数も同じラウンド数に数える。レビューの `[文書のずれ]` の nit だけを直す round（skill `review-pr`・`implement-issue`）は、この回数に数えない（その後のレビューの委託も数えない）。この再対応のラウンドサマリーには、直前の同じラウンドの `<R>` をそのまま使う

## 停止・迷走への対処

- `stalled` を受けたら、Grok Bot は状況を要約して Issue にコメントし、`needs-human` を付けて部屋で人間に知らせる
- しきい値は `docs/agents/grokbot-runbook.md` で調整する

## GitHub からの通知

- `notify-grokbot.yml` が送るのは、PR の作成（`opened`・`ready_for_review`）と push（`synchronize`）、クローズ（マージを含む）、レビューの投稿（OWNER / MEMBER / COLLABORATOR のもの）、verify と nightly（main の総点検）の完了だけ
- payload に `urgency` を付ける。`digest`（まとめにだけ反映）は workflow_run の成功（verify・nightly）、Approve のレビュー、PR への push（`synchronize`）。それ以外は `immediate`。`synchronize` は同じ PR・同じ head sha では 1 回だけ送る
- Grok Bot は `digest` を 9:00 と 18:00（日本時間）の 1 日 2 回のまとめにだけ反映する。部屋で聞かれたときはその場で答える

## レビュー担当の権限

- レビュー担当は PR のコードを実行しない。PR の head は worktree に取り出さずに読み、verify と pr-size は PR のチェック（CI）の結果で判断する（PR のコードはレビュー担当の秘密鍵を読めるため）
- 通常の PR のレビューは、実装担当のスレッドが `delegate_task` でレビュー専用プロバイダーの子タスクとして委託する（`role: "review"`、権限は Codex・Claude では `auto-accept-edits`、Devin CLI では `approval-required`、worktree は独立 checkout。手順は skill `implement-issue`）。委託の子がレビュー専用プロバイダーの sandbox（ネットワークを GitHub だけに絞る権限プロファイル）を継承することを、`docs/dev-environment.md` の確認手順で確かめてから使う
- 指揮役が立てるレビュースレッド（指揮役自身の PR・fleet 外の作成者の PR・外部投入）は、従来どおりトップレベルのスレッドとして worktree を main から立てる（runbook の「レビューを始める」）
- レビュースレッドは Codex のレビュー用インスタンス（`agent-team.policy.toml` の `[agents.codex].review_instance`）で動かす。ネットワークは `api.github.com` と `github.com` だけに絞る（Codex の `network_proxy` と、レビュー担当専用の home `~/.codex-review/config.toml` の権限プロファイル `review`。T3 本体の MCP サーバーと Codex の GitHub 連携もこの home で止める。設定は `docs/dev-environment.md` の「レビュー担当の Codex」）
- Codex のレビュースレッドは T3 の権限 `auto-accept-edits`（Codex の `workspaceWrite`）で立てる。`full-access` ではコマンドが sandbox の外で動き、ネットワークの制限が効かない。この権限では `.git` が読み取り専用になるので、PR の側のファイルは GitHub API で読む
- Claude のレビュースレッドは Claude のレビュー用インスタンス（`agent-team.policy.toml` の `[agents.claude].review_instance`）で動かす。skill `review-pr` をそのまま使い、使えるコマンドを読み取り系の `git` と `scripts/agent-gh review` に絞り、ネットワークを `api.github.com` と `github.com` だけに絞る。設定と確認の方法は `docs/dev-environment.md` の「レビュー担当の Claude」。確認が済むまでは使わない
- Devin CLI のレビュースレッドは Devin CLI のレビュー用インスタンス（`agent-team.policy.toml` の `[agents.devin].review_instance`）で動かす。skill `review-pr` をそのまま使い、T3 の runtimeMode は `approval-required` にする。Devin CLI 公式 sandbox の権限モードは Autonomous 一択になる（`bypass` は使わない）。このインスタンスは起動ラッパーで `DEVIN_SANDBOX=true` と専用設定（ドメイン許可リスト・permissions deny）を付けて立ち上がり、GitHub 以外への通信とワークスペース外への書き込みを実行時に遮断する。仕組みと採用の条件（確認の記録）は `docs/dev-environment.md` の「レビュー担当の Devin CLI」
- 委託・起動で読んだ `[agents.<担当>].instance.review` は、main の最新の版の `docs/dev-environment.md`（読めなければ委託・起動しない）の「レビュー担当の Codex」「レビュー担当の Claude」「レビュー担当の Devin CLI」の節が名指すインスタンスと一致するものだけを使う。一致しなければ委託・起動しない
- Devin CLI が実装した PR には Devin CLI のレビューを付けない。同じモデル系列が自分の出力を採点する偏りを避ける
- 指揮役はレビューを兼ねない。指揮役が作った PR もレビュースレッドに回す
- CI 上で動かす助言セキュリティレビューの起動の認可と実行の隔離は `docs/agents/ci-security-review.md` に定める

## 実装担当の権限

- 実装スレッド（T3 の worktree スレッドで動く opencode と Devin CLI の実装用インスタンス（`agent-team.toml` の `[agents.devin].instance.implement`））は OS レベルの sandbox の中で動かす。遮断は `scripts/agent-sandbox/sandbox-shell`（bwrap）が行い、エージェント側の権限設定は補助層とする。仕組み・導入・確認の方法は `docs/dev-environment.md` の「実装担当の sandbox」
- opencode の実装スレッドは、グローバルプラグイン `pelway-sandbox` が全シェルコマンドを bwrap 経由にし、ファイルツールの worktree 外への書き込みと秘匿パスの読み取りを拒否する。適用は `~/.t3/worktrees/` 配下のセッションに限る
- Devin CLI の実装スレッドは、実装用インスタンスの `commandPath` に指定した `devin-impl` ラッパーが `devin acp` プロセス自体を bwrap で包んで起動する。Devin 内蔵の `--sandbox` は、exec の通信先が GitHub 系のみになる挙動のため実装スレッドでは使わない（レビュー用インスタンスとは別方式）。exec のコマンドは `.devin/hooks.v1.json` のフックでネストした sandbox に送り、`credentials.toml` 等の devin 用資格情報を agent のコマンドから分離する
- sandbox 内では、書き込みはセッションの worktree・共有 git dir・`/tmp`・ツールキャッシュに限られ、`sudo` 等の昇格はできず、`~/.ssh`・`~/.gnupg`・`/mnt` 等の秘匿パスは見えない。共有 git dir の `config`・`hooks/` は read-only のまま
- ネットワークは制限しない（hatai の判断。調査の自由度を優先し、現時点では許可リストにしない）
- 実装スレッドの T3 権限モード（runtimeMode）は sandbox と独立して選んでよい。bwrap が境界を担うため、承認プロンプトの有無がホストへの影響範囲を変えない
- 実装スレッドが sandbox を自身で無効化する経路は塞ぐ。リポジトリ同梱の `opencode.json`・`.opencode/`・`.devin/config.json` は sandbox が read-only でマウントし、worktree 内からプラグイン無効化や `.devin` の permissions/hooks の追加をできなくする

## 役割別スキルの呼び出し

- 役割別スキルは、プロンプトで名前を指されたときだけ使う。対象は `command-team`・`implement-issue`・`review-pr`・`verify-pelway`・`investigate-bug` とし、description の明示指名限定の文を同じ意味として扱う
- 名前を指されたエージェントは `.agents/skills/<name>/SKILL.md` を読んで適用する。この読んで適用する形が呼び出しの契約であり、Skill ツールの一覧や起動可否に依存しない
- 名前を指された場合でも、役割ごとに定められた手順の取得元を優先する。委託レビューでは、worktree の版ではなく GitHub API で解決した main の承認済みの版に従う
- 適用中の手順が節を指定して参照するときは、その参照に従う。参照を読むことと、その参照先の役割としてスキルを呼び出すことは区別する
- `disable-model-invocation: true` は対象スキルに付けない。Claude Code 2.1.348 ではこのフラグがあるとスレッド内のモデルによる名前指しの Skill 呼び出しが拒否されるため、明示指名限定は description とこの節の契約で運用する

## 指揮役の運用ルール

- イベントごとの対応表は `docs/agents/grokbot-runbook.md`、毎サイクルの判断の手順は skill `command-team`
- Grok Bot のルーティンとメモリには「この runbook を読んで従う」とだけ書く
- 見張りと状態は、リポジトリのスクリプト（`pelway-agent-watch`、代行時は `scripts/conductor-watch.sh`）と `~/.local/state/pelway/` に置く。セッションの一時フォルダに置かない。巡回状態の補助記録 `patrol-state.json` と指揮役が持つ項目の記録 `patrol-items.json` は、sandbox 内の指揮役からも読み書きできるよう、リポジトリの共有 git dir（`git rev-parse --git-common-dir`）内の `pelway/` に置く（git の管理対象外。Issue #477）

## 改善ループ

- 対象は指揮役・実装担当（opencode＋GLM、Devin CLI＋SWE-2）・レビュー担当（Codex、Devin CLI、Claude）の両側
- 材料は、実装担当が残す実装者メモ（元の Issue の implementer-record コメント、skill `implement-issue` の手順 5）を一次情報とし、レビューの指摘・差し戻しとセッションの記録で裏を取る。食い違ったら成果物とセッションの記録を優先する
- 学びとルールは両方のツールが読む共有層（`AGENTS.md`、`.agents/skills/`、`docs/`、`agent-team.policy.toml`、`agent-team.toml.example`）だけに書く。`.claude/skills/<name>` は `.agents/skills/<name>` へのシンボリックリンクにし、差分ゼロを確かめる
- 効果は GLM と SWE-2 の成果物でも測る（同じ種類のレビュー指摘・差し戻しの減少）。古い学び・矛盾する学びは改善のたびに直すか消す
- 手順は skill `command-team` の手順 4

## 導入の段階

1. リポジトリ側: AGENTS.md・skill・Issue Form・ラベル・PR サイズ検査・ブランチ保護・エージェント用アカウント
2. 見張り役と通知: 見張り役の常駐、旧来のフックの廃止、GitHub 通知の絞り込み
3. Grok Bot の runbook とレビュー担当の sandbox
4. 試運転: #59 と #62 を 800 行以下の積み重ね PR に分割する
