#!/usr/bin/env bash
# round 4 到達の記録と、QA 依頼・マージ方法の順序（Issue #725 round 5）
# の文言を固定するテスト。
# 位置づけ: 文言が文書に存在することだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や整合性は評価しない（AGENTS.md「LLM judges」。意味の確認は PR 本文での引用と
# skill review-pr のレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF -- "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

# round 4 到達は現在のラウンド数と分け、履歴の最大値で記録する。
check round4_record_command_team .agents/skills/command-team/SKILL.md \
  '| round 4 以降のレビューでセキュリティ領域の must-fix が出た | ラウンドサマリーを残して止め、hatai の判断に戻す。' \
  '| ラウンドサマリーの履歴から round を確かめられない | 投入せず `needs-human` で人間に確かめる |'
check round4_record_command_team_merge .agents/skills/command-team/references/merge.md \
  '実装担当の終わりの報告のラウンド数ではなく、ラウンドサマリーの履歴で確かめる' \
  '初回の投入と再投入の前に' \
  'REST の `user.login` が `pelway-dev[bot]` で `user.type` が `Bot`' \
  '`created_at` と `updated_at` が同じ（未編集の）コメント' \
  '1 行目が `### review round <R>` のものを履歴として' \
  '確かめられないとき、または未編集のラウンドサマリーが 1 件も無いときは、キューに投入せずに `needs-human` で人間に確かめる'
check round4_record_command_team_rounds .agents/skills/command-team/references/rounds.md \
  'round 4 以降に達したかは、現在のラウンド数ではなく、連続したラウンドサマリーの履歴に残る最大の `<R>` で判定する' \
  '最大が 4 以上なら、後で 1 から数え直しても round 4 以降に達した PR のままとする' \
  '履歴を読めない・編集されたサマリーがある・番号の欠けがあるときは round 数を確かめられないので、キュー投入の対象外と判断せず `needs-human` で人間に確かめる' \
  'round 4 以降のレビューでセキュリティ領域（上のリスト）の must-fix が出たら、そのラウンドのサマリーを PR に残してから止めて'

# 実装担当のいない PR でも、指揮役が同じ記録を残す。
check conductor_round_summary docs/agents/grokbot-runbook.md \
  '結果を実装スレッドに送るときは実装担当が残し、結果を送らずに止めるときと実装スレッドに送らない PR では指揮役が残す' \
  'ラウンドサマリーは省略しない（記録としての使い道は skill `command-team` の「レビューのラウンド」）'

# 停止経路でもラウンドの記録を残し、番号は履歴から続ける。
check stop_paths_keep_round_record .agents/skills/implement-issue/SKILL.md \
  '| skill `command-team` の「レビューのラウンド」の round 4 以降のセキュリティ停止に当たった（条件と止まり方はその節） |' \
  'レビューの結果への対応の途中でこの表の条件に当たったときは、止まる前に skill `coordinate-review` の「ラウンドサマリー」の形のラウンドサマリーを PR に残す'
check round_summary_record_coordinate_summary .agents/skills/coordinate-review/references/summary.md \
  'ラウンドサマリーの `<R>` は、PR の未編集のラウンドサマリー履歴に残る最大 `<R>` から続ける' \
  'REST の `user.login` が `pelway-dev[bot]` で `user.type` が `Bot`、`created_at` と `updated_at` が同じ（未編集の）もので、1 行目が `### review round <R>` のものだけに限る' \
  '新しいラウンドでは最大 `<R>` + 1 を使い、同じラウンドのままやり直すときは同じ `<R>` を使う' \
  '`<R>` を推測せず、委託元の役割スキルが定める停止条件に従って止まる'

# 「ラウンドの数え方」の正本は skill command-team「レビューのラウンド」。ほかの節は同じ head・main の取り込み・
# 数え直し・履歴の連続と round 4 到達の判定を言い直さず、正本の節を示す参照にする（Issue #926）。
# いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check round_count_ref_command_team_merge .agents/skills/command-team/references/merge.md \
  'round 4 以降に達していないことを「レビューのラウンド」の判定で確かめる（round 4 以降に達したかの条件と、履歴から確かめられないときの条件は、その節が正本）'
check round_count_same_head_rebuttal .agents/skills/command-team/references/rounds.md \
  'ただし、反論だけで直すものが無い round（skill `implement-issue` の手順 9「Request changes のとき」）では' \
  '`[rebuttal]` の反論コメントを残して同じ head のレビューを再委託したとき' \
  'その再委託のレビューは新しいラウンドに数える'
check round_count_ref_implement .agents/skills/implement-issue/SKILL.md \
  '| ラウンドサマリーの履歴から round の記録を確かめられない（確かめられないときの条件は skill `command-team` の「レビューのラウンド」） |'
check round_count_ref_implement_review .agents/skills/implement-issue/references/review.md \
  'ラウンドの数え方（同じ head と main の取り込みの扱いを含む）は skill `command-team` の「レビューのラウンド」のとおり'
check round_count_ref_coordinate_summary .agents/skills/coordinate-review/references/summary.md \
  '新しいラウンドかどうかは skill `command-team` の「レビューのラウンド」の数え方で決める' \
  '仕様見直しでラウンドを数え直したとき（skill `command-team` の「レビューのラウンド」）も、サマリーの `<R>` は履歴から続ける' \
  '履歴から round の記録を確かめられないとき（条件と履歴の連続の定義は skill `command-team` の「レビューのラウンド」）は'
check round_count_ref_review_pr .agents/skills/review-pr/references/re-review.md \
  'どのレビューが同じラウンドに入るかは、ラウンドの数え方の正本である skill `command-team` の「レビューのラウンド」のとおり'
check round_count_ref_runbook docs/agents/grokbot-runbook.md \
  '1 ラウンドに複数のレビューがありうるため。ラウンドの数え方は skill `command-team` の「レビューのラウンド」'
check round_count_ref_spec docs/superpowers/specs/agent-team.md \
  'レビューのラウンドの数え方は skill `command-team` の「レビューのラウンド」、ラウンドサマリーの `<R>` の付け方（引き継いだスレッドと仕様見直しの数え直しのときを含む）は skill `coordinate-review` の「ラウンドサマリー」のとおり'

check conductor_stop_keeps_round_record docs/agents/grokbot-runbook.md \
  'その節のとおり止まる（ラウンドサマリーを誰が残すかは上の段落）'

# 変更の段階の正本と、QA を省ける条件・ラウンドの上限で止まる行（Issue #1375）。
check review_tiers .agents/skills/command-team/SKILL.md \
  '### 変更の段階' \
  'QA を省けるのは、次のどちらかの PR だけである' \
  '`--tier` が `tier=light` で、現在の head への有効な Approve のすべての本文が `Tier: light`' \
  '`--tier` が `tier=standard`、`--qa` が `qa=waivable` で、現在の head への有効な Approve のすべての本文が `Tier: light` か `Tier: standard`、かつ `QA-waive: yes`'
check review_tiers .agents/skills/command-team/references/review.md 'high-risk-triggers --qa' '5. 作成者が fleet 外でない'
check review_tiers AGENTS.md 'The QA pass is waived only in two cases' 'where `--qa` returns `qa=waivable`'
check review_tiers .agents/skills/review-pr/SKILL.md '`QA-waive: yes | no`'
check review_tiers .agents/skills/review-pr/references/posting.md 'QA-waive: yes | no' '行が無い Approve では QA を省けない'
check review_tiers .agents/skills/review-pr/SKILL.md 'Tier: light | standard | heavy'
check review_tiers .agents/skills/implement-issue/SKILL.md '| ラウンドが「変更の段階」の上限（軽 2・標準 3・重 6。'

# main の取り込みだけで head が変わったときの確認の正本の節（参照が 3 文書から向く）。
check merge_only_recheck .agents/skills/command-team/SKILL.md '### main の取り込みのあとの確認'
check merge_only_recheck docs/agents/qa-checklist.md '## main の取り込みのあとの QA'

# QA の依頼は admin マージの判定から独立させ、QA の合格後にマージ方法を分ける。
check qa_before_merge_method docs/agents/grokbot-runbook.md \
  '正本の条件のうち「admin マージの対象に当たらないこと」を除く条件が、QA の合格以外はそろっている PR は QA 待ちである' \
  '同じ SHA の QA の合格が出たら、admin マージの対象に当たる PR は hatai の admin マージに回し' \
  '正本の条件のうち「admin マージの対象に当たらないこと」を除く条件が QA の合格以外そろっていれば QA 待ちとして扱う'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-round-record-docs: ok"
