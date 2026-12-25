# マージ

skill `command-team` の「PR Steward（承認後の番人）」「マージ」で、承認後の PR を扱う・キューに投入する・投入後を確かめるときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

## 目次

- PR Steward（承認後の番人）
- マージの担い手
- キューに投入する条件
- 未署名コミットの既定の扱い
- admin マージの対象
- 投入のしかた（ケース A・B）
- 投入したあと
- ほかの PR 操作

## PR Steward（承認後の番人）

PR Steward は、有効な Approve が付いた PR をマージまで運ぶ役割である。担い手は指揮役と見張り（conductor-watch）で、新しい bot は作らない。見張りは PR・CI の変化を検知して指揮役へ渡し、Trunk の投入状態は指揮役が PR 上で確認する。見張りはマージの後に、マージされた head の QA の合格と承認を照合し、確かめられないマージを `MERGE unverified`・`MERGE admin` の行で知らせる（「投入したあと」の「マージ後の照合」）。指揮役は通知と巡回で次の手配を行う。

- コンフリクト解消の手配: `CONFLICTING` の PR と、Trunk Merge Queue で進めない PR への対応は、「マージ」の投入後の確認に従って実装担当または手当スレッドに main の取り込みと衝突解消を指示する。Trunk の競合時の通知はこのリポジトリでは未確認のままにする。解消後の head のレビューと QA は「main の取り込みのあとの確認」の範囲で行う。
- CI 失敗の切り分けと再依頼: `verify` の失敗を、PR の変更に起因する失敗・インフラの失敗・main の劣化に分ける。PR に起因する失敗は実装担当へ修正を再依頼し、インフラ失敗の証拠が確かなときだけ Actions の再実行を手配する。切り分けの基準は skill `pr-watch` の「失敗のトリアージ」に従う。
- main が壊れたら待って再開: 失敗の原因が main の劣化なら、その PR への修正依頼や Actions の再実行を繰り返さず、runbook の `nightly` の行に従って main の修復の手配を先に進める。ただし、main 側で何が壊れたかが未解明なら、その行で直接 Issue を起票せず、「調査（入口B）」（`docs/agents/command-team-details.md`）に回す。main の検査が通る状態に戻ったら、待たせていた PR のブランチ最新化・必須チェック・レビューと QA の要否を「マージ」の条件で確かめて再開する。

境界: PR Steward は承認もマージもしない。Approve はレビュー担当だけが行い、ケース A のキューへの投入と投入後の確認は「マージ」の手順に従って指揮役が行う。ケース B の投入は hatai 本人が行い、指揮役は投入直前の確認と投入後の確認を行う。マージの実行は Trunk Merge Queue か hatai の admin マージだけに限る。

## マージの担い手

旧運用の Kodiak と `automerge` ラベルは廃止した。`automerge` ラベルだけではキューに入らない。マージは Trunk Merge Queue が行い、指揮役が行うのはケース A のキューへの投入と、投入直前・投入後の確認だけである。キュー全体の正本は `docs/superpowers/specs/agent-team.md` の「マージキュー」。実装スレッドは自分の PR を投入しない。指揮役はマージコマンドを叩かず、条件を満たしたら下のケースに従い、マージを確認してから Issue から `agent:working` を外し、人間に報告する。

## キューに投入する条件

キューに投入する条件（初回の投入と再投入の両方で、すべて確かめてから投入する）:

- admin マージの対象（下の 3 つ）に当たらないこと。当たる PR はキューに投入せず、hatai の admin マージに回す。round 4 以降に達したかは、実装担当の終わりの報告のラウンド数ではなく、ラウンドサマリーの履歴で確かめる。初回の投入と再投入の前に、対象 PR のコメントを `scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<M>/comments` で読み、REST の `user.login` が `pelway-dev[bot]` で `user.type` が `Bot`、`created_at` と `updated_at` が同じ（未編集の）コメントのうち、1 行目が `### review round <R>` のものを履歴として、round 4 以降に達していないことを「レビューのラウンド」の判定で確かめる（round 4 以降に達したかの条件と、履歴から確かめられないときの条件は、その節が正本）。確かめられないとき、または未編集のラウンドサマリーが 1 件も無いときは、キューに投入せずに `needs-human` で人間に確かめる
- 現在の head に有効な Approve がある（「hatai のレビューの扱い」の「有効な Approve」に従う）
- 現在の head への codex 担当の有効な Approve がある（委託記録の `to:` が codex の実行の投稿（skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の投稿」）のうち、有効な Approve の条件を満たすもの。マージの関門は toml ではなく GitHub 上の approve で、「レビュー担当と effort」の表・`agent-team.toml` の `use`・`priority.review`（high_risk を含む）の変更ではこの条件を下げられない。Issue #804 の hatai 決定）。現在の head に向けた codex の委託記録が無い（優先順位の表で codex が選ばれていない PR）ときは、委託記録を残す前に `scripts/agent-team-config effective <login>` を実行し、その JSON の `missing` で codex の可否を確かめる（判定は JSON の `missing`・`developers.<login>.use` で行い、`slots.json` の記録や標準エラーの警告は使わない）。codex が使えるときだけ委託記録を残して codex のレビュースレッドを立て、その実行の結果の確定を待つ（レビュースレッドの立て方は runbook「4. 仕事の始め方」の「レビューを始める」）。`missing` に codex がある・`effective` を実行できない・出力を読めないときは委託記録もスレッドも残さず、ほかの担当を代理に振らないで conductor-owned の決定待ちとして対象 PR に `needs-decision` を付けて記録する（PR だけに付いたラベルは conductor-watch の 15 分の格上げの対象外。codex が使えないあいだはこの条件を満たせず、キューに投入しない）
- その Approve を投稿したレビューの委託の結果が確定している: 現在の head の結果がそろっていて（必要な担当・必要な実行・結果がそろう条件の正本は skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」）、さらに現在の head を向いた `pelway-review[bot]` の `APPROVED`・`CHANGES_REQUESTED` の投稿（dismiss されたものを除く）のすべてが、結果の報告を受けた実行の投稿（skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の投稿」。実行ごとにちょうど 1 件）である。結果の報告は、skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の報告」の照合を通るものだけを数え、実装スレッドの終わりの報告（`state: done`）では `pr:` の行がその head を指し、`review:` の行の `run` にその実行の ID があること、指揮役が立てたレビュースレッドでは、その実行（スレッドを立てる前に残した委託記録の ID）から `verdict: approve` か `verdict: request-changes` の報告を受けていること。指揮役は、報告の ID ごとに、その head に向けた委託記録（委託記録として数える条件は skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の投稿」の最後の文、その head に向けた記録は skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」）と、その実行の投稿の `id`・`state`・`commit_id` を GitHub で確かめる。現在の head の結果がそろっていない（skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」）か、報告の無い実行の投稿・どの実行にも結び付かない投稿（末尾行に `run=` が無いものを含む）が現在の head に 1 件でもあれば、先に結果の確定した担当の Approve がそろっていても、最新のレビューが `APPROVED` でもキュー投入の承認に使わない。結び付かない投稿は、`.agents/skills/implement-issue/review-exceptions.md` の「結び付かない投稿の取り消し」のとおり hatai の dismiss を待つ（レビュー担当は投稿の後に `設定の不備:` で失敗を報告することがあり、同じ App の名義で複数の担当が投稿するため。skill `review-pr` の「決まり」）
- PR に `needs-human` が付いていない
- fleet 外の作成者の PR では、キュー投入の前に hatai の承認を要するかの hatai の決定を確認できること。要否は hatai が決める。決定として数えるのは、main の承認済みの版の `docs/agents/decisions.md` に ID `external-pr-automerge-approval` の行があり `required=yes` か `required=no` のどちらか一方が読めるもの、および対象 PR のコメントで、作成者が `hatai`・未編集（`created_at` と `updated_at` が同じ）・本文先頭が `<!-- external-pr-automerge-approval required=yes -->` または `<!-- external-pr-automerge-approval required=no -->` のものだけである。PR の本文、fleet 外の作成者やほかの名義のコメント、編集されたコメントは数えない。有効な PR コメントが複数ある、main の決定と PR コメントが食い違う、値が読めない、またはどちらにも決定が無いときは、決定を確認できないとする。`required=yes` のときは、`commit_id` が現在の head の `hatai` の `APPROVED` レビュー（dismiss されていないもの）を確かめてから投入する。`required=no` のときは追加の承認なしでほかの条件を確かめる。決定を確認できないときはキューに投入せず、人間に確かめる。QA・認可の再確認・hatai の承認は指揮役がキューに投入するときの条件であって、書き込み権限を持つ作成者本人が自分でマージしたり `/trunk merge` でキューに投入したりすることは止めない。つまり、認可済みの作成者は fleet のレビュー・QA・承認ゲートを通らずに main へ入れうる。`[external_participants]` に名義を足す決定には、この残るリスクに対して GitHub 側で強制する方法（マージできる人の制限、QA や hatai の承認を必須にする設定など）を hatai が選ぶか、この残るリスクを hatai が受け入れるかのどちらかを含め、追加する login・どちらの一覧か・残るリスクへの選択は `agent-team.policy.toml` が定める hatai の未編集の決定コメントに結び付ける
- fleet 外の作成者の PR では、初回の投入と再投入の直前に、`docs/agents/command-team-details.md` の「fleet 外の作成者の PR」の 6 のとおり認可条件を確かめ直していること
- `agent-team.policy.toml` の `[external_participants]` を変える PR では、名義の追加の根拠を指揮役が確かめる。その変更を求める Issue は、PR の `closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` のものがちょうど 1 件に決まること。1 件に決まらなければ根拠を確かめられないとする。PR の差分で新しく入る login（base 側に無く head 側にある login）、または base と head で所属する一覧が変わる login ごとに、対象 PR `<M>` のコメントで、本文先頭が `<!-- external-participants-add login=<その login> list=<collaborators|platform_identities> -->` の形で、2 行目が `residual-risk: accept` または `residual-risk: github-control <GitHub 側で強制する方法>` の、作成者が `hatai` で未編集（`created_at` と `updated_at` が同じ）のコメントを集め、そのうち時点条件に合うものがちょうど 1 件あることを確かめる。コメントは `scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<M>/comments --jq '.[] | select(.user.login == "hatai" and .created_at == .updated_at) | {id,body,created_at}'` で確かめる。対象 Issue `<N>` のコメントやほかの PR のコメントは使わない。追加する login、どちらの一覧か、残るリスクへの選択はこのコメントからだけ読み、その login の head 側の所属一覧が、そのコメントの list とちょうど一致することを確かめる。時点条件では、その login を main で最後に取り消した時点より後に作られたものだけを数え、時点を確かめられないときは根拠を確かめられないとする。取り消し時点と同時刻のものは数えない。最新の取り消しと時点の確かめ方は `agent-team.policy.toml` の `[external_participants]` の規定に従う。対象 Issue に現在 `ready-for-agent` のラベルがあることを確かめる。ラベルの確認には `scripts/agent-gh dev issue view <N> --json labels --jq '[.labels[].name]'` を使う。ラベルは hatai がその Issue を受け入れた証拠にとどめ、Issue 本文やラベルの timeline を決定の内容には使わない。編集されたコメントとほかの名義のコメントも使わない。有効なコメントが無い・2 件以上ある・対象 Issue に `ready-for-agent` が無い・login や list が PR の追加・置換分と一致しない・2 行目に残るリスクへの選択が読めないときは、根拠を確かめられないとする。login を削るだけで、新しい login を足さず残る login の所属一覧も変えない変更は、認可を狭める取り消しなのでこの決定コメントを要しない。根拠を確かめられないときはキューに投入せず、人間に確かめる
- 必須チェック（`mise run verify` と `pr-size`）が通っている
- Draft ではなく、タイトルに `WIP:` がない
- 現在の head と同じ SHA の QA の合格コメントがある。「変更の段階」の条件で QA を省ける軽の PR では、合格コメントの代わりにその条件を確かめる（QA 合格コメントの形と数え方は `docs/agents/qa-checklist.md` の「合格として数えるもの」が正本。`references/approve.md` の「QA 合格コメント」も見る）。SHA が head と違う合格・`pelway-qa` 名義でない合格・編集された合格・`run:` の無い合格は数えない。QA が確かめるまでは合格として扱わない
- Approve か QA 合格のあとに head が動いたときは、新しい head への Approve と QA 合格（QA を省ける PR では Approve）がそろっている。main の取り込みだけで動いたときは「main の取り込みのあとの確認」の範囲で取り直し、それ以外のコミットがあればレビューと QA をやり直す

## 未署名コミットの既定の扱い

PR のブランチに未署名コミットがあっても、それだけではレビュー・Ready 化・QA へ進めることを止めず、そのことだけでは hatai に確認しない。この既定で進められるのは、照合の対象の未署名コミットがすべて、下の表の条件を満たすときだけである。条件を満たさない（対象外）か、確かめられない（確認不能）コミットが 1 件でもあれば、この既定で進めず、hatai の判断に戻す。

照合は、レビュー開始前にはそのレビューを開始する担当（実装担当または指揮役）が、Ready 化前には実装担当が、QA 依頼とキュー投入の前には指揮役が行う。照合の対象は、対象 PR が現在の base に対して追加するコミット（`origin/main..<head>`）に限る。base にすでに含まれる未署名コミットは照合しない。対象の未署名コミットごとに、GitHub の署名状態、作者・committer の名義、親の数を確かめ、表を上から順に当てて最初に当たる行に従う。3 行目の記録は、そのコミットについて実装者メモか PR 本文に書かれたものだけを数える。

| 未署名コミット | 既定で進める条件 |
|---|---|
| main の取り込みの merge コミットで、「main の取り込みのあとの確認」の「未署名の merge コミット」に当たるもの | その項のとおり進める（記録は要らない） |
| 1 行目に当たらず、作者・committer の名義がそのブランチの担当と食い違うコミット | 進めない（どの記録があっても対象外） |
| 上の 2 行に当たらないコミット（実装コミットなど） | 再署名の失敗の記録（`scripts/agent-gh` の終了コードと、再署名の失敗の stderr の該当行）がある。`PELWAY_AGENT_SKIP_RESIGN=1` を使ったときは、その理由と evidence も要る |

3 行目では、GitHub API で表現できないこと（実行権限を持つ新規ファイル、workflow の変更、空コミットなど）だけの記録と、`agent-gh-resign` が警告して終了コード 0 で見送ったことだけの記録は、再署名の失敗の記録に数えない。自動の再署名が失敗した時点で止まる決まり（skill `implement-issue` の「止まる条件」）は、この既定では変わらない。

未署名コミットがあることを理由に、admin マージの対象（下の 3 つ）を広げない。マージの条件（上の「キューに投入する条件」の、現在の head への有効な Approve、必須チェックの通過、同じ SHA の `pelway-qa` の合格など）と、キュー投入・admin マージの実行者は変えない。指揮役・実装担当・開発リードは、未署名コミットを理由に自分でマージしない。未署名コミットがあるだけではキュー投入の経路を変えない。Trunk が未署名コミットを理由に拒否したことが分かったときは、指揮役はその PR を止め、`needs-human` を付けて hatai に報告する。拒否だけを理由に admin マージの対象に加えない。その後の扱いは hatai が決める。

## admin マージの対象

admin マージの対象（マージを hatai の admin マージで行う。これ以外には広げない）:

- round 4 以降に達した PR（レビューのラウンド。上限の範囲で修正と再レビューを続けるが、マージは hatai の admin マージで行う）
- `.github/` の下を変える PR
- `fnox.toml` を変える PR

キューの切り戻しと、必須チェックが失敗したままのマージは、admin マージの対象には加えない（対象は上の 3 つだけ。これ以外に広げない）。キューでマージできないこれらの PR は、上の 3 つのどれかに当たるときだけ admin マージされる。

## 投入のしかた（ケース A・B）

`pelway-dev[bot]` の承認状態の記録はこの節のこの行だけに置く。現在の状態: 承認済み（hatai が Trunk Bots で承認）。承認済みの状態では `scripts/agent-gh dev` を使う全担当が `/trunk merge` を投稿できる。`/trunk merge` の出どころを投入の時点で確かめる検査は無く、投稿者からは正しい投入かを見分けられない。代わりに見張りが、投入した人や経路によらず、マージごとに QA の合格と承認を照合する（「投入したあと」の「マージ後の照合」）。ケース A を通常の経路とする。承認を続けるか外すかは hatai が決める。実装担当は自分の PR に `/trunk merge` を投稿しない。

- ケース A（`pelway-dev[bot]` が承認済み）: 指揮役は上の条件を確かめたあと、投入の記録として PR に `[trunk-merge-request] head: <現在の head>` を残し、直後に `scripts/agent-gh dev pr comment <M> --body '/trunk merge'` で PR に `/trunk merge` をコメントして投入する。この投入は結果を伴う操作なので、指揮役は操作発行時の記録（常時ルール）に従って巡回記録に残し、投入の直後に `/trunk merge` コメントの ID を PR 番号・head とともに追記する。投入し直すときは、`[trunk-merge-request]` も巡回記録も投入ごとに新しく残す。これが通常の経路である。
- ケース B（承認が外れた・投入が断られたときの予備。Trunk が未署名コミットを理由に拒否した場合はこの予備に進まず、上の「未署名コミットの既定の扱い」の停止と報告に従う）: 指揮役は投入せず、投入の条件がそろったことを開発リード経由で hatai に伝える。hatai から実際に投入する旨が開発リード経由で伝えられたら、指揮役は投入直前の確認として、現在の head と最新の承認済み main を読み直し、上の「キューに投入する条件」をすべて再確認する。再確認できたときだけ、指揮役は PR に `[trunk-merge-precheck] head: <現在の head の 40 桁の SHA> main: <承認済み main の先頭の 40 桁の SHA>` を残し、そのコメントの URL を添えて同じ結果を開発リード経由で hatai に返す。このコメントは事前確認の記録で、単独では投入の裏付けにしない。hatai は、開発リード経由で返された今回の再確認の結果とコメント URL を受け、その URL が指す `pelway-dev[bot]` のコメントが未編集で、`head` が PR の現在の head、`main` が最新の承認済み main の先頭と一致することを確かめたときだけ、その確認の直後に `/trunk merge` をコメントするか、trunk-io のコメントのチェックボックスに印を付けて投入する。再確認できない、条件を満たさない、コメントが無い・読めない、確認後に投入条件が崩れた、または head か main が変わっているときは、指揮役は投入の保留を伝え、hatai は投入しない。指揮役は投入操作を行わず、投入直前の確認と投入後の確認を行う。この事前確認は投入前の関門で、投入後の照合を置き換えない。

## 投入したあと

- キューに入ったことは `trunk-io[bot]` のコメントで確かめる。`pelway-dev[bot]` が未承認のときは、エラーコメント（`This bot has not been approved to submit a PR to the queue.`）が付く。`hatai` の投入が受理されてマージされた後のコメントには `Submitted by <表示名> (`@hatai`) at <時刻>` が載る。`pelway-dev[bot]` の投入がマージまで進んだ実例（#891・#1197）のコメントは `Merged successfully` だけで、`Submitted by` の行が無い。`Submitted by` が載る書式での `pelway-dev[bot]` の login の表記は未確認である。行が無いコメントは下の 2 の「読み取れない」、表記が違うものは「投入者がそれ以外」に当たり、どちらも報告になる
- マージされたことは、マージコミットの作者が `trunk-io[bot]` であることと、PR の `closed`・`merged: true` の通知で確かめる。マージの検知は notify-grokbot の `pull_request`（`merged: true`）の通知と巡回で行う。`trunk-io[bot]` のマージごとに、下の「マージ後の照合」を行う
- マージ後の照合: 次の 1〜4 をすべて確かめる。外れるもの・確かめられないもの・対応を決められないものは、手順違反として hatai に報告する（指揮役の手作業の照合）。見張り（`scripts/conductor-watch.sh`）は、このうちマージ時刻での QA の合格と `pelway-review[bot]` の最新の判定だけを `main` へのすべてのマージについて照合し、確かめられないものを `MERGE unverified`・`MERGE admin` の行で watch.log に出す（行の扱いは runbook の「指揮役の定期巡回（スケジュール起床）」）。見張りの QA の判定は `docs/agents/qa-checklist.md` の「合格として数えるもの」のうち作成者・未編集・1 行目・`sha:`・`run:` の 5 条件に限り、`[review-invalid]` の記録とその解消は、QA を省ける軽の PR かを決めるときにだけ見る（承認の判定では見ない）。codex 担当の Approve、必須チェック、admin マージの対象、`[trunk-merge-request]`、承認があるときの `[review-invalid]`、fleet 外の作成者の PR の `Scope:`（QA とレビューの両方）、記録の書き換えの全件の確認は見張りが見ないので、行が出ないことを照合の代わりにしない。編集されたコメントとは、GraphQL の `lastEditedAt` に値があるもの、または REST の `created_at` と `updated_at` が違うものをいう。REST の時刻は秒単位で、作成と同じ秒の編集は差に出ないことがあるため、`lastEditedAt` を必ず読む。`lastEditedAt` を読めないコメントは、未編集と数えず、確かめられないものとして扱う。`trunk-io[bot]` のコメント（下の 1）を除き、条件がそろったことを示すコメント（投入、`[trunk-merge-request]`、QA 合格、`[review-invalid-resolved]`）は未編集のものだけを数える。条件が欠けたことを示すコメント（`[review-invalid]`、ラウンドサマリー）は、編集を理由に捨てず、正本の読み出しで数える。編集されたコメントは、どちらの種類でも、数えるかどうかを決めるだけで終えず、下の 3 の「記録の書き換え」に当てる
  1. 基準の値: マージされた head は `repos/hatai/Pelway/pulls/<M>` の `head.sha`（40 桁）、マージ時刻は `merged_at`。受理された投入の投入者と投入時刻は、`trunk-io[bot]`（`user.type` が `Bot`）のコメントの `Submitted by <表示名> (`@<login>`) at <時刻>` から読む。このコメントは Trunk が状態の更新のたびに編集し、書き込み権限を持つほかの名義も編集できるため、GraphQL の `userContentEdits`（コメントの `node_id` で引く）で編集履歴を全件読み、編集者が `trunk-io`（`Bot`）か `hatai`（`User`）だけのときに限って投入者と投入時刻を使う。ほかの編集者がいる、編集者を読めない編集がある、または全件を読めないときは報告する
  2. マージにつながった投入: 投入時刻に PR の head がマージされた head だったことを、ブランチの更新履歴で確かめる。履歴は `repos/hatai/Pelway/activity?ref=refs/heads/<PR の head.ref>`（`--paginate`）で読み、`timestamp` の順に並べる（ブランチが消えた後も読める）。投入時刻より前の最後の更新の `after` がマージされた head で、投入時刻からマージ時刻までに head を変える更新（`push`・`force_push`・ブランチの作成と削除）が無いときだけ、投入時の head がマージされたと数える。投入の後に head が動いたとき、投入時刻と同じ秒の更新があるとき、隣り合う更新の `before` と `after` がつながらないとき、履歴を読めないときは、投入者によらず報告する。`verify` の実行の時刻は、別の PR や前の head での実行がありうるため、head の証拠にしない。そのうえで、投入者に応じた証跡を確かめる
     - 投入者が `pelway-dev[bot]`（ケース A）: マージされた head が PR に来た時刻（上の最後の更新の `timestamp`）から投入時刻までを照合の期間とし、次をすべて満たすときだけ、その投入を指揮役の投入と数える。コメントの時刻の順だけで、受理された投入を決めない
       - 期間に作られた `/trunk merge` コメントが、作成者を問わずちょうど 1 件で、`pelway-dev[bot]` のものである。2 件以上あれば、どれが受理されたかを決められないので報告する
       - そのコメントの PR 番号・head・コメントの ID の組が指揮役の巡回記録にあり、その直前に、マージされた head と同じ SHA の `[trunk-merge-request]`（`pelway-dev[bot]` のコメント）がある
       - 期間に作られた `pelway-dev[bot]` のコメントに、編集されたもの（冒頭の定義）が無く、期間の始まりからマージ後の照合の時点までに、PR のコメントの削除（GraphQL の `timelineItems(itemTypes: [COMMENT_DELETED_EVENT])`）が無い。あれば、受理された投入の証跡が書き換えられた・消された場合と区別できないので報告する
     - 投入者が `hatai`（ケース B と、hatai が自分の判断で投入したとき）: 上の 1 の編集履歴の確かめと、上の head の確かめを通っていれば、hatai 本人の投入と数える。`/trunk merge` コメントか、チェックボックスかは問わず、投入した旨のコメントも求めない
     - 投入者がそれ以外、または読み取れない: 報告する
  3. 条件がそろっていた時刻: 「キューに投入する条件」の証跡は、照合の時点に存在するかではなく、投入時刻までにそろい、マージ時刻まで有効だったかで判定する。投入時刻とマージ時刻のそれぞれについて、その時刻までの記録だけで状態を組み立て直し、両方で条件を満たすことを確かめる。どちらかの状態を組み立て直せないときは、確かめられないものとして報告する。GitHub の時刻は秒単位なので、下の記録（レビューの投稿、dismiss、`[review-invalid]` とその解消、試行の開始、ジョブの完了、QA のコメント）の時刻が投入時刻またはマージ時刻と同じ秒で、どちらが先かによって判定が変わるときも、組み立て直せないものとして扱う。組み立て直せないものは「証跡を読めないとき」に当たり、hatai 本人の投入でも報告する
     - 記録の書き換え（3 と 4 の前提）: コメントの書き込み権限を持つ名義は、ほかの名義のコメントも編集・削除でき、条件が欠けたことを示す記録を書式ごと消すことも、条件がそろっていた証跡（QA 合格、`[review-invalid-resolved]` など）を後から数えられない形に変えることもできる。このため、判定に使う記録を残す名義（`pelway-dev[bot]`・`pelway-review[bot]`・`pelway-qa[bot]`・`hatai`）のコメントとレビューの全件を、本文の書式や未編集の条件で候補を絞る前に、作られた時期によらず確かめる。これらの名義のコメントに編集されたもの（冒頭の定義）がある、これらの名義のレビューに編集されたもの（GraphQL の `reviews` の `lastEditedAt` に値があるもの）がある、または照合の時点までに PR のコメントの削除（GraphQL の `COMMENT_DELETED_EVENT`）があるときは、3 と 4 の状態を組み立て直せないものとして扱い、hatai 本人の投入でも報告する。「条件が欠けていた」と巡回記録に残すだけで終えない
     - Approve（codex 担当のものを含む）: その時刻までに投稿されたレビューから、その時刻までに dismiss されたものを除き、残りに `references/approve.md` の「有効な Approve」の定義（最新の有効な判定、`[review-invalid]` の記録とその解消を含む）を当てる。記録と解消も、その時刻までのものだけを使う。dismiss は、PR の timeline（`repos/hatai/Pelway/issues/<M>/timeline`）の `review_dismissed` の `dismissed_review.review_id` と `created_at` で、レビューごとに対応させ、dismiss の前の判定は同じ記録の `dismissed_review.state` で読む。投入の時点で有効だった Request changes は、後で dismiss されていても、投入の時点では有効として扱う
     - 必須チェック（`mise run verify` と `pr-size`）: 対象 PR の実行だけを `repos/hatai/Pelway/actions/workflows/verify.yml/runs?head_sha=<head>&event=pull_request&branch=<PR の head.ref>` で読み、`head_repository.full_name` が `hatai/Pelway` のものに限る。実行の `pull_requests` は空のことがあり、同じブランチと SHA で作り直した PR の実行も同じ検索に載るため、`repos/hatai/Pelway/pulls?state=all&head=hatai:<PR の head.ref>` が返す PR が対象 PR の 1 件だけのときに限って、対象 PR の実行と数える。2 件以上なら「照合不能」とする。その時刻までに始まった試行（`actions/runs/<ID>/attempts/<n>` の `run_started_at`）のうち最新のものについて、2 つのジョブ（同じ試行の `/jobs`）がその時刻までに完了し、どちらも `success` であること。失敗したジョブだけをやり直したときも、やり直さなかったジョブは元の時刻と結果のまま最新の試行の `/jobs` に載るので、前の試行は見ない。`skipped` は通過に数えない。最新の試行が実行中なら前の成功を使わず「実行中」、成功以外で終わっていれば「失敗」、実行を特定できなければ「照合不能」と書き分けて、条件が欠けたものとして扱う（「照合不能」は証跡を読めないときに当たる）
     - QA 合格: `docs/agents/qa-checklist.md` の「合格として数えるもの」を満たし、`sha:` がマージされた head と一致し、`created_at` が投入時刻より前。QA を省ける軽の PR では、合格コメントの代わりに「変更の段階」の QA を省ける条件を、マージされた head と、投入時刻とマージ時刻のそれぞれで有効な Approve のすべての本文で確かめる
  4. admin マージの対象（上の 3 つ）に当たらなかったこと
  - hatai 本人の投入の扱い: 1 と 2 を通った hatai 本人の投入では、3 と 4 の条件が欠けていても手順違反として報告せず、`hatai の投入` として、PR 番号・head・欠けていた条件を巡回記録に残す。欠けた条件を満たしたことにはしない。2 の head の確かめで外れたとき（hatai の投入の後に push された変更がマージされたときを含む）と、証跡を読めないときは、hatai 本人の投入でも報告する。この扱いは照合の結果の分け方だけを決めるもので、「キューに投入する条件」と、指揮役が投入するときの照合は変えない
- 新しい push や Draft への戻しがあったら、または主 PR に未解消の `[review-invalid]` の記録か `needs-human` が付いたら、投入の条件が崩れたものとして hatai に報告する。`/trunk cancel` で取り消せるかは未決のため、指揮役は自分では取り消さない。条件が再び揃ったら（Approve と QA のやり直しを含む）投入し直す
- main への追いつき方・競合時の通知・`/trunk cancel` の効果はこのリポジトリでは未確認である。未確認の動作を実測済みのように扱わない。Trunk の動作の公式文書: https://docs.trunk.io/merge-queue/using-the-queue/reference.md 、https://docs.trunk.io/merge-queue/getting-started.md 、https://docs.trunk.io/merge-queue/administration/advanced-settings.md
- Trunk が競合や必須チェックで進めないまま PR が長時間 open のときは、実装担当に main の取り込みと衝突解消を頼み、hatai にも報告する。解消後のレビューと QA は「main の取り込みのあとの確認」の範囲で行う
- 複数の PR を投入してよい。投入の時点で各 PR が上の条件を満たしていることを確かめる。キューの順序と直列性は Trunk の公式文書に従う（上の URL）が、このリポジトリでの複数同時投入の実測は未確認である

部屋や指揮役の報告と GitHub が食い違ったら GitHub を正とし、報告の値では動かない。指揮役は報告を GitHub の CI 結果・sha・PR の状態と突き合わせてから動く（runbook の「報告行の扱い」と同じ原則）。

## ほかの PR 操作

マージ以外の PR・Issue への操作（base の変更、Draft の扱い、Issue のクローズ）は、先に「手当て・引き継ぎの前の確認」を通す。`<!-- split-plan -->` は hatai が分割を選んだ後に人間の名義の `gh issue comment` で Issue に書く。レビュー担当と実装担当は作成者が `hatai` で未編集であることで、実装担当（`pelway-dev`）や第三者のコメントと区別する。それ以外の GitHub の操作（読み取り、ラベル、ふつうのコメント）は `scripts/agent-gh dev` で行う。

- 実装担当は上限超過の差分を push せずに止まる。pr-size の上限超過は例外を設けず必ず分割する。split-plan の採否は hatai が決め、指揮役は分析と分割案の作成・推薦・決定の記録を行えるが単独では承認しない。レビュー担当（skill `review-pr`）は pr-size の fail を常に must-fix に数える。pr-size の失敗したままの PR は必須チェックを通らないためキューでマージできず、投入しない。運用まわりの PR（主な変更先が skill `write-issue` の手順 4 の「運用まわりの Issue」の定義に当たる PR）が pr-size を超えたときは、`<!-- split-plan -->` での分割を提案する（「分割を認めるとき」）。
- 必須チェックの完了待ち（投入前の CI 待ち、巡回での PR のベビーシット）は、ポーリングせず skill `pr-watch` の「待ち方」に従う（T3 のスレッドでは `watch_pull_request`）。マージの実行は Trunk Merge Queue が行うため、指揮役がマージコマンドを叩くことはない。
- skill `pr-watch` の `VERDICT green` は、その SHA でチェックが完走して通過していることの確認要素の 1 つ。上の「キューに投入する条件」を置き換えない。
- ブランチの最新化はキュー側で検査用の merge branch が扱う（公式文書は上の URL）。このリポジトリでは `.trunk/trunk.yaml` が `mise run verify` を Trunk Merge Queue の required status に登録している。指揮役が `pr update-branch` で手動に取り込む操作は、手当スレッドでの衝突解消などの例外を除き原則しない。
- 別の PR に積んだ PR（後の PR）の base は、親 PR（前の PR）のマージの前には替えない（「分割を認めるとき」）。親 PR のマージで head ブランチが削除されると、GitHub はそのブランチを base にする open な PR の base を、親 PR の base（main）へ自動で替える。キューに投入する時点で、積んだ PR の base が main であることを確かめる（base が親 PR のブランチのままだと、マージ先が main にならない）。
- PR ができたら mergeable を確かめる（`scripts/agent-gh dev pr view <M> --json mergeable`）。`CONFLICTING` の PR には GitHub が `pull_request` の workflow を動かさず、チェックが 1 つも付かない。実装担当に「main を取り込んで衝突を解消し、verify を通す」を送る。投入後に Trunk がマージできなかったときは、runbook の「マージキュー待ちの PR」に従う。
- マージしたら Issue から `agent:working` と `agent:devin` を外し、人間に報告する。
- マージが完了したら、ローカルの `main` を `origin/main` へ一致させる。`git fetch origin main` の後、ローカルの `main` が `origin/main` の先祖になっていることを確かめ（`git merge-base --is-ancestor main origin/main`）、`git merge --ff-only origin/main` を `main` で実行して fast-forward のみで行う。ローカルの `main` に origin に無いコミットがあって fast-forward できないときは、強制せず（rebase も reset もしない）そこで止めて、指揮役（代行の場合は hatai）へ報告する。
- Dependabot の PR の扱い（minor・patch の通常扱い、major・0.x の移行 Issue 化、Action の更新 PR での lockfile entry の確認と、欠けた場合の人間による fallback）は `docs/agents/command-team-details.md` の「Dependabot の PR の扱い」に従う。
