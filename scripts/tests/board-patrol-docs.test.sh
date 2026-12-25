#!/usr/bin/env bash
# ボード（GitHub Projects）主導の処理の流れ（Issue #290）の正本 5 文書の
# 必須文言を固定するテスト。
# 位置づけ: このスクリプトは「必須文言が正本 5 文書に存在する」ことと、廃止した運用を
# 現行手順として書く固定語句が無いことという観測可能な事実だけを確かめる決定的な検査
# （wording pin）。ほかの語句が残っていれば矛盾した記述でも通るため、意味・仕様の整合性の確認は
# PR 本文での引用と skill review-pr のレビューで行う（AGENTS.md「LLM judges」）。
# 文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

# check_absent <name> <file> <pattern...> — 廃止した運用を現行手順として書く
# 固定語句が file に無ければ合格。
check_absent() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if grep -qF "$p" "$ROOT/$file"; then
      failures+=("$name: $file に残っている: $p")
    fi
  done
}

# 条件1: agent-team.md — 人間の操作は 3 つ（タスク定義・Todo への移動・マージの委任）、
# 入口A は 起票＋ready-for-agent で Backlog、人間が Todo へ動かしたものから割り当て。
check cond1_agent_team_human_ops docs/superpowers/specs/agent-team.md \
  '人間が通常の運用で直接行うのは次の 3 つだけ' \
  'hard rule または個別の Issue が hatai の判断とする例外決定は hatai が行う' \
  'Todo へ動か'
check cond1_agent_team_entry_a docs/superpowers/specs/agent-team.md \
  'Backlog' \
  'Todo のカード'

# 条件2: grokbot-runbook.md — Todo＋ready-for-agent が着手条件、ラベルは保持、
# Todo の並び順に割り当て、巡回の具体手順（導出規則・整合チェック・停止・再開・
# 枠の数え方と除外・補助記録の追加項目）が集約されている。
check cond2_runbook_start_condition docs/agents/grokbot-runbook.md \
  'ready-for-agent` は外さない' \
  '返却順'
check cond2_runbook_patrol docs/agents/grokbot-runbook.md \
  'ステータスの導出規則' \
  '整合チェック' \
  '停止処理' \
  '再開手順' \
  '作業状態の印'
check cond2_runbook_slots docs/agents/grokbot-runbook.md \
  '停止中・再開処理中・再開待ち'
check cond2_runbook_aux docs/agents/grokbot-runbook.md \
  '主 PR' \
  '戻り先' \
  '前回ステータス'

# 条件3: command-team の条件つき詳細文書 — hatai の指摘の伝達に Changes requested への変更と
# 対応済みの記録、「hatai 待ち」を Ready to merge に置く規則、報告 PR に Part of #<番号> を書く義務。
check cond3_command_team_hatai docs/agents/command-team-details.md \
  'Changes requested' \
  '対応済み'
check cond3_command_team_hatai_wait docs/agents/command-team-details.md \
  'Ready to merge' \
  '[review-request-human]'
check cond3_command_team_report_pr docs/agents/command-team-details.md \
  '`Part of #<番号>`'

# 条件4: coordinate-review — 委託・再委託のたびに対象 PR へ委託記録コメント。
# implement-issue はその正本を参照し、終わりの報告と実装者メモに対象 head の SHA を明示する。
check cond4_coordinate_review_request_runs .agents/skills/coordinate-review/references/runs.md \
  '[review-request] head:'
check cond4_implement_issue_review_request_ref .agents/skills/implement-issue/references/review.md \
  '委託記録、`run=` の発行、実行の投稿と必要な実行の定義は、skill `coordinate-review` の「委託記録と実行の対応付け」に従う'
check cond4_implement_issue_head .agents/skills/implement-issue/references/report.md \
  '対象 head' \
  'implementer-record コメント' \
  'memo: <implementer-record コメントの URL>'
check cond4_runbook_memo_validation docs/agents/grokbot-runbook.md \
  '行の URL が元の Issue の implementer-record コメントを指し' \
  '`pelway-dev[bot]` による未編集の投稿'

# 条件5: write-issue — ボードには ready-for-agent を付けたものだけが載る
# （サブ Issue の例外を含む）、Todo への移動が人間の合図。
check cond5_write_issue_board .agents/skills/write-issue/SKILL.md \
  'ready-for-agent' \
  'サブ Issue' \
  'Todo'

# 条件6（Issue #714）: 枠の使用数は見張りの SLOTS の判定（watch.log の行と同じ数を書く
# slots.json）で読むことが、runbook の「3. 同時数と順番待ち」・「割り当て・停止・再開」と、
# skill command-team の「1. サイクルの始め」に書かれている。
check cond6_runbook_slots_lines docs/agents/grokbot-runbook.md \
  '`SLOTS <担当> <使用数>/<上限>` の行' \
  '`SLOTS over`' \
  '`SLOTS error`' \
  '`slots.json`' \
  'Issue の枠の使用数は見張りの `slots.json`'
check cond6_command_team_slots .agents/skills/command-team/references/assign.md \
  '`slots.json`'
check cond6_command_team_slots_cycle .agents/skills/command-team/references/cycle.md \
  '`SLOTS` の行' \
  'キューに置けるファイル名'

# 条件6b（Issue #804）: 必須の役に当たる担当の不足は、見張りの SLOTS missing の行と
# slots.json の missing に出ることが runbook に、codex が欠けるあいだ高リスク・
# security=yes の着手を止める決まりと直し方が command-team に書かれ、仕様には直し方と
# 着手の止め方の正本（command-team「割り当ての可否（blocker の確認）」）への参照が
# あること（文言の存在確認）。
check cond6b_runbook_missing docs/agents/grokbot-runbook.md \
  '`SLOTS missing <担当>`' \
  '`missing-required`' \
  'security=yes' \
  'codex の有効な approve'
check cond6b_command_team_missing_gate .agents/skills/command-team/SKILL.md \
  '`missing`' \
  'security=yes'
check cond6b_command_team_missing_gate_assign .agents/skills/command-team/references/assign.md \
  'missing-required' \
  'codex を `use` に戻すか、人が担当を割り当て直す'
check cond6b_spec_missing_gate docs/superpowers/specs/agent-team.md \
  'SLOTS missing' \
  'codex を `use` に戻すか、人が担当を割り当て直す' \
  '「割り当ての可否（blocker の確認）」'

# 条件6c（Issue #804・hatai 決定の追加条件）: マージには現在の head への codex の
# 有効な Approve が優先順位の表と独立して要ることが command-team の「マージ」（正本）に、
# codex が欠けるあいだ委託・Draft 解除をせず Draft のまま人に委ねる分岐が
# implement-issue に、missing の機械向けの経路が標準出力の `missing <担当>` の行
# であることが runbook と仕様に書かれ、仕様にはその関門の正本（command-team「マージ」の
# codex 担当の条件）への参照があること（文言の存在確認）。
check cond6c_command_team_merge_gate .agents/skills/command-team/SKILL.md \
  'codex 担当の有効な Approve'
check cond6c_command_team_merge_gate_merge .agents/skills/command-team/references/merge.md \
  'キューに投入する条件' \
  '委託記録の `to:` が codex の実行の投稿' \
  'codex の委託記録が無い'
check cond6c_implement_issue_draft_kept .agents/skills/implement-issue/SKILL.md \
  '`missing`' \
  'PR は Draft のまま' \
  'Draft を解除せず' \
  '不足なしとみなさ'
check cond6c_runbook_missing_channel docs/agents/grokbot-runbook.md \
  '`missing <担当>` の行'
check cond6c_spec_missing_channel docs/superpowers/specs/agent-team.md \
  '`missing <担当>` の行' \
  '「マージ」の codex 担当の条件'

# 条件7（Issue #715）: 上限と登録情報の正本が agent-team.toml であることが、
# 対象の 5 文書のそれぞれに参照として書かれている。
check cond7_toml_ref_spec docs/superpowers/specs/agent-team.md \
  'agent-team.toml'
check cond7_toml_ref_runbook docs/agents/grokbot-runbook.md \
  'agent-team.toml'
check cond7_toml_ref_command_team .agents/skills/command-team/SKILL.md \
  'agent-team.toml'
check cond7_toml_ref_implement_issue .agents/skills/implement-issue/references/results.md \
  'agent-team.toml'
check cond7_toml_ref_details docs/agents/command-team-details.md \
  'agent-team.toml'

# 条件8（Issue #804）: 共有ポリシーとマシン設定（agent-team.policy.toml と agent-team.toml）の表・
# 合成結果を読む規則・未決事項（needs-decision への引き継ぎ）が正本に書かれている。
check cond8_override_table docs/superpowers/specs/agent-team.md \
  'agent-team.policy.toml' \
  'agent-team.toml' \
  '上書き可' \
  '上書き不可' \
  'needs-decision'
check cond8_merged_read_implement .agents/skills/implement-issue/references/results.md \
  'agent-team.policy.toml' \
  'agent-team.toml' \
  'effective'
check cond8_merged_read_command_team .agents/skills/command-team/SKILL.md \
  'agent-team.policy.toml' \
  'agent-team.toml' \
  'effective'
check cond8_merged_read_runbook docs/agents/grokbot-runbook.md \
  'agent-team.policy.toml' \
  'agent-team.toml' \
  'effective'
check cond8_setup_doc docs/dev-environment.md \
  'agent-team.policy.toml' \
  'agent-team.toml' \
  'worktree-setup'

# 条件7b: command-team-details の調査の数え方に、停止中・再開処理中・再開待ちの
# 除外と agent:devin による内訳がある。
check cond7b_details_count docs/agents/command-team-details.md \
  '停止中・再開処理中・再開待ち' \
  'agent:devin'

# 条件7c: runbook の「3. 同時数と順番待ち」で、実装・調査の枠の使用数は
# 見張りが公開する slots.json で見る形になっている。
check cond7c_runbook_slots docs/agents/grokbot-runbook.md \
  '`slots.json`' \
  '[developers.<login>.slots]' \
  '巡回記録の割り当て表'

# 条件7d: 使用数か上限を確認できないとき（toml を読めないときを含む）は
# 割り当てない決まりが、runbook の枠の数え方にある。
check cond7d_runbook_no_assign docs/agents/grokbot-runbook.md \
  '使用数か上限を確認できなければ'



# 条件6d（Issue #1098）: マージキューは Trunk Merge Queue。投入は `/trunk merge`、
# pelway-dev[bot] の承認状態は 1 か所に書き、ケース A/B の両方の手順を残す。
check cond6d_command_team_trunk_merge .agents/skills/command-team/references/merge.md \
  '旧運用の Kodiak と `automerge` ラベルは廃止した' \
  '指揮役が行うのはケース A のキューへの投入と、投入直前・投入後の確認だけである' \
  '条件を満たしたら下のケースに従い' \
  '`automerge` ラベルだけではキューに入らない' \
  '`pelway-dev[bot]` の承認状態の記録はこの節のこの行だけに置く。現在の状態: ' \
  '出どころの検査は Issue #1100 の未決事項で今は無い' \
  'この検査が無い間も、ケース A を通常の経路とする' \
  'ケース A（`pelway-dev[bot]` が承認済み）' \
  'ケース B（承認が外れた・投入が断られたときの予備。Trunk が未署名コミットを理由に拒否した場合はこの予備に進まず' \
  '`[trunk-merge-request] head: <現在の head>` を残し' \
  '下の「マージ後の照合」を行う' \
  'PR 番号・head・コメントの ID の組が指揮役の巡回記録にあり' \
  '編集者が `trunk-io`（`Bot`）か `hatai`（`User`）だけのときに限って投入者と投入時刻を使う' \
  '投入の後に head が動いたとき、投入時刻と同じ秒の更新があるとき' \
  '`/trunk merge` コメントが、作成者を問わずちょうど 1 件で' \
  '受理された投入の証跡が書き換えられた・消された場合と区別できないので報告する' \
  '投入時刻までにそろい、マージ時刻まで有効だったかで判定する' \
  '後で dismiss されていても、投入の時点では有効として扱う' \
  '2 つのジョブ（同じ試行の `/jobs`）がその時刻までに完了し、どちらも `success` であること' \
  '`sha:` がマージされた head と一致し、`created_at` が投入時刻より前' \
  'どちらが先かによって判定が変わるときも、組み立て直せないものとして扱う' \
  '条件が欠けたことを示すコメント（`[review-invalid]`、ラウンドサマリー）は、編集を理由に捨てず、正本の読み出しで数える' \
  '編集されたコメントは、どちらの種類でも、数えるかどうかを決めるだけで終えず' \
  '判定に使う記録を残す名義（`pelway-dev[bot]`・`pelway-review[bot]`・`pelway-qa[bot]`・`hatai`）のコメントとレビューの全件を' \
  '本文の書式や未編集の条件で候補を絞る前に、作られた時期によらず確かめる' \
  '編集されたコメントとは、GraphQL の `lastEditedAt` に値があるもの、または REST の `created_at` と `updated_at` が違うもの' \
  '`lastEditedAt` を読めないコメントは、未編集と数えず、確かめられないものとして扱う' \
  '期間に作られた `pelway-dev[bot]` のコメントに、編集されたもの（冒頭の定義）が無く' \
  'これらの名義のコメントに編集されたもの（冒頭の定義）がある' \
  'これらの名義のレビューに編集されたもの（GraphQL の `reviews` の `lastEditedAt` に値があるもの）がある' \
  '照合の時点までに PR のコメントの削除（GraphQL の `COMMENT_DELETED_EVENT`）がある' \
  '3 と 4 の状態を組み立て直せないものとして扱い、hatai 本人の投入でも報告する' \
  '「条件が欠けていた」と巡回記録に残すだけで終えない' \
  '返す PR が対象 PR の 1 件だけのときに限って、対象 PR の実行と数える' \
  'やり直さなかったジョブは元の時刻と結果のまま最新の試行の `/jobs` に載る' \
  '証跡を読めないときは、hatai 本人の投入でも報告する' \
  '実装担当は自分の PR に `/trunk merge` を投稿しない' \
  '手順違反として hatai に報告する' \
  'scripts/agent-gh dev pr comment <M> --body' \
  '`/trunk merge` をコメントして投入する' \
  'キューに入ったことは `trunk-io[bot]` のコメントで確かめる' \
  'マージコミットの作者が `trunk-io[bot]`' \
  'Trunk の競合時の通知はこのリポジトリでは未確認のままにする' \
  'ケース A のキューへの投入と投入後の確認は「マージ」の手順に従って指揮役が行う' \
  'ケース B の投入は hatai 本人が行い' \
  'マージの実行は Trunk Merge Queue か hatai の admin マージだけに限る' \
  '現在の head と最新の承認済み main を読み直し' \
  '上の「キューに投入する条件」をすべて再確認する' \
  '`[trunk-merge-precheck] head: <現在の head の 40 桁の SHA> main: <承認済み main の先頭の 40 桁の SHA>` を残し' \
  'このコメントは事前確認の記録で、単独では投入の裏付けにしない' \
  'そのコメントの URL を添えて同じ結果を開発リード経由で hatai に返す' \
  '開発リード経由で返された今回の再確認の結果とコメント URL を受け' \
  'その URL が指す `pelway-dev[bot]` のコメントが未編集で' \
  'その確認の直後に `/trunk merge` をコメントするか' \
  '確認後に投入条件が崩れた' \
  '指揮役は投入の保留を伝え、hatai は投入しない' \
  '指揮役は投入操作を行わず、投入直前の確認と投入後の確認を行う' \
  'この事前確認は投入前の関門で、投入後の照合を置き換えない' \
  '見張りの Trunk 対応は Issue #1100 に委ねる'
check_absent cond6d_pr_steward_legacy_absent .agents/skills/command-team/SKILL.md \
  'Kodiak がコンフリクトで `automerge` を外した PR' \
  'マージは Kodiak または hatai の admin マージだけが行う' \
  'マージキューへの投入は従来どおり'
check_absent cond6d_pr_steward_legacy_absent_merge .agents/skills/command-team/references/merge.md \
  'Kodiak がコンフリクトで `automerge` を外した PR' \
  'マージは Kodiak または hatai の admin マージだけが行う' \
  'マージキューへの投入は従来どおり'
check cond6d_runbook_trunk_merge docs/agents/grokbot-runbook.md \
  'ケース A' \
  'ケース B' \
  '`/trunk merge`' \
  '`[trunk-merge-request] head: <現在の head>` を残してから' \
  '`[trunk-merge-precheck]`' \
  'そのコメントの URL を添えて同じ結果を開発リード経由で hatai に返し' \
  'hatai 本人がその確認の直後に' \
  '指揮役は投入操作を行わず、投入直前の確認と投入後の確認を行う' \
  'ケース A では指揮役が、ケース B では hatai 本人が' \
  'https://docs.trunk.io/merge-queue/using-the-queue/reference.md'
check cond6d_spec_trunk_merge docs/superpowers/specs/agent-team.md \
  'マージキューとして Trunk Merge Queue を採用する' \
  '現在の head と最新の承認済み main で再確認して `[trunk-merge-precheck]` を残したあと' \
  'ケース A では投入し、ケース B では投入直前の確認を行う' \
  'ケース B の投入は hatai 本人が行う' \
  'hatai の設定。未確認'

# 条件9（Issue #1339）: 判断待ちの PR に残す 1 行記録の形、記録として数える条件、
# hatai 名義の記録と決定コメントの区別、解消の扱い、24 時間超えを巡回で拾うこと、
# PR だけの needs-human も対象であること、重ねて通知しないことが正本に書かれている。
check cond9_runbook_human_wait_record docs/agents/grokbot-runbook.md \
  'PR の判断待ち記録' \
  '<!-- human-wait pr=<M> head=<SHA> label=<issue|pr> since=<YYYY-MM-DDTHH:MM:SS+09:00> --> 判断待ち:' \
  '作成者が `pelway-dev[bot]`' \
  'または `hatai`' \
  '`created_at` と `updated_at` が同じ未編集' \
  'ほかの作成者の同じ形のコメントは記録として扱わない' \
  '`<!-- human-wait` の marker で hatai の決定コメントと区別する' \
  '判断の裏付けにしない' \
  'PR の head が変わって判断の前提が変わった' \
  '`head` には待ちにした時点の対象 PR の head の SHA' \
  '`label` には、その待ちで実際に `needs-human` を付けた対象' \
  '作成時刻が新しい記録を無条件で現在の待ちにしない' \
  '`label` と `since` が同じ記録を 1 つの待ちとし、どちらかが違えば別の待ちとする' \
  '再掲は元の `since` を引き継ぐので、いつ投稿されても元の待ちに入る' \
  '`since` が、その待ちの最初の記録の `created_at` より後なら書き損じなので、その `created_at` とする' \
  '記録に書かれた `since` ではなく待ちの時刻を使う' \
  '待ちの時刻が外れた時刻より前の待ちは、終わった待ちとして除く' \
  '残った待ちのうち待ちの時刻が最も早いものを、現在の `needs-human` を付けるきっかけになった待ちとする' \
  '解消したかどうかを見る前に決める' \
  '開始時刻は、待ちの時刻とする' \
  'きっかけになった待ちでは、待ちの時刻と付与時刻の早い方を使う' \
  '巡回の 24 時間判定と「判断待ちの一括出し」は、この基準で決めた開始時刻を使う' \
  '決定コメントが、その待ちの時刻（手順 2）より後に出ていて、記録に書いた待っている判断に答えていることを Issue・PR のコメントから確かめたとき' \
  '決定は、それより前に始まった待ちだけを解消する' \
  'すべてに答えが出るまで解消しない' \
  '別の待ちには、既にある記録と違う `since` を書く' \
  '元の `since` を保つ'
check cond9_runbook_human_wait_patrol docs/agents/grokbot-runbook.md \
  'open な PR の有効な判断待ち記録' \
  '「PR の判断待ち記録」の基準で決めた待ちの開始時刻（JST）から 24 時間を超えた判断待ち' \
  '報告の「判断待ち」の節に出す' \
  'PR だけに `needs-human` が付いた待ち' \
  '新しい通知やエスカレーションではない' \
  '通知・エスカレーションを重ねない' \
  '初めて 24 時間を超えた待ちは、ほかに変化が無くても通常の巡回報告を出す条件' \
  '同じ待ちだけが残っている巡回では、そのことだけでは新しい報告を出さず'
check cond9_runbook_human_wait_batch docs/agents/grokbot-runbook.md \
  '待ちの長さを「PR の判断待ち記録」の基準で決めた開始時刻から数える' \
  'その基準は巡回の 24 時間判定と同じで' \
  '`label` と `since` が同じ記録を 1 つの待ちとし、解消した待ちを除いて数える'
# 条件9（Issue #1400）: hatai 名義の判断待ち記録を、人間のレビューコメントとして扱わない。
check cond9_runbook_human_wait_not_review docs/agents/grokbot-runbook.md \
  '1 行目が `<!-- human-wait` で始まるコメント（「7. エスカレーションと停滞」の「PR の判断待ち記録」）は、編集の有無によらず、通常の PR コメントに含めない' \
  '`needs-human` の有無によらず、紐づく Issue を Changes requested にせず、実装スレッドに伝達せず、対応済みにも記録しない' \
  'Approve と、1 行目が `<!-- human-wait` で始まる判断待ち記録は除く'
# 条件9（Issue #1401）: since を過去に書き損じたときの直し方、Issue と PR の両方に
# needs-human を付けたときの記録と数え方、伝達の対象の決まりの参照。
check cond9_runbook_human_wait_past_since docs/agents/grokbot-runbook.md \
  '記録を残した者は、投稿の直後に `since` を読み返し' \
  '実際より前の時刻に書き損じていたら、そのコメントを編集して 1 行目の末尾に「（無効: since の誤り）」と書き足し、正しい `since` で新しい記録を残す' \
  '1 行目の先頭の `<!-- human-wait` の marker は消さない' \
  '例 4: '
check cond9_runbook_human_wait_both_labels docs/agents/grokbot-runbook.md \
  '`label=issue` の記録を 1 つだけ残し、`label=pr` の記録は残さない' \
  '巡回の 24 時間判定では、この待ちを Issue の 1 件として数える' \
  'Issue の項目だけを出し、PR のリンクをその項目の「何を決めるか」に添える'
# 条件9（Issue #1416）: 両方に needs-human が付いた項目は、まだ決まっていない最も早い待ちから数える。
check cond9_runbook_both_labels_earliest docs/agents/grokbot-runbook.md \
  'Issue の待ちの時刻（補助記録の `waiting_since`。無ければ `needs-human` が付いた時刻）と、記録の開始時刻のうち、早い方から数える' \
  'Issue の先の判断に決定が出ていて、残るのが記録の待ちだけなら、記録の開始時刻から数える' \
  '一括出しでの長さは、「判断待ちの一括出し」のとおり Issue の先の待ちも含めて数える'
check cond9_details_relay_scope docs/agents/command-team-details.md \
  '伝達の対象になるコメントは、runbook の「hatai のレビューに関する連動」に従う'
check cond9_command_team_ref .agents/skills/command-team/SKILL.md \
  'PR の判断待ち記録' \
  '巡回の処理順 5'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "board-patrol-docs: ok"
