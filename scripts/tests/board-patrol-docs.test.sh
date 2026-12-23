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

# 条件4: implement-issue — 委託・再委託のたびに対象 PR へ委託記録コメント、
# 終わりの報告と実装者メモに対象 head の SHA の明示。
check cond4_implement_issue_review_request .agents/skills/implement-issue/SKILL.md \
  '[review-request] head:'
check cond4_implement_issue_head .agents/skills/implement-issue/SKILL.md \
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
check cond6_command_team_slots .agents/skills/command-team/SKILL.md \
  '`slots.json`' \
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
  'missing-required' \
  'codex を `use` に戻すか、人が担当を割り当て直す' \
  'security=yes'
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
  'キューに投入する条件' \
  'codex 担当の有効な Approve' \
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
check cond7_toml_ref_implement_issue .agents/skills/implement-issue/SKILL.md \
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
check cond8_merged_read_implement .agents/skills/implement-issue/SKILL.md \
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
check cond6d_command_team_trunk_merge .agents/skills/command-team/SKILL.md \
  '旧運用の Kodiak と `automerge` ラベルは廃止した' \
  '指揮役が行うのはケース A のキューへの投入と、投入直前・投入後の確認だけである' \
  '条件を満たしたら下のケースに従い' \
  '`automerge` ラベルだけではキューに入らない' \
  '`pelway-dev[bot]` の承認状態の記録はこの節のこの行だけに置く。現在の状態: ' \
  '出どころの検査は Issue #1100 の未決事項で今は無い' \
  'この検査が無い間も、ケース A を通常の経路とする' \
  'ケース A（`pelway-dev[bot]` が承認済み）' \
  'ケース B（承認が外れた・投入が断られたときの予備）' \
  '`[trunk-merge-request] head: <現在の head>` を残し' \
  'マージされた head に有効な Approve と必須チェックの通過と同じ SHA の QA 合格があり' \
  '同じ head の投入が指揮役の巡回記録にあるか' \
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
  '`.kodiak.toml` の削除は別の Issue（この Issue の対象外: #1102）' \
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
  '異なる判断を同時に待つときは、対象ごと・判断ごとに別の記録を残し' \
  '待ちの開始時刻は、次の順で判断ごとに 1 つ決める' \
  '外れた時刻より前の `since` を持つ記録は、投稿がその後でも、終わった待ちの記録として除く' \
  '残った記録を、解消したかどうかを見る前に、対象ごと・判断ごとにまとめる' \
  '`since` が決定より後の記録は、改めて求めた別の判断とする' \
  '`since` が決定より前の記録は、投稿が決定の後でも、決定前の判断の再掲とする' \
  '当たればまとまり全体を除く' \
  '決定の後に投稿された同じ判断の再掲も一緒に除き、新しい待ちとして数えない' \
  '残ったまとまりごとに、最初に作成された 1 件を使う' \
  '後のコメントだけで同じ待ちの `since` を更新しない' \
  '重複した記録があることは、開始時刻にも次の 5 の分け方にも影響しない' \
  '元の `since` と付与時刻が食い違うときは早い方' \
  '現在の `needs-human` が付いた後に待ち始めた別の判断' \
  'その記録自身の `since` を使い、付与時刻とは比べない' \
  'どちらとも確かめられないもの: 記録の `since` を使わず、付与時刻から数える' \
  '巡回の 24 時間判定と「判断待ちの一括出し」は、この基準で決めた開始時刻を使う' \
  '決定コメントが、どの記録の投稿より後かに関わらず、そのまとまりの待っている判断に答えていることを Issue・PR のコメントから確かめたとき' \
  'まとまりの `since` より前に出た決定は、改めて求めた判断への答えではないので、そのまとまりを解消しない' \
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
  '解消した判断をまとまりごと除き、残った判断ごとに最初に作成された 1 件を選んでから' \
  'ラベルを付けるきっかけになった判断では元の `since` と付与時刻の早い方' \
  'ラベルが付いた後に待ち始めたと確認できる別の判断では記録自身の `since`' \
  'どちらとも確かめられない記録では付与時刻を使う'
check cond9_command_team_ref .agents/skills/command-team/SKILL.md \
  'PR の判断待ち記録' \
  '巡回の処理順 5'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "board-patrol-docs: ok"
