# 人間が直接行う操作の一覧

AI 開発チームの運用で、人間（hatai）が直接行う操作を正本の文書から拾い、操作ごとに Grok Bot 経由にできるかの提案を付けた一覧。経路を実際に変えるのは、hatai が末尾の「hatai が決めること」で選んだものごとに、別の Issue で行う。

## 数えた基準

- 基準のコミット: `3afed98359f4d521166cd1faa9cb63b9f64a2ad2`。この文書の `パス:行番号` は、すべてこのコミットの行番号。H40〜H42 はこの数え方の外で足した行で、出どころを見出しで書く。H34〜H36 は使わなくなった設定の操作で、もう行わない（`docs/dev-environment.md`「使わなくなった設定と片付け方」）。H10・H11 も、レビューとマージの決まりから外れた操作で、もう求めない。行は、提案と hatai の選択の記録として残す（今の決まりは `AGENTS.md`「Agent workflow」の「PR size」と「Merge」）
- 対象のファイル（12 個）: `AGENTS.md`、`docs/superpowers/specs/agent-team.md`、`docs/agents/grokbot-runbook.md`、`docs/agents/command-team-details.md`、`docs/agents/conductor-context.md`、`docs/agents/triage-labels.md`、`docs/dev-environment.md`、`.agents/skills/command-team/SKILL.md`、`.agents/skills/write-issue/SKILL.md`、`.agents/skills/implement-issue/SKILL.md`、`.agents/skills/investigate-bug/SKILL.md`、`.agents/skills/review-pr/SKILL.md`
- 拾う行: 基準のコミットで次の `git grep` に当たる行の全部

```bash
git grep -n -E 'hatai|人間|濱田|human' 3afed98359f4d521166cd1faa9cb63b9f64a2ad2 -- \
  AGENTS.md \
  docs/superpowers/specs/agent-team.md \
  docs/agents/grokbot-runbook.md \
  docs/agents/command-team-details.md \
  docs/agents/conductor-context.md \
  docs/agents/triage-labels.md \
  docs/dev-environment.md \
  .agents/skills/command-team/SKILL.md \
  .agents/skills/write-issue/SKILL.md \
  .agents/skills/implement-issue/SKILL.md \
  .agents/skills/investigate-bug/SKILL.md \
  .agents/skills/review-pr/SKILL.md
```

- 当たった行: 243 行（`docs/dev-environment.md` を除く 11 ファイルで 206 行、`docs/dev-environment.md` で 37 行）
- 当たった行ごとに、人間が直接行う操作かを次の決まりで判定し、操作なら一覧の行の「出どころ」に、操作でなければ「操作ではない行」に入れる。1 行が複数の操作に当たるときは、当たる一覧の行すべての出どころに書く
  - 操作にするもの: 人間が手で行う操作、人間の名義か資格情報で行う操作（指揮役が人間の名義の `gh` で行うものを含む）、人間の判断が出るまで作業が止まる判断と、その判断の記録
  - 操作ではないもの: hatai がパス・URL・リポジトリ名の一部としてだけ現れる行、ラベル名や Status 名（`needs-human`・Needs human など）だけの言及、人間に知らせる・報告するだけの行、人間の側に操作が生じないエージェントの手順
- 出どころと「操作ではない行」の `パス:行番号` は、どれもバッククォートで囲んだ 1 語で書く。漏れは次で数え直せる（出力が無ければ漏れは 0 件）

```bash
git grep -n -E 'hatai|人間|濱田|human' 3afed98359f4d521166cd1faa9cb63b9f64a2ad2 -- <対象のファイル> | cut -d: -f2,3 | sort -u > hits.txt
grep -oE '`[^`]+:[0-9]+`' docs/agents/human-actions.md | tr -d '`' | sort -u > cited.txt
comm -23 hits.txt cited.txt
```

- 提案の値
  - できる: 人間が部屋で Grok Bot に伝え、Grok Bot が操作すれば足りる
  - 条件付き: 書いた条件を満たすときだけ Grok Bot 経由にできる
  - できない: 理由が権限（GitHub App の権限、admin）、PC の物理的な操作、`#603` の必ず人間に聞く範囲のどれかに当たる。理由の欄の先頭にどれに当たるかを書く
- `#603` は、実装担当の止まりと承認の待ちを Grok Bot に渡す流れの Issue。`#603` の必ず人間に聞く範囲は、`.github/workflows/` の変更と push、sandbox の外での実行、秘密・外部への接続、admin マージ、名義の異常、Prior art first の方式の選択。一覧の提案と理由はこの範囲で判定したもので、今の範囲は後の「権限境界」の 4 つ
- 「部屋」は人間と指揮役の会話（runbook の「11. 代行」では、代行中の代行者と人間の会話を指す）

## 一覧

| ID | 人間がすること | 出どころ | 今の経路 | 提案 | 理由 | 経路を変えるのに要る変更 |
|---|---|---|---|---|---|---|
| H01 | Issue を起票する（Issue Form `agent-task`、skill `write-issue`） | `docs/superpowers/specs/agent-team.md:18`、`docs/superpowers/specs/agent-team.md:30`、`.agents/skills/write-issue/SKILL.md:13` | GitHub: Issue Form で Issue を書く | できる | 指揮役はすでに skill `write-issue` で起票している（skill `command-team` の「決まり（毎回守る）」）。人間が部屋で頼んだ内容を Grok Bot が起票すれば足り、入場の承認は H02 に残る | 文書（仕様の「人間が行うのは次の 3 つだけ」の 1） |
| H02 | 起票した Issue に `ready-for-agent` を付ける（入場の承認） | `docs/superpowers/specs/agent-team.md:18`、`docs/superpowers/specs/agent-team.md:30`、`docs/superpowers/specs/agent-team.md:103`、`.agents/skills/write-issue/SKILL.md:24`、`.agents/skills/write-issue/SKILL.md:187`、`.agents/skills/command-team/SKILL.md:48` | GitHub: Issue のラベルを付ける。指揮役が付けるのは人間に委任されたときだけ | 条件付き。条件: 人間が部屋で承認を述べ、Grok Bot がその言葉の引用・述べた時刻・目印（`#603` の `<!-- grokbot-human-decision -->` と同じ形）を含むコメントを Issue に書いたとき | 委任の枠（skill `write-issue` の「指揮役は人間に委任されたときだけ」）がすでにあり、委任の記録の形を決めれば足りる | 文書（skill `write-issue` の手順 6・7、仕様の「状態の表し方」、`triage-labels.md`） |
| H03 | 調査の報告の後、指揮役が起票した Issue を `ready-for-agent` で承認する | `AGENTS.md:33`、`docs/superpowers/specs/agent-team.md:54`、`docs/agents/command-team-details.md:61` | GitHub: 報告の Draft PR を読み、起票された Issue にラベルを付ける | 条件付き。条件: H02 と同じ記録のコメントに、報告の PR へのリンクを含めたとき | 起票の可否は指揮役が報告を読んで判断している（`command-team-details.md` の「調査（入口B）」）。人間に残るのは承認だけ | 文書（AGENTS.md の「Agent workflow」、仕様の「入口B（バグ・インシデント）の調査と起票」、`command-team-details.md` の「調査（入口B）」） |
| H04 | ボードのカードを動かす（Backlog から Todo へ動かして担当者を付けるのが処理の合図、Backlog へ戻して停止、Done へ動かして閉じる）、Issue を直接閉じる、着手後に `ready-for-agent` を外す | `docs/superpowers/specs/agent-team.md:18`、`docs/superpowers/specs/agent-team.md:30`、`docs/superpowers/specs/agent-team.md:41`、`.agents/skills/write-issue/SKILL.md:25`、`docs/agents/grokbot-runbook.md:51`、`docs/agents/grokbot-runbook.md:53`、`docs/agents/grokbot-runbook.md:77` | GitHub: Projects のボード（`users/hatai/projects/7`）のカードを動かす、Issue を閉じる | 条件付き。条件: 人間が部屋で対象の Issue と動かし先を述べ、Grok Bot がその記録を Issue にコメントしたとき（Status はボードの書き込みのキューで書く） | 指揮役はボードの書き込みのキュー（runbook の「ボード Status 更新キュー」）で Status を書ける。ただし巡回は、照合できないステータスの変更を人間の操作として扱う（runbook の「ステータスの導出規則」の 3）ため、Grok Bot が人間の合図として動かした分を数える規則が要る | 文書（runbook の「ボードと巡回」）・スクリプト（`scripts/conductor-watch.sh` の人間の操作の識別） |
| H05 | 指揮役が Trunk Merge Queue への投入（`/trunk merge`）でマージを任せることを認める（マージの委任） | `docs/superpowers/specs/agent-team.md:18`、`docs/superpowers/specs/agent-team.md:22` | GitHub: 個々の操作は無い。委任の方針として仕様に書かれている | できる | PR ごとの操作は指揮役が `/trunk merge` のコメントで行っている（runbook の「1. 役割と触ってよい範囲」）。人間に残るのは委任の方針だけ | 文書（仕様の「人間が行うのは次の 3 つだけ」の 3） |
| H06 | 実装担当の止まり（`needs-human`）に判断を出す | `docs/superpowers/specs/agent-team.md:22`、`.agents/skills/implement-issue/SKILL.md:19`、`.agents/skills/implement-issue/SKILL.md:32`、`.agents/skills/implement-issue/SKILL.md:46`、`docs/agents/grokbot-runbook.md:334` | GitHub: 止まりのコメントを Issue で読み、判断をコメントで書く（部屋で知らされる） | 条件付き（`#603`）。条件: `#603` の必ず人間に聞く範囲に当たらないとき。Grok Bot が `needs-decision` で受けて決め、目印 `<!-- grokbot-decision -->` のコメントを書く | `#603` で決めた流れ（実装担当の止まりはすべて Grok Bot に渡し、Grok Bot が自分で決めるか人間に聞くかを選ぶ） | 文書（`#603` が直す skill `implement-issue`・runbook・`triage-labels.md`）・スクリプト（`#602`） |
| H07 | Prior art first の方式を選ぶ | `AGENTS.md:11`、`.agents/skills/write-issue/SKILL.md:46`、`.agents/skills/write-issue/SKILL.md:72` | GitHub: Issue の比較のコメントを読み、方式を選んでコメントする | できない | `#603` の必ず人間に聞く範囲: Prior art first の方式の選択が挙がっている | 文書（変えるなら `#603` の必ず人間に聞く範囲と AGENTS.md の「Prior art first」） |
| H08 | `needs-human` を外す | `docs/agents/grokbot-runbook.md:15`、`docs/agents/grokbot-runbook.md:27`、`docs/agents/grokbot-runbook.md:126`、`docs/agents/grokbot-runbook.md:152`、`docs/agents/grokbot-runbook.md:330`、`docs/agents/triage-labels.md:26`、`.agents/skills/write-issue/SKILL.md:186`、`.agents/skills/write-issue/SKILL.md:187` | GitHub: Issue のラベルを外す。見張りは外した時刻の前 24 時間の hatai 本人のコメントを裏付けとして確かめる | 条件付き（`#603`）。条件: 人間が部屋で答え、Grok Bot が人間の言葉の引用と答えた時刻を、[runbook のラベル操作の裏付け検査](grokbot-runbook.md#1-役割と触ってよい範囲)に従う人間の判断の記録として hatai の名義でコメントした後 | `#603` で決めた流れ。見張りが確かめられるのは目印のコメントがあることだけで、人間が本当にそう言ったかは Grok の部屋の記録にしか無い（`#603` が受け入れる危険） | 文書（`#603` が直す runbook・`triage-labels.md`・skill `write-issue`）・スクリプト（`#602` のラベルの裏付け検査） |
| H09 | Issue のコメントに決定・判断を書く（未決事項の選択、分割計画、範囲の変更、方式の指示） | `.agents/skills/implement-issue/SKILL.md:21`、`.agents/skills/implement-issue/SKILL.md:67`、`.agents/skills/implement-issue/SKILL.md:244`、`.agents/skills/write-issue/SKILL.md:158` | GitHub: hatai の名義で Issue にコメントする | 条件付き。条件: `#603` の必ず人間に聞く範囲に当たらず、Grok Bot が hatai の名義で目印付きのコメントとして書くとき | 実装担当は作成者が hatai のコメントだけを決定として扱う（skill `implement-issue` の「決まり」）。Grok Bot が hatai の名義で書けるかは `#603` の未決事項と同じ確認になる | 文書（skill `implement-issue` の「決まり」、skill `write-issue` の未決事項の書き方）・権限（Grok Bot が hatai の名義で書く手段） |
| H10 | 目印のコメント（Issue の `<!-- split-plan -->`）を hatai の名義で書く | `AGENTS.md:37`、`docs/agents/triage-labels.md:27`、`.agents/skills/command-team/SKILL.md:182`、`.agents/skills/review-pr/SKILL.md:40`、`.agents/skills/review-pr/SKILL.md:63`、`.agents/skills/review-pr/SKILL.md:108` | 今は無い。PR の分け方は作成者が決め、hatai の承認は要らない | 条件付き。条件: Grok Bot が hatai の名義の書き込み手段を持つとき。分割案の推薦と決定の記録はすでに指揮役の役目 | レビュー担当は作成者が `hatai` で未編集であることで、実装担当や第三者のコメントと区別している（skill `command-team` の「マージ」）。名義を Grok Bot の別名義に変えるなら、レビュー担当の確かめ方も変わる（基準のコミットでの判定） | 権限（Grok Bot への hatai の名義の書き込み手段）。別名義にするなら文書（skill `review-pr`、`triage-labels.md`、AGENTS.md の「Agent workflow」） |
| H11 | admin マージの対象の PR（round 4 以降に達した PR・`.github/` の下を変える PR・`fnox.toml` を変える PR）を admin マージする | `AGENTS.md:37`、`docs/superpowers/specs/agent-team.md:76`、`docs/superpowers/specs/agent-team.md:85`、`docs/agents/grokbot-runbook.md:21`、`docs/agents/grokbot-runbook.md:95`、`.agents/skills/command-team/SKILL.md:233`、`.agents/skills/command-team/SKILL.md:239` | 今は無い。変更したパスやレビューの回数を理由に、マージを hatai に限ることはしない | できない | 権限: admin マージは GitHub App の権限に無く、`enforce_admins: false` の迂回は admin だけができる。`#603` の必ず人間に聞く範囲にも admin マージが挙がっている | 権限（Grok Bot に admin を渡す） |
| H12 | ルールセット・ブランチ保護の設定を変え、Trunk Merge Queue（GitHub App）をインストールする | `docs/superpowers/specs/agent-team.md:80`、`docs/superpowers/specs/agent-team.md:87`、`docs/superpowers/specs/agent-team.md:92`、`docs/superpowers/specs/agent-team.md:95` | GitHub: リポジトリの設定画面 | できない | 権限: ルールセットと App のインストールはリポジトリの admin の操作で、`pelway-dev` のトークンはクラシックブランチ保護を読むこともできない（仕様の「マージキュー」） | GitHub の設定（admin 権限） |
| H13 | `.github/workflows/` を変えて push する。必要なときは `actions.lock` も作り直す（条件: workflow を追加・改名・削除したとき。step-level の `uses:` を追加・削除、または Dependabot の更新以外で変更したとき。Dependabot の Action 更新 PR で step-level の action に対応する lockfile entry の更新が無いとき。これらの変更や予期しないずれで `actions-lock-check` が lock の不足・stale・不一致を報告したとき） | `docs/superpowers/specs/agent-team.md:60`、`.agents/skills/implement-issue/SKILL.md:41`、`docs/agents/command-team-details.md:147` | GitHub: 実装担当が、ほかのパスの変更と同じく普通の `gh` と `git` で push する（要る権限は体制仕様の「制約」）。人間がするのは、その認証に workflow を変える権限が無くて push できないと頼まれたときだけ。`actions.lock` を作り直すときは、実装担当がブランチで GitHub CLI extension の `gh actions-lock` を実行し、diff 全体を確認し、workflow の変更と `actions.lock` が同じ PR に入るように commit して push する。新しい workflow は依存の有無にかかわらず onboard する | できない | 権限: 提案は、基準のコミットで、GitHub App の Workflows 権限を要する操作として判定した。今は実装担当が push し、PR のレビューとマージの条件もほかのパスと同じ | なし（変更済み。`#911`） |
| H14 | PR をレビューする・コメントする（「hatai 待ち」の依頼に応える、自分から指摘する） | `docs/superpowers/specs/agent-team.md:46`、`docs/superpowers/specs/agent-team.md:120`、`docs/agents/grokbot-runbook.md:54`、`docs/agents/grokbot-runbook.md:55`、`docs/agents/grokbot-runbook.md:69`、`docs/agents/grokbot-runbook.md:71`、`docs/agents/grokbot-runbook.md:72`、`docs/agents/grokbot-runbook.md:73`、`docs/agents/grokbot-runbook.md:207`、`docs/agents/grokbot-runbook.md:299`、`.agents/skills/command-team/SKILL.md:172`、`.agents/skills/command-team/SKILL.md:176`、`docs/agents/command-team-details.md:68`、`docs/agents/command-team-details.md:70`、`docs/agents/command-team-details.md:72`、`docs/agents/command-team-details.md:74`、`docs/agents/command-team-details.md:75`、`docs/agents/command-team-details.md:76`、`docs/agents/command-team-details.md:78`、`docs/agents/command-team-details.md:80` | GitHub: PR のレビュー・インラインコメント・PR コメント。依頼は主 PR の `[review-request-human]` のコメントで記録される | 条件付き。条件: 人間が部屋で Grok Bot に指摘を述べ、Grok Bot がその引用を PR にコメントしたとき（人間が GitHub で直接レビューする経路は残す） | 実装スレッドへの伝達はすでに指揮役が `t3 thread send` で行う（仕様の「入口A（通常の開発）の流れ」の 6）。巡回は hatai の投稿を検知の起点にしている（runbook の「hatai のレビューに関する連動」）ため、Grok Bot が記録したコメントを hatai の指摘として数える規則が要る | 文書（runbook の「hatai のレビューに関する連動」、`command-team-details.md` の「hatai のレビューの扱い」）・スクリプト（巡回の検知） |
| H15 | 指揮役のエスカレーション（停止処理、停滞、依存関係が読めない、blocker の開き直し、主 PR が閉じた、レビュー担当の不在）に判断を出す | `docs/superpowers/specs/agent-team.md:124`、`docs/agents/grokbot-runbook.md:65`、`docs/agents/grokbot-runbook.md:107`、`docs/agents/grokbot-runbook.md:121`、`docs/agents/grokbot-runbook.md:123`、`docs/agents/grokbot-runbook.md:124`、`docs/agents/grokbot-runbook.md:132`、`docs/agents/grokbot-runbook.md:298`、`docs/agents/grokbot-runbook.md:324`、`docs/agents/grokbot-runbook.md:325`、`docs/agents/grokbot-runbook.md:326`、`docs/agents/grokbot-runbook.md:328`、`docs/agents/grokbot-runbook.md:346`、`docs/agents/grokbot-runbook.md:476`、`.agents/skills/command-team/SKILL.md:205` | GitHub: `needs-human` の付いた Issue を読み、判断をコメントで書く（部屋で知らされる） | 条件付き。条件: `#603` の必ず人間に聞く範囲に当たらず、Grok Bot が判断を目印のコメントで Issue に書くとき（`#603` の流れを実装担当の止まり以外に広げる） | `#603` は実装担当の止まりと承認の待ちだけを扱い、`stalled` のエスカレーションは今のまま `needs-human` とする（`#603` の対象外） | 文書（runbook の「7. エスカレーションと停滞」と「割り当て・停止・再開」、仕様の「停止・迷走への対処」、skill `command-team` の「3. エスカレーション」） |
| H16 | 割り当ての順番を Todo の並び順から変えることを了承する | `docs/agents/grokbot-runbook.md:120` | GitHub または部屋: 開発リードを通した確認に答える。割り当てのコメントに了承の根拠のリンクが貼られる | 条件付き。条件: 依存関係（blocker）や枠の都合による入れ替えに限る。優先度そのものを変える入れ替えは人間に聞く | 順番は Todo の並び順（人間の合図）で決まる。依存関係や枠による入れ替えは並び順の意図を変えない | 文書（runbook の「割り当て・停止・再開」） |
| H17 | 承認でない入力の待ち（`waiting`）に答える | `docs/agents/grokbot-runbook.md:273` | T3: スレッドの画面で質問に答える（部屋で知らされる） | 条件付き（`#603`）。条件: `#603` の必ず人間に聞く範囲に当たらない質問のとき。Grok Bot が `t3_pending_request` で答える | `#603` で決めた流れ | 文書（`#603` が直す runbook の「5. イベントごとの対応」） |
| H18 | 権限の承認の待ち（`waiting`）を承認する | `docs/agents/grokbot-runbook.md:273` | T3: スレッドの画面で承認する（部屋で知らされる） | できない | 権限: `t3_pending_request` は権限の承認に使えない（`#603` の「T3 の道具の制約」） | 権限（T3 の道具が権限の承認を受け付けること） |
| H19 | スレッドを止める（T3 での取り消し） | `docs/agents/grokbot-runbook.md:272` | T3: スレッドの画面で止める | 条件付き。条件: 人間が部屋で止めるスレッドを名指ししたとき | スレッドの取り消しは指揮役の「しないこと」（runbook の「1. 役割と触ってよい範囲」）にある | 文書（runbook の「1. 役割と触ってよい範囲」の「しないこと」） |
| H20 | スレッドを T3 で手で立てる | `docs/agents/grokbot-runbook.md:157`、`docs/agents/grokbot-runbook.md:186`、`.agents/skills/command-team/SKILL.md:43` | T3: スレッドを手で立てる。巡回は手で立てたスレッドに介入せず、報告に一覧を書く | 条件付き。条件: チームの Issue の作業として立てるとき（個人の作業のスレッドは今のまま） | 指揮役は `t3_thread_launch` で立てられ、Grok Bot が立てれば割り当ての記録に載り巡回の対象になる | 文書（仕様の「タスクの入口と流れ」に、チームの作業のスレッドは Grok Bot に頼むと書く） |
| H21 | 代行の指揮役を指名して頼む、正本の指揮役へ戻す | `AGENTS.md:35`、`docs/superpowers/specs/agent-team.md:10`、`docs/agents/grokbot-runbook.md:450`、`docs/agents/grokbot-runbook.md:454`、`docs/agents/grokbot-runbook.md:456`、`.agents/skills/command-team/SKILL.md:43`、`.agents/skills/command-team/SKILL.md:260`、`docs/agents/command-team-details.md:99`、`docs/agents/command-team-details.md:103` | PC: 代行者のセッション（例: Claude Code）を立てて頼み、その会話が「部屋」になる | できない | PC の物理的な操作: 代行は Grok Bot が動かないときの体制で、人間がホストで代行者のセッションを立てる | なし（Grok Bot が動かないときの手段のため） |
| H22 | 代行の指揮役のスレッド ID を見張り役に登録・解除する（`pelway-agent-watch --register`・`--unregister`） | `docs/agents/grokbot-runbook.md:151`、`docs/agents/command-team-details.md:108`、`docs/agents/command-team-details.md:112`、`docs/dev-environment.md:685` | PC: ホストの端末で、T3 の画面か `t3 thread list --json` で確かめたスレッド ID を渡して実行する | できない | PC の物理的な操作: 登録は、人間がホストの端末で ID を確かめて行う決まり | なし（登録ファイルは、同じ利用者の権限で動くエージェントが書き換えられる。守りは置かず、hatai が受け入れている。理由は `docs/agents/agent-watch.md` の「宛先登録ファイル」） |
| H23 | 指揮役を立て直す（`conductor-rebuild` による恒久交代）、新指揮役を MCP の `t3_thread_launch` で立てる | `docs/agents/conductor-context.md:102`、`docs/agents/conductor-context.md:104`、`docs/agents/conductor-context.md:119`、`docs/dev-environment.md:63` | PC: ホストの本体 checkout で、blob の sha を GitHub の main と比べてから `scripts/conductor-rebuild --from '<旧指揮役のスレッド ID>' --to '<新指揮役のスレッド ID>'` を実行する。MCP: `t3_thread_launch` で新指揮役を立て（`full-access`、main の worktree。旧指揮役が `full-access` でなければ、指揮役ではなく人が立てる）、立てた新指揮役のスレッド ID を `--to` に渡す | できない | PC の物理的な操作: ホストの本体 checkout での実行は人間が行う決まりで、worktree からは止まる。比べる手順はエージェントが書き換えた版を実行しないための守り。MCP での新指揮役の起動は、旧指揮役が `full-access` なら指揮役も行える（`docs/agents/conductor-context.md` の「恒久交代」） | なし（ホストで実行することが守りになっている） |
| H24 | コンテキスト圧縮・交代が進められないときに確認する | `docs/agents/conductor-context.md:33`、`docs/agents/conductor-context.md:99`、`docs/agents/conductor-context.md:119`、`docs/dev-environment.md:583` | 部屋: 指揮役から確認を求められて答える | 条件付き。条件: 対象が代行の指揮役で、Grok Bot が動いているとき（Grok Bot 自身の圧縮・交代は Grok Bot が確かめられない） | 確認の中身は外部化と引き継ぎの照合で、正本の指揮役が読める GitHub と巡回記録にある | 文書（`conductor-context.md` の「トリガー（暫定の観測基準）」の打ち切り、「恒久交代」、「導入条件」） |
| H25 | 見直し・改善を決める（圧縮の暫定数値の見直し、試行の輸入スキルを通常運用に移すか、正本の変更が要る候補を Issue にするか） | `docs/agents/conductor-context.md:125`、`.agents/skills/implement-issue/SKILL.md:365`、`.agents/skills/investigate-bug/SKILL.md`（「輸入スキル（mattpocock/skills）」）、`.agents/skills/command-team/SKILL.md:256`、`docs/agents/grokbot-runbook.md:494` | GitHub: 改善の Issue を起票して承認する | 条件付き。条件: Grok Bot が根拠（巡回記録・worklog）を書いた Issue を起票し、その Issue を H02 の経路で承認するとき | 見直しは正本の変更を伴うので、起票の承認と同じ門を通す | 文書（`conductor-context.md` の「観測と見直し」、skill `implement-issue` の「輸入スキル」と skill `investigate-bug` の「輸入スキル（mattpocock/skills）」と詳細文書 `docs/agents/investigate-bug-details.md` の「輸入スキル: 試行の割り当てでの diagnosing-bugs」、`docs/agents/command-team-details.md` の「改善ループ」の「定期キュレーション（worklog の走査）」） |
| H26 | PR を閉じる・作り直す（長命 PR の棚卸しの結果、Dependabot の PR） | `docs/agents/command-team-details.md:22`、`docs/agents/command-team-details.md:88` | GitHub: PR を閉じる（人間への知らせと、名指しされた PR への記録のコメントは指揮役が書く） | 条件付き。条件: 人間が部屋で閉じる PR を名指しし、Grok Bot（代行中は代行者）がその記録を PR にコメントしたとき | PR のクローズは指揮役の「しないこと」（runbook の「1. 役割と触ってよい範囲」）にある | 文書（runbook の「1. 役割と触ってよい範囲」、`command-team-details.md` の「週次: 長命 PR の棚卸し」と「Dependabot の PR の扱い」） |
| H27 | 外部のエージェント（例: Muse）にレビュースレッドの投入を許す | `docs/agents/command-team-details.md:30` | 部屋: 投入してよい外部のエージェントを許可する | できない | `#603` の必ず人間に聞く範囲: 外部のエージェントにリポジトリの作業を許すことは、秘密・外部への接続に当たる | 文書（変えるなら `#603` の必ず人間に聞く範囲） |
| H28 | 「Devin CLI のハーネスごと任せる」ことを Issue で明示する | `docs/superpowers/specs/agent-team.md:66`、`.agents/skills/command-team/SKILL.md:115` | GitHub: Issue の本文に書く | できる | 同じ振り分けは指揮役の判断でもできる（skill `command-team` の「実装のモデルと effort」の表） | 文書（人間の明示を部屋での依頼として Grok Bot が Issue に書くと、仕様と skill `command-team` に足す） |
| H29 | `ready-for-human` の Issue を実装する | `docs/agents/triage-labels.md:10`、`docs/agents/command-team-details.md:21` | GitHub と PC: 人間が自分で実装する | できない | 権限または PC の物理的な操作: ラベルの定義が人間の実装を求めるもので、エージェントに渡せない理由（権限か PC の物理的な操作か）は Issue ごとに違う | なし（ラベルの定義のため） |
| H30 | ボードを読み書きする名義（人間の名義の `gh` の `read:project`・`project` スコープ）を用意する | `docs/superpowers/specs/agent-team.md:62`、`docs/agents/grokbot-runbook.md:17`、`docs/agents/grokbot-runbook.md:33`、`docs/agents/grokbot-runbook.md:136` | PC: ホストの `gh` にスコープを付ける。ホストの `conductor-watch.sh` が人間の名義でボードの書き込みのキューを処理し、読み取りのスナップショットを書き出す | できない | 権限: ボードの読み書きは人間の名義の `project` スコープで行う決まりで、App の名義の経路は無い。PC の物理的な操作: スコープはホストの `gh` の認証で付ける | 権限（App の名義でボードを読み書きする経路） |
| H31 | 指揮役の scheduled task の間隔を設定する | `docs/agents/grokbot-runbook.md:146` | T3: scheduled task の設定 | 条件付き。条件: Grok Bot が T3 Connect の MCP で scheduled task を設定できるとき（T3 の MCP には `schedule_task` がある） | 設定は T3 の中の操作で、ホストの操作を伴わない | 文書（runbook の「指揮役の定期巡回（スケジュール起床）」の「scheduled task の間隔の設定は hatai が行う」） |
| H32 | 終わった worktree の残りを整理する（`mise run agent-worktree-prune`） | `docs/superpowers/specs/agent-team.md:48`、`docs/agents/grokbot-runbook.md:378` | PC: ホストで実行する | できない | PC の物理的な操作: ホストで実行し、sandbox の外の worktree を消す。`#603` の必ず人間に聞く範囲にも sandbox の外での実行が挙がっている | なし（sandbox の外での削除のため） |
| H33 | PC の自動起動を設定する（pitchfork の login 時の起動、本体 checkout の namespace の登録、supervisor の PATH）、止まっていたときに状態ファイルを退避して起動し直す | `docs/dev-environment.md:692`、`docs/dev-environment.md:698`、`docs/dev-environment.md:705`、`docs/dev-environment.md:769` | PC: `pitchfork boot enable`、`~/.config/pitchfork/config.toml` の編集、状態ファイルの改名と `pitchfork start agent-watch`、supervisor の PATH の drop-in（`~/.config/systemd/user/pitchfork.service.d/path.conf`）の作成と `systemctl --user daemon-reload`・`systemctl --user restart pitchfork.service` | できない | PC の物理的な操作: ホストのユーザー設定と systemd のユーザーユニットを変える | なし（ホストの設定のため） |
| H34 | codex の requirements 層とレビュー担当の sandbox の設定をホストに適用する（`/etc/codex/requirements.toml`、`~/.config/devin-review/config.json`、`~/.claude-review/settings.json`） | `docs/dev-environment.md:197`、`docs/dev-environment.md:317`、`docs/dev-environment.md:335` | PC: root 権限とホストの設定ファイルの編集 | できない | PC の物理的な操作: root 権限とホストの設定ファイルで、sandbox からは書けない。`#603` の必ず人間に聞く範囲にも秘密・外部への接続が挙がっている | なし（sandbox の外の設定のため） |
| H35 | レビュー用 Claude にログインし、T3 に `claude_review` を足す | `docs/dev-environment.md:234`、`docs/dev-environment.md:263` | PC: `CLAUDE_CONFIG_DIR=~/.claude-review claude` で対話のログイン。T3: プロバイダの設定 | できない | PC の物理的な操作: 対話のログインとホストの T3 の設定 | なし（対話のログインのため） |
| H36 | QA 用の GitHub App `pelway-qa` を作り、インストールし、秘密鍵を登録する（戻すときはインストールを解除して消す） | `docs/dev-environment.md:437`、`docs/dev-environment.md:441`、`docs/dev-environment.md:467` | GitHub: App の設定画面。PC: `~/.config/pelway-agent-qa/fnox.toml` に登録する | できない | 権限: App の作成とインストールはアカウントの設定画面の操作。PC の物理的な操作: 秘密鍵をホストの fnox に登録する | なし（App の作成と秘密鍵の扱いのため） |
| H37 | 安全と方針を決裁する（残るリスクの受容、ネットワークの方針、ライセンスの許可、LLM を呼ぶ根拠の既定値、レビュー担当の使用停止） | `docs/superpowers/specs/agent-team.md:152`、`docs/agents/conductor-context.md:109`、`docs/dev-environment.md:270`、`docs/dev-environment.md:416`、`docs/dev-environment.md:420`、`docs/dev-environment.md:492`、`docs/dev-environment.md:499`、`docs/dev-environment.md:604`、`docs/dev-environment.md:615` | GitHub: Issue・PR のコメントで決める。決定は文書に記録される | 条件付き。条件: `#603` の必ず人間に聞く範囲（sandbox の外での実行、秘密・外部への接続）に当たらない決裁に限る（ライセンスの許可、既定値など） | リスクの受容とネットワークの方針は、秘密・外部への接続か sandbox の外での実行に当たる | 文書（決裁の記録の形を目印のコメントに揃える） |
| H38 | 脆弱性の疑いで止まった調査に判断を出す（公開してよい範囲、証拠と修正案の置き場） | `.agents/skills/investigate-bug/SKILL.md`（「4. 根本原因を突き止める」）、`docs/agents/command-team-details.md:66`、`docs/agents/grokbot-runbook.md:291` | 部屋と GitHub: スレッドの返答の概要を読み、判断を伝える。Issue なら `needs-human` が付く | できない | `#603` の必ず人間に聞く範囲: 秘密・外部への接続に当たり、`#603` も skill `investigate-bug` の止まりを今のまま `needs-human` とする（`#603` の対象外） | 文書（変えるなら `#603` の必ず人間に聞く範囲と skill `investigate-bug` の手順 4） |
| H39 | 代行中の指揮役が止まったときに判断する（受け入れ条件と矛盾する操作、main の fast-forward ができない） | `.agents/skills/command-team/SKILL.md:86`、`.agents/skills/command-team/SKILL.md:191` | 部屋: 代行者の報告を受けて判断する | 条件付き。条件: Grok Bot が復旧していて、代行者の報告を受けられるとき（代行は Grok Bot が動かないときの体制） | 報告先が hatai なのは、代行中は正本の指揮役が動いていないため | 文書（skill `command-team` の「手当て・引き継ぎの前の確認」と「マージ」の「代行の場合は hatai」） |
| H40 | Grok Bot のルーティンの webhook を作り直し、通知用の fnox 設定を差し替える（行うのはルーティンの持ち主） | `docs/agents/key-rotation.md`（「Grok Bot のルーティンの webhook」） | 部屋: 自分の bot に作り直しを頼む。PC: `fnox set` で登録し、HTTP ステータスで確かめる | できない | 権限境界の 1: 秘密への接続 | なし（秘密の値を扱うため） |
| H41 | GitHub App の秘密鍵を作り直し、古い鍵を消す（行うのは App の持ち主） | `docs/agents/key-rotation.md`（「GitHub App の秘密鍵」） | GitHub: App の設定画面。PC: `fnox set` で登録し、HTTP ステータスで確かめる | できない | 権限境界の 1: 秘密への接続 | なし（秘密の値を扱うため） |
| H42 | リポジトリの Secret `GROKBOT_WEBHOOK_URL`・`GROKBOT_WEBHOOK_AUTH` を差し替える（行うのはリポジトリの管理者） | `docs/agents/key-rotation.md`（「リポジトリの Secret」） | PC: `gh secret set` で登録し、手動実行のテスト通知で確かめる | できない | 権限境界の 1: 秘密への接続 | なし（秘密の値を扱うため） |

## 操作ではない行

上の判定の決まりで操作ではないとした行。ファイルごとに並べる。

- `AGENTS.md`: `AGENTS.md:48`、`AGENTS.md:52`
- `docs/superpowers/specs/agent-team.md`: `docs/superpowers/specs/agent-team.md:3`、`docs/superpowers/specs/agent-team.md:9`、`docs/superpowers/specs/agent-team.md:74`、`docs/superpowers/specs/agent-team.md:82`、`docs/superpowers/specs/agent-team.md:100`、`docs/superpowers/specs/agent-team.md:102`
- `docs/agents/grokbot-runbook.md`: `docs/agents/grokbot-runbook.md:10`、`docs/agents/grokbot-runbook.md:45`、`docs/agents/grokbot-runbook.md:52`、`docs/agents/grokbot-runbook.md:105`、`docs/agents/grokbot-runbook.md:114`、`docs/agents/grokbot-runbook.md:130`、`docs/agents/grokbot-runbook.md:131`、`docs/agents/grokbot-runbook.md:138`、`docs/agents/grokbot-runbook.md:172`、`docs/agents/grokbot-runbook.md:176`、`docs/agents/grokbot-runbook.md:178`、`docs/agents/grokbot-runbook.md:182`、`docs/agents/grokbot-runbook.md:302`、`docs/agents/grokbot-runbook.md:359`、`docs/agents/grokbot-runbook.md:360`、`docs/agents/grokbot-runbook.md:361`、`docs/agents/grokbot-runbook.md:362`、`docs/agents/grokbot-runbook.md:363`、`docs/agents/grokbot-runbook.md:376`、`docs/agents/grokbot-runbook.md:397`、`docs/agents/grokbot-runbook.md:399`、`docs/agents/grokbot-runbook.md:404`、`docs/agents/grokbot-runbook.md:418`、`docs/agents/grokbot-runbook.md:439`、`docs/agents/grokbot-runbook.md:441`、`docs/agents/grokbot-runbook.md:457`、`docs/agents/grokbot-runbook.md:469`、`docs/agents/grokbot-runbook.md:473`
- `docs/agents/command-team-details.md`: `docs/agents/command-team-details.md:32`、`docs/agents/command-team-details.md:106`、`docs/agents/command-team-details.md:115`
- `docs/agents/triage-labels.md`: `docs/agents/triage-labels.md:24`、`docs/agents/triage-labels.md:25`
- `docs/dev-environment.md`: `docs/dev-environment.md:231`、`docs/dev-environment.md:235`、`docs/dev-environment.md:283`、`docs/dev-environment.md:284`、`docs/dev-environment.md:285`、`docs/dev-environment.md:306`、`docs/dev-environment.md:340`、`docs/dev-environment.md:341`、`docs/dev-environment.md:342`、`docs/dev-environment.md:343`、`docs/dev-environment.md:352`、`docs/dev-environment.md:372`、`docs/dev-environment.md:433`、`docs/dev-environment.md:449`、`docs/dev-environment.md:505`、`docs/dev-environment.md:690`
- `.agents/skills/command-team/SKILL.md`: `.agents/skills/command-team/SKILL.md:16`、`.agents/skills/command-team/SKILL.md:66`、`.agents/skills/command-team/SKILL.md:68`、`.agents/skills/command-team/SKILL.md:70`、`.agents/skills/command-team/SKILL.md:72`、`.agents/skills/command-team/SKILL.md:73`、`.agents/skills/command-team/SKILL.md:75`、`.agents/skills/command-team/SKILL.md:134`、`.agents/skills/command-team/SKILL.md:148`、`.agents/skills/command-team/SKILL.md:157`、`.agents/skills/command-team/SKILL.md:180`、`.agents/skills/command-team/SKILL.md:190`
- `.agents/skills/write-issue/SKILL.md`: `.agents/skills/write-issue/SKILL.md:103`
- `.agents/skills/implement-issue/SKILL.md`: `.agents/skills/implement-issue/SKILL.md:13`、`.agents/skills/implement-issue/SKILL.md:27`、`.agents/skills/implement-issue/SKILL.md:59`、`.agents/skills/implement-issue/SKILL.md:71`、`.agents/skills/implement-issue/SKILL.md:222`、`.agents/skills/implement-issue/SKILL.md:240`、`.agents/skills/implement-issue/SKILL.md:306`、`.agents/skills/implement-issue/SKILL.md:331`、`.agents/skills/implement-issue/SKILL.md:390`
- `.agents/skills/investigate-bug/SKILL.md`: `.agents/skills/investigate-bug/SKILL.md`（「決まり（毎回守る）」）、`.agents/skills/investigate-bug/SKILL.md`（「5. 報告して止まる」）
- `.agents/skills/review-pr/SKILL.md`: `.agents/skills/review-pr/SKILL.md:47`

## 権限境界

hatai が `#905` で決めた境界。禁止して人間に残すのは次の 4 つだけで、それ以外は Grok Bot 経由に許可する方向とする。`#603` の必ず人間に聞く範囲は、この 4 つに置き換わる。

1. 秘密への接続
2. プロジェクト外のディレクトリへのアクセス
3. admin マージ
4. Prior art first の方式の選択

3 は、必須チェックを迂回するマージをエージェントに許さない境界で、特定の PR のマージを hatai に限る決まりではない。ふだんのマージの条件と投入する人は `AGENTS.md`「Agent workflow」の「Merge」が正本。

- 許可する方向の操作も、経路を変えるかは行ごとに「選ぶ」の欄で決める。一括では広げない
- 次の 3 つは境界の外にある別の話で、この境界では変わらない
  - 権限の付与: GitHub App の権限・admin・PC の物理的な操作が理由で「できない」とした行は、許可する方向でも、権限が付くまで経路は変わらない（`.github/workflows/` の変更と push は、経路を変え終えていて、実装担当が行う。H13）
  - 人間の承認の記録形式: H02・H08 の記録の形（人間の言葉の引用・時刻・目印を含むコメント）は、人間が言ったことをエージェントが書いて通すことを防ぐ検査の話で、検査側（`#602` の見張りのラベルの裏付け検査）に置く
  - 名義の異常: 許可・禁止ではなく検知のトリガーとして残す（次の「名義の異常」）

### 名義の異常

次のどれかを見つけたら、境界の内外にかかわらず、Grok Bot（代行中は代行者）は自分で決めて先へ進めず、見つけたものを根拠とともに人間に知らせて判断を待つ。数え方の規則（レビューの結果として扱う書き手の条件、決定のコメントの作成者と未編集の条件など）でその投稿を数えないことは今のままで、知らせることはそれに加わる。普通の `gh` を使う人とエージェントは同じ名義で投稿するので、人の名義であることや、役割の bot の名義でないことだけでは、異常としない。

- 想定外の名義からの PR・レビューの投稿: 次のどちらか
  - このリポジトリのブランチから作られた PR の作成者が、書き込み権限のある人、`pelway-dev[bot]`、依存更新の bot（Dependabot・Renovate）、main の版の `agent-team.policy.toml` の `[external_participants]` に載る名義のどれでもない（fork の PR は `AGENTS.md`「External input」に従う）
  - レビューの結果の形のコメント（1 行目が `<!-- ai-review` で始まる）の作成者が、書き込み権限のある人でも `pelway-review[bot]` でもない
- 編集済みの決定のコメント: 作業の根拠にしようとした決定のコメント（日常の判断者か hatai のもの。未編集であることが条件）が、作成後に編集されている
- レビュー App の名義での実装側の投稿: `pelway-review[bot]` の名義で、PR の作成・コミットの push・実装者メモ・実装担当の返信のような実装側の投稿がある（逆に `pelway-dev[bot]` の名義のレビューも同じ）
- 名義の確認で想定の値が返らない: skill `implement-issue` の手順 1 の名義の確認で `hatai/Pelway` が返らない

## hatai が決めること

提案が「できる」か「条件付き」の行ごとに、経路を変えるかを hatai が「選ぶ」の欄に書く（変える・変えない・保留のどれか）。変えると選んだ行は、行ごとに別の Issue にする。空の欄はまだ決めていない行。「権限境界」の 4 つに当たる行（H07・H11・H32・H34・H36）と、提案の理由が旧い `#603` の範囲によっていた行（H13・H27・H37・H38）もここに置く。H27・H37・H38 は、理由にした「秘密・外部への接続」「sandbox の外での実行」が「秘密への接続」「プロジェクト外のディレクトリへのアクセス」に狭まったので、行ごとに決め直す。

| ID | 人間がすること | 提案 | 選ぶ |
|---|---|---|---|
| H01 | Issue を起票する（Issue Form `agent-task`、skill `write-issue`） | できる | 変える（`#952`） |
| H02 | 起票した Issue に `ready-for-agent` を付ける（入場の承認） | 条件付き | 変える（`#953`）。条件は提案のとおり |
| H03 | 調査の報告の後、指揮役が起票した Issue を `ready-for-agent` で承認する | 条件付き | 変える（`#954`）。条件は提案のとおり |
| H04 | ボードのカードを動かす（Backlog から Todo へ動かして担当者を付けるのが処理の合図、Backlog へ戻して停止、Done へ動かして閉じる）、Issue を直接閉じる、着手後に `ready-for-agent` を外す | 条件付き | 変える（`#955`）。条件は提案のとおり |
| H05 | 指揮役が Trunk Merge Queue への投入（`/trunk merge`）でマージを任せることを認める（マージの委任） | できる | 変える（`#956`） |
| H06 | 実装担当の止まり（`needs-human`）に判断を出す | 条件付き（`#603`） | 変える（`#603`）。条件は提案のとおり |
| H07 | Prior art first の方式を選ぶ | できない | 変えない（権限境界の 4: Prior art first の方式の選択） |
| H08 | `needs-human` を外す | 条件付き（`#603`） | 変える（`#603`）。条件は提案のとおり（人間が部屋で答え、Grok Bot が引用・時刻・目印 `<!-- grokbot-human-decision -->` を含むコメントを書いた後）。記録の形は検査側（`#602`）のまま |
| H09 | Issue のコメントに決定・判断を書く（未決事項の選択、分割計画、範囲の変更、方式の指示） | 条件付き | 変える（`#957`）。条件は提案のとおり |
| H10 | 目印のコメント（Issue の `<!-- split-plan -->`）を hatai の名義で書く | 条件付き | 変えない（目印のコメントは hatai 本人の投稿であることが検査の前提のため） |
| H11 | admin マージの対象の PR を admin マージする | できない | 変えない（権限境界の 3: admin マージ） |
| H13 | `.github/workflows/` を変えて push する（必要なときは `actions.lock` も作り直す） | できない | 変える（`#911`）。変更済みで、今の経路は「一覧」の H13 のとおり |
| H14 | PR をレビューする・コメントする（「hatai 待ち」の依頼に応える、自分から指摘する） | 条件付き | 変える（`#958`）。条件は提案のとおり |
| H15 | 指揮役のエスカレーション（停止処理、停滞、依存関係が読めない、blocker の開き直し、主 PR が閉じた、レビュー担当の不在）に判断を出す | 条件付き | 変える（`#959`）。条件は提案のとおり |
| H16 | 割り当ての順番を Todo の並び順から変えることを了承する | 条件付き | 変える（`#960`）。条件は提案のとおり |
| H17 | 承認でない入力の待ち（`waiting`）に答える | 条件付き（`#603`） | 変える（`#603`）。条件は提案のとおり |
| H19 | スレッドを止める（T3 での取り消し） | 条件付き | 変える（`#961`）。条件は提案のとおり |
| H20 | スレッドを T3 で手で立てる | 条件付き | 変える（`#962`）。条件は提案のとおり |
| H24 | コンテキスト圧縮・交代が進められないときに確認する | 条件付き | 変える（`#963`）。条件は提案のとおり |
| H25 | 見直し・改善を決める（圧縮の暫定数値の見直し、試行の輸入スキルを通常運用に移すか、正本の変更が要る候補を Issue にするか） | 条件付き | 変える（`#964`）。条件は提案のとおり |
| H26 | PR を閉じる・作り直す（長命 PR の棚卸しの結果、Dependabot の PR） | 条件付き | 変える（`#965`）。条件は提案のとおり |
| H27 | 外部のエージェント（例: Muse）にレビュースレッドの投入を許す | できない | 変えない（権限境界の 1: 秘密への接続に当たるため） |
| H28 | 「Devin CLI のハーネスごと任せる」ことを Issue で明示する | できる | 変える（`#966`） |
| H31 | 指揮役の scheduled task の間隔を設定する | 条件付き | 変える（`#967`）。条件は提案のとおり |
| H32 | 終わった worktree の残りを整理する（`mise run agent-worktree-prune`） | できない | 変えない（権限境界の 2: プロジェクト外のディレクトリへのアクセス） |
| H34 | codex の requirements 層とレビュー担当の sandbox の設定をホストに適用する | できない | 変えない（権限境界の 2: プロジェクト外のディレクトリへのアクセス） |
| H36 | QA 用の GitHub App `pelway-qa` を作り、インストールし、秘密鍵を登録する | できない | 変えない（権限境界の 1: 秘密への接続） |
| H37 | 安全と方針を決裁する（残るリスクの受容、ネットワークの方針、ライセンスの許可、LLM を呼ぶ根拠の既定値、レビュー担当の使用停止） | 条件付き | 変える（`#968`）。条件は提案のとおり（権限境界の 4 つに当たらない決裁に限る） |
| H38 | 脆弱性の疑いで止まった調査に判断を出す（公開してよい範囲、証拠と修正案の置き場） | できない | 変えない（公開範囲と証拠の置き場の判断は人間に残すため） |
| H39 | 代行中の指揮役が止まったときに判断する（受け入れ条件と矛盾する操作、main の fast-forward ができない） | 条件付き | 変える（`#969`）。条件は提案のとおり |
