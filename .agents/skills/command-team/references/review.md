# 変更の段階とレビュー担当

skill `command-team` の「変更の段階」「レビュー担当と effort」「レビュースレッドの settle」「レビュー待ちの滞留」で、段階を決める・レビューを委託する・後片付けをするときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

## 変更の段階

PR ごとに変更の段階を 1 つ決め、レビュー担当・QA・ラウンドの上限をその段階に合わせる。この節が段階の正本である。

| 段階 | 当てはまる変更 | レビュー担当 | QA | ラウンドの上限 |
|---|---|---|---|---|
| 軽 | 文書・スキルの文言・作業記録・文言の試験（`*-docs.test.sh`）だけ。レビュー・QA・マージの手順を定める文書（一覧は判定スクリプト）と、ほかの試験は除く | codex の 1 名（抜き取りは付けない） | 不要 | 2 |
| 標準 | 軽にも重にも当たらない変更 | 「通常」の 1 名と、当たる番号では抜き取り | 要る（下の「小さな標準」の条件を満たせば不要） | 3 |
| 重 | 認証・認可・権限・承認、秘密情報、外部通信・sandbox、テナント分離、DB、監査、`unsafe`、`.github/`、`scripts/agent-gh`、`AGENTS.md`、`agent-team.policy.toml` の変更。文書でも、権限・承認・レビューや QA の要否・マージの条件・止まる条件・sandbox・秘密の扱いの意味を変えるもの | `high_risk` の使えるもの全て | 要る | 6 |

- 決め方: 承認済み main の版の `.agents/skills/review-pr/high-risk-triggers --tier` に変更ファイルの全件（rename 前のパスを含む。`pulls/<M>/files` を `--paginate` で読む）を渡し、出た段階を下限とする。そのうえで差分の内容が重の行に当たれば重に上げる。迷うものは上の段階にする。スクリプトの結果より下げない。
- 実装担当は委託の前に決め、レビュー担当は自分で決め直してレビュー本文の `Tier:` の行に書く。食い違えば高い方を使い、足りないレビュー担当を同じ head に追加で委託する。段階は PR の途中で下げない。
- 軽の PR では、止まらずに終わるなら実装者メモも要らない（skill `implement-issue` の手順 5）。
- QA を省けるのは、軽の PR か小さな標準の PR だけである。指揮役がキュー投入の前に確かめる。条件を 1 つでも確かめられない PR と、fleet 外の作成者の PR には QA が要る。
  - 軽の PR: 現在の head のスクリプトの結果が `tier=light` で、現在の head への有効な Approve のすべての本文が `Tier: light` である。
  - 小さな標準の PR: 次の 5 つをすべて満たす。1〜3 は承認済み main の版の `high-risk-triggers --qa` が `qa=waivable` を返すことで確かめる。
    1. `--tier` の結果が `tier=standard` である。
    2. 変更したすべてのパス（rename 前のパスを含む）が、軽の判定で認めるファイル、手順を定める `.md` の文書、`*.test.sh` のどれかで、`crates/`・`client/` の外にある。
    3. PR 全体の追加と削除の合計が 50 行以内である。
    4. 現在の head への有効な Approve のすべての本文に、`Tier: light` か `Tier: standard` の行と、`QA-waive: yes` の行がある。QA が見る受け入れ条件と確かめ方を弱める変更は、レビュー担当がこの行で引き受ける（skill `review-pr` の手順 4）。
    5. 作成者が fleet 外でない。
  - `--qa` の入力は `scripts/agent-gh dev api --paginate repos/hatai/Pelway/pulls/<M>/files --jq '.[] | "\(.additions)\t\(.deletions)\t\(.filename)", (.previous_filename // empty | "0\t0\t\(.)")'` で作る。

## レビュー担当と effort

| 条件 | レビュー担当（`[developers.<login>.priority.review]` の対応するキーの並びと `[agents.<担当>]` の登録情報。優先順位の並び・使える担当・モデルは委託・起動のたびに共有ポリシーとマシン設定を合成した結果（`scripts/agent-team-config effective <login>`。土台は main の承認済みの版の `agent-team.policy.toml`、マシン設定とスクリプトは本体の checkout の版で、skill `coordinate-review` の「レビュー委託の形式」と同じ読み方）から読み、`review_instance`（`instance.review`）・`effort_option`（`effort.option`）は main の承認済みの版の `agent-team.policy.toml` から読み（承認の必須条件は toml には無いため「マージ」の決まりを使い）、読めなければ委託・起動を止める。読んだ `[agents.<担当>].review_instance` が main の最新の版の `docs/dev-environment.md`（読めなければ委託・起動を止める）の「レビュー担当の Codex」「レビュー担当の Claude」「レビュー担当の Devin CLI」の節が名指すインスタンスと一致しなければ、委託・起動を止める） |
|---|---|
| 軽: 「変更の段階」が軽 | codex の 1 名。PR 番号の偶奇の交互は使わない（codex の有効な Approve が「マージ」の条件なので、ほかの担当の番にするとレビューが 2 人になるため）。codex を使えないときは、ほかの担当に回さない。`missing` に codex があれば skill `implement-issue` の「止まる条件」の行のとおり Draft のまま止まり、`保留中:` の間は委託せずに人間に知らせる |
| 通常: 「変更の段階」が標準 | `normal` の先頭から PR 番号の偶奇で交互（偶数は先頭、奇数は次）。使えない担当（下の確認ゲート）の番では `normal` の先頭の担当に回す |
| 高リスク: 「変更の段階」が重 | `high_risk` の使えるもの全て |
| 抜き取り | PR 番号を 4 で割った余りが 0 の標準の PR には `sampling` の担当も付ける（ほかのレビュー担当の見落とし率の測定のため） |

## 主担当の継続（Issue #1028 の試行）

開始・終了・指名コメント（`[review-owner] primary-agent=<agent> secondary-agent=<agent>`）・引き継ぎ台帳・抜き取りの独立性確認・測定・巻き戻しの正本は `docs/agents/command-team-details.md` の「主担当の継続の 2 週間試行」とする。開始記録が無い間と試行期間の外では適用せず、上の表どおりに担当を選ぶ。

- 試行期間中は、PR ごとに主担当・副担当の agent を固定する（2 回目以降は model の格上げや effort 引き上げは可だが、交代は枠切れ・環境故障（`missing` / 確認保留）・hatai の指示のみ）。
- 交代時は副担当を次の主担当にし、交代後の最初の委託前に引き継ぎ台帳を残す。`wrong runtime`・runtimeMode の拒否・`設定の不備:` は環境故障に含めない。
- 高リスクの追加担当・抜き取り（重複時は `sampling: skipped`）・マージ関門で必要な codex は免除しない。Devin CLI が実装した PR では Devin CLI を主担当にも副担当にもしない。
- ラウンドサマリーへの記録形式は skill `coordinate-review` の「ラウンドサマリー」に従う。

## 委託の実施と環境の確認

- この表の適用は指揮役だけでなく実装担当も行う。実装担当はこの表でレビュー委託（`delegate_task`）の担当と effort を決め、Assigned 行に写す（skill `implement-issue` の手順 8）。標準の PR の担当と抜き取りの判定は PR 番号だけで決まり、割り当ての記録への記入は不要（実装担当の分は省く。指揮役が立てた分だけ記録する）
- レビューを `delegate_task` で委託するとき（実装担当の手順 8、指揮役が実装担当の代わりに委託するとき。指揮役は委託元の worktree が `main` のコミットにあることを確かめる。指揮役自身の PR・fleet 外の作成者の PR・外部投入のレビュースレッドは委託せず、runbook の「レビューを始める」で立てる）は、呼び出し形式、レビュー専用インスタンスの照合、開始時の設定チェック、委託・遅延実行タスクの陳腐化ガード、委託先の worktree に手順書が無いときの取得、委託記録と `run=` の対応付けを skill `coordinate-review` に従って行う。レビュー専用インスタンスの実値が一致しなければ、委託・起動しない。手順書をどちらの版でも取得できなければ、推測で補わず、取得できなかったパスとエラーを返答に書いて止まる。担当と effort はこの節の表で決める。
- 開始時の設定チェックに失敗したレビュー（`verdict: failed` で `error:` が `設定の不備:` で始まるもの）は結果を採用せず、立て直さず、人間に知らせる（`docs/agents/grokbot-runbook.md` の「レビューの verdict ごとの対応」の `failed` の行）。投稿済みのレビューの数え方は「hatai のレビューの扱い」の「有効な Approve」が正本である。
- Devin CLI が実装した PR には Devin CLI のレビューを付けない。通常の番が Devin CLI でも `normal` の並びで Devin CLI 以外の先頭の担当に回し、高リスクの PR でも `high_risk` から Devin CLI を外す。
- Devin CLI のレビュー担当は確認済み。確認記録と運用条件は `docs/dev-environment.md`「レビュー担当の Devin CLI」。記録が消えた場合や運用条件（runtimeMode `approval-required`、モデル固定、専用設定ルート）を満たせない場合は、Devin CLI を使わず、通常は Codex、高リスクは Codex と Claude で回す。
- Devin CLI のレビュースレッドでは、runtimeMode は `approval-required`、モデルオプションは `mode` だけを受け付ける（effort の option は渡せず、effort の引き上げは行えない。`agent-team.toml.example` の `[agents.devin]` の注記も参照）。sandbox のため Devin 側の権限モードは Autonomous 一択で、`mode` は省略してよい。設定は `docs/dev-environment.md` の「レビュー担当の Devin CLI」。
- レビュー担当の確認ゲート（更新後の保留）。codex 担当は Codex・T3・`~/.codex-review` のどれか、claude 担当は T3・Claude Code・`~/.claude-review` のどれかを更新したら、`docs/dev-environment.md` の対応する確認（Codex は「専用 home での確認」、Claude は「レビュー担当の Claude」の MCP のツールと組み込みのツールの確認）が済むまで使わない（T3 の更新では両方が同時に保留になりうる。そのときは人間に知らせる）。更新を予定しているときは、更新の前に、影響を受ける側の節に `保留中:` の行を置き、その行が main に載るまで更新を始めない（行が main にあれば、委託や起動・再開の直前に main の最新の版を確かめるすべての割り当て元が保留を見られる）。更新済みと後から気づいたときは、気づいた者（人間か指揮役）が同じ行を置いてから確認を行い、その行が main に載るまでは、指揮役が動いている実装担当に直接伝え、委託元となりうるスレッドの新規の起動・再開を行わない（指揮役自身の起動でも同じ）。指揮役と実装担当は、委託やスレッドの起動・再開の直前に、main の最新の `docs/dev-environment.md` で、割り当てる担当と回し先の両方の節（「専用 home での確認」と「レビュー担当の Claude」）の `保留中:` の行の有無を確かめる。保留の間は、軽の PR を除き（上の表の「軽」の行）、使えない担当の番とその担当への回し先をもう片方の担当に回し（Codex の保留なら Claude、Claude の保留なら Codex）、両方使えなければ人間に知らせる。
- Claude のレビュー担当は確認済み。確認記録は `docs/dev-environment.md`「レビュー担当の Claude」の「確認手順の結果（記録欄）」。記録が消えた場合は、記録が戻るまで Claude を使わず Codex だけで回し、高リスクの PR は人間に知らせる。
- 抜き取りの実施が 10 件に達するか、抜き取りの開始から 4 週間が経つか、どちらか早い方になったら、`docs/agents/command-team-details.md` の「レビュー担当の段階移行」に従って見落とし率を集計し、高リスク PR の複数レビュー体制の有効化を判断する。
- effort は、追加行が 200 以下で高リスク（セキュリティの境界）・仕様（正本 `docs/superpowers/specs/` と ADR `docs/adr/` を変える）の PR でなければ既定、それ以外は `high`。セキュリティと仕様の PR では 1 回目から effort を上げておく。同じ PR の 2 回目以降のレビューは 1 段上げる。3 回目のレビューで改めて effort を上げる運用はやめる（skill `implement-issue` の手順 9 も同じ）。
- Codex のモデル（選び方の正本。ほかの文書はここを参照する）: 委託のたびに、上の材料（追加行数、高リスクかどうか、レビューの回数）に security-review を行うかどうかと文書だけの PR かどうかを加えて、次の表から 1 つ選び、Assigned 行と `target.model` に写す。上から順に見て、最初に当たった行のモデルを使う。

  | 条件 | モデル |
  |---|---|
  | 追加行が 200 を超える、高リスク（上の表の高リスクの条件）、security=yes のレビュー（Assigned 行に `security=yes` がある、または skill `review-pr` の手順 2 で security-review を行う条件のどれかに当たる）、または同じ PR の 3 回目以降のレビュー | `gpt-6.2-sol` |
  | 文書だけの PR | `gpt-6-luna` |
  | それ以外（追加行が 200 以下で、高リスクでないコードの PR） | `gpt-6.1-terra` |

  - 文書だけの PR は、変更したファイルがすべて Markdown（`*.md`）の PR とする。確かめ方は `scripts/agent-gh dev pr diff <M> --name-only` の全行が `.md` で終わること。試験・スクリプト・設定ファイルが 1 つでも含まれれば、文書だけではない。
  - `gpt-6.2-astra` は使わない。コストが `gpt-6.2-sol` の 4 倍で、セキュリティの評価（SEC-Bench Pro）は `gpt-6.2-sol` の方が高いため（出典は Issue #563）。
  - 根拠: OpenAI の公式の資料で、`gpt-6.2-sol` は PR のレビューに勧められている。`gpt-6.1-terra` は速く効率的だがコードの評価が `gpt-6.2-sol` より低い。`gpt-6-luna` は最も安く、量の多い作業向け（出典は Issue #563）。
- Claude のモデル（選び方の正本。ほかの文書はここを参照する）: 委託・起動のたびに、合成結果の `[agents.claude].models` の先頭のモデルを使う（テンプレート `agent-team.toml.example` では `claude-opus-5-5`。`agent-team.toml` で `models` を絞っているときは、その先頭を使う）。高リスクのレビューと抜き取り（見落とし率の測定）の両方で一貫した基準を保つため、条件別の使い分けは行わない。
- 複数のレビュー担当を付けた PR で判定が割れたら（approve と request-changes が混ざったら）、マージせず、修正側（request-changes）の指摘を優先して対応する。セキュリティの指摘は特に修正側を優先する（「レビューのラウンド」）。Issue にそれぞれの要点をコメントし、request-changes 側の must-fix に対応する修正をそのまま進める（判定が割れたこと自体では人間へのエスカレーションは不要）。ただし、判定が割れたときも「レビューのラウンド」の round 4 以降のセキュリティ停止が優先する（条件と止まり方はその節）。実装担当が委託した複数レビューで割れたときも同じで、実装担当が修正に進む（skill `implement-issue` の手順 9）。

## レビュースレッドの settle

レビューが終わったレビュースレッドを未 settle のまま残さない（runbook 9 の「片付け」と同じ決まり。settle しないと worktree も残る）。settle は `t3_thread_organize`（`action: settle`）で行う。

- verdict を読んだら、指揮役が自分で立てたレビュースレッド（指揮役自身の PR・fleet 外の作成者の PR・外部投入）を settle する
- 次のラウンドのレビュースレッドを立てたら、置き換わった前ラウンドのレビュースレッドを settle する
- 実装担当の PR のレビュー（実装スレッドが `delegate_task` で立てた子タスク）は実装スレッドの内側で settle される（skill `implement-issue` の手順 8）。指揮役は settle しない
- `needs-human` 中のスレッドと、止まっている・迷走中のスレッドは settle しない

## レビュー待ちの滞留

レビュー待ちの滞留は、PR ごとに skill `pr-watch` の `pr-digest` を出し、`review-wait` 行（レビュー待ちの経過時間と起点の時刻）で機械的に検出する。起点は PR が最初にレビュー可能になった時刻で一意に決まり、レビュー担当の再割当では戻らない（形式は skill `pr-watch`）。

- 経過が目安の 24 時間を超えた PR の対応は、その時点の指揮役（正本の Grok Bot、代行中は代行者）が責任を持つ。責任の持ち方は、対象によって次のとおりその場で決めて実行することである。
  - 実装担当の PR: レビューの委託は実装担当の内側で進むため、まず実装スレッドの状態（実行中か・レビュー委託の子を待っているか・止まっているか）を `t3 thread list` と `t3 thread show` で確かめる。止まっていれば再開の指示か runbook 7 のエスカレーション、実装スレッドが動けないときは外部投入（`docs/agents/command-team-details.md` の「外部からのレビュースレッド投入」）へエスカレーションする
  - 指揮役自身の PR または認可条件を通った fleet 外の作成者の PR: レビュー担当を割り当てる（上の「レビュー担当と effort」で決める。レビューの同時数は目安で、順番待ちの管理はしない — 正本の「制約」）
- 24 時間は目安であり、超えた時点で必ず上のどちらかを取る。何もしないまま放置しない。値は運用実績で見直す。
