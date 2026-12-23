#!/usr/bin/env bash
# レビューと委託の手順（Issue #594）の文言を固定するテスト。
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

# section_text <file> <heading> — file から heading のレベル 2 節だけを取り出す。
section_text() {
  local file="$1" heading="$2"
  awk -v heading="$heading" '
    index($0, heading) == 1 { in_section = 1; print; next }
    in_section && /^## / { exit }
    in_section { print }
  ' "$ROOT/$file"
}

# check_section <name> <file> <heading> <pattern...> — すべての pattern が節の中にあれば合格。
check_section() {
  local name="$1" file="$2" heading="$3"
  shift 3
  local text p
  text="$(section_text "$file" "$heading")"
  for p in "$@"; do
    if ! grep -qF -- "$p" <<<"$text"; then
      failures+=("$name: $file の $heading に無い: $p")
    fi
  done
}

# 2 回目以降のレビューは前回の sha からの差分と前回の must-fix を見る。差分の外は nit か PR 外の所見。
check review_rereview_scope .agents/skills/review-pr/SKILL.md \
  '前回レビューした sha（`Reviewed:` の行）から今の head までの差分と、前回の must-fix が直ったかを見る' \
  '差分の外で新しく見つけたことは nit か PR 外の所見にする。must-fix にしてよいのは、この PR が入れた正しさ・安全性の欠陥だけ'

# PR の範囲外の安全上の所見は PR に書かず、委託者への返答に書く。
check review_out_of_scope .agents/skills/review-pr/SKILL.md \
  'PR の範囲外の安全上の所見は PR に書かず、委託者への返答（手順 5 の `out-of-scope:` の行）に書く'

# 最初の手順で実行環境を確かめる。
check review_runtime_check .agents/skills/review-pr/SKILL.md \
  '### 1. 実行環境を確かめ、材料を集める' \
  '`verdict: failed`、`error: wrong runtime` で報告して止まる'

# チェックの完了を待ってからレビューする。
check review_waits_checks .agents/skills/review-pr/SKILL.md \
  '`checks pending` で失敗を返さず、skill `pr-watch` の「待ち方」で待ってからレビューする' \
  'error: checks timeout'
check pr_watch_reviewer_row .agents/skills/pr-watch/SKILL.md \
  'レビュー担当（skill `review-pr`。委託の子もトップレベルのスレッドも）' \
  'scripts/agent-gh review pr checks <N> --required --watch --interval 30'
check implementer_checks_timeout .agents/skills/implement-issue/SKILL.md \
  '委託した子が `error: checks timeout` を報告したときも、同じラウンドとして数えずに完了を待って再委託する'
check runbook_checks_timeout docs/agents/grokbot-runbook.md \
  '`error: checks timeout` なら'

# 利用の上限による failed は自動で再開されるため、手で予約せず、連続 failed に数えない。
check implementer_limit_resume .agents/skills/implement-issue/SKILL.md \
  '利用の上限による failed は、上限が解けると自動で再開される' \
  '利用の上限かどうかは、子の報告に `error:` が無いか文言だけでは決められないとき、`t3_thread_read`（`view: activity`）の error で確かめる（`Usage limit reached` など）' \
  '自動再開した実行の扱いは skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」に従うので' \
  '手で予約しない' \
  'そのガードで止まった実行の代わりに今の head を見てもらうには、上限が解けて自動再開が終わってから新しい委託記録を残して委託し直す' \
  '`Guard:` の行、主担当交代後の `review-owner handoff:` の行は、skill `coordinate-review` の「レビュー委託の形式」に従う' \
  '上限による failed は 2 回連続の failed に数えない' \
  '委託が 2 回連続で `failed`（`checks timeout`・`wrong runtime`・利用の上限による `failed` は数えない）'
check implementer_limit_resume_step9 .agents/skills/implement-issue/SKILL.md \
  '利用の上限による failed は手順 8 の扱いに従う'
check guard_scope_command_team .agents/skills/coordinate-review/SKILL.md \
  '- 委託・遅延実行タスクの陳腐化ガード' \
  'レビュー・QA の委託（初回・再委託）と、遅延実行タスク' \
  '`task` の値は最初の 2 行だけを示し、下の段落の `Guard:` の行を足してから使う'

check guard_task_shape_implement .agents/skills/coordinate-review/SKILL.md \
  'task の最初の 2 行は次のとおりにする' \
  '`Guard:` の行は下の段落で足す' \
  '`task` の値は最初の 2 行だけを示し、下の段落の `Guard:` の行を足してから使う'

# 反論だけの同じ head への再委託では、反論後の投稿だけをガード (b) の成果に数える。
# 結び付かない投稿は時刻に関係なく止める。いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check guard_same_head_rebuttal_exception .agents/skills/coordinate-review/SKILL.md \
  '反論だけで直すものが無い round の同じ head への再委託では、(b) の成果に数えるレビューを、最新の有効な `[rebuttal]` の `created_at` より後に投稿されたものに限る' \
  '有効な `[rebuttal]` は、1 行目が `[rebuttal] review: `、2 行目が `head: <指定 SHA>`、`created_at` と `updated_at` が同じで、投稿者が `pelway-dev[bot]` または `hatai` の PR コメントである' \
  '有効な `[rebuttal]` が無いときはこの例外を使わない' \
  'この例外は、`Assigned:` の行の `run=<ID>` が指す委託記録の `created_at` が最新の有効な `[rebuttal]` の `created_at` より後のレビュー委託だけに使う' \
  'この例外の照合では、レビュー・`[rebuttal]` のコメント・委託記録を REST API（`pulls/<M>/reviews`・`issues/<M>/comments`・`issues/comments/<ID>`）で読む' \
  '末尾行に `run=` が無いレビューは時刻に関係なく (b) の成果に数える' \
  'ほかの再委託で前の投稿を無視する根拠にしない'
check guard_same_head_rebuttal_implement .agents/skills/coordinate-review/SKILL.md \
  '反論だけで直すものが無い round の同じ head への再委託でも `Guard:` の行の形は変えない' \
  '反論後の投稿だけを (b) の成果に数える例外の条件と確かめ方も、同じ節に従う'

# 実装担当は PR 外の所見を終わりの報告に書き、公開の Issue を立てない。
check implementer_out_of_scope .agents/skills/implement-issue/SKILL.md \
  'PR 外の所見を受けたら、終わりの報告（指揮役か hatai あて）の `out-of-scope:` の行に書き、公開の Issue は立てない'

# delegate_task の呼び出しを丸ごと写せるブロック。
check implementer_delegate_block .agents/skills/coordinate-review/SKILL.md \
  '"runtimeMode": "<レビュー担当の runtimeMode>"' \
  '`runtimeMode` は Codex・Claude では `auto-accept-edits`、Devin CLI では `approval-required` にする' \
  '"isolation": "worktree"' \
  '"role": "review"' \
  '"providerInstanceId": "codex_review"'
check conductor_delegate_block .agents/skills/coordinate-review/SKILL.md \
  '"runtimeMode": "<レビュー担当の runtimeMode>"' \
  '`runtimeMode` は Codex・Claude では `auto-accept-edits`、Devin CLI では `approval-required` にする' \
  '"isolation": "worktree"' \
  '"role": "review"' \
  '"providerInstanceId": "codex_review"'

# Codex・Claude・Devin CLI のレビューは、レビュー専用インスタンスの実値で委託・起動する。
# 汎用インスタンスを使わないこと、誤って立ったときの起動時チェックと停止手順を 3 文書にそろえる（Issue #844）。
check review_instance_values_implement .agents/skills/coordinate-review/SKILL.md \
  'Codex・Claude・Devin CLI のレビューでは、`target.providerInstanceId` にレビュー専用インスタンスの実値 `codex_review`・`claude_review`・`devin_review` を書き、`target.model` も必ず一緒に書く。' \
  '汎用インスタンスの `codex`・`claude` はレビューに使わない。' \
  '誤って汎用インスタンスで立ったレビューは、委託環境に公開された T3 の GitHub 変更ツールを review-pr の起動時チェックが見つけ、`設定の不備` で止まる。' \
  '`auto`・`full-access` に変えたり、ツール公開を回避したりして再送せず、投稿の有無を確かめて `[review-invalid]` の記録・停止の手順に従う。' \
  'インスタンス名を変えるときは、`agent-team.policy.toml`・`docs/dev-environment.md`・`coordinate-review`・`implement-issue`・`command-team`・`docs/agents/grokbot-runbook.md`・文言 pin を同じ PR でそろえる。'
check review_instance_values_command_team .agents/skills/coordinate-review/SKILL.md \
  'Codex・Claude・Devin CLI のレビューでは、`target.providerInstanceId` にレビュー専用インスタンスの実値 `codex_review`・`claude_review`・`devin_review` を書き、`target.model` も必ず一緒に書く。' \
  '汎用インスタンスの `codex`・`claude` はレビューに使わない。' \
  '誤って汎用インスタンスで立ったレビューは、委託環境に公開された T3 の GitHub 変更ツールを review-pr の起動時チェックが見つけ、`設定の不備` で止まる。' \
  '`auto`・`full-access` に変えたり、ツール公開を回避したりして再送せず、投稿の有無を確かめて `[review-invalid]` の記録・停止の手順に従う。' \
  'インスタンス名を変えるときは、`agent-team.policy.toml`・`docs/dev-environment.md`・`coordinate-review`・`implement-issue`・`command-team`・`docs/agents/grokbot-runbook.md`・文言 pin を同じ PR でそろえる。'
check review_instance_values_runbook docs/agents/grokbot-runbook.md \
  'レビューのスレッドでは、`modelSelection.instanceId` にレビュー専用インスタンスの実値 `codex_review`・`claude_review`・`devin_review` を書き、`modelSelection.model` も必ず一緒に書く。' \
  '汎用インスタンスの `codex`・`claude` はレビューに使わない。' \
  't3 thread start --provider codex_review --model' \
  'レビュースレッドを `t3_thread_launch` で立てるときの引数の例。Claude では `modelSelection.instanceId` を `claude_review`、ブランチを `review/<M>-c<k>`、割り当ての行の `agent=` を `claude` に換える。Devin CLI では `modelSelection.instanceId` を `devin_review`、ブランチを `review/<M>-d<k>`、割り当ての行の `agent=` を `devin` に換え、`runtimeMode` を `approval-required` に換え（割り当ての行の `runtimeMode=` も `approval-required`）、`modelSelection.options` には `mode` だけを入れる。' \
  'Codex のレビュー用インスタンスは `codex_review`、Claude のレビュー用インスタンスは `claude_review`、Devin CLI のレビュー用インスタンスは `devin_review` で、汎用インスタンスの `codex`・`claude` はレビューに使わない。' \
  '誤って汎用インスタンスで立ったレビューは、委託環境に公開された T3 の GitHub 変更ツールを review-pr の起動時チェックが見つけ、`設定の不備` で止まる。' \
  '`auto`・`full-access` に変えたり、ツール公開を回避したりして再送せず、投稿の有無を確かめて `[review-invalid]` の記録・停止の手順に従う。' \
  'インスタンス名を変えるときは、`agent-team.policy.toml`・`docs/dev-environment.md`・`coordinate-review`・`implement-issue`・`command-team`・`docs/agents/grokbot-runbook.md`・文言 pin を同じ PR でそろえる。'

# レビュー担当が runtimeMode を照合できるよう、Assigned 行にも値を載せる（PR #1052 round 1 の指摘）。
check assigned_runtime_implement .agents/skills/coordinate-review/SKILL.md \
  'runtimeMode=<auto-accept-edits|approval-required> security=yes run=<委託記録のコメント ID>'
check assigned_runtime_command_team .agents/skills/command-team/SKILL.md \
  'runtimeMode=<auto-accept-edits|approval-required> security=yes run=<委託記録のコメント ID>'
check assigned_runtime_runbook docs/agents/grokbot-runbook.md \
  'runtimeMode=auto-accept-edits security=yes run=<委託記録のコメント ID>'
check review_runtime_assigned_check .agents/skills/review-pr/SKILL.md \
  '開始時の指示の 2 行目の `Assigned:` の行を読み' \
  '`runtimeMode=approval-required` が書かれていること'

check reviewer_line_template_runtime .agents/skills/review-pr/SKILL.md \
  'Reviewer: agent=<codex|claude|devin> model=<モデル名> effort=<effort> runtimeMode=<auto-accept-edits|approval-required> security=yes run=<委託記録のコメント ID>'

# 委託・起動の前に instance.review が main の最新の版の dev-environment.md が名指す確認済みインスタンスと一致することを確かめる照合（PR #722 の指摘）。
check instance_match_implement .agents/skills/coordinate-review/SKILL.md \
  'main の最新の版の `docs/dev-environment.md`（読めなければ委託・起動を止める）の「レビュー担当の Codex」「レビュー担当の Claude」「レビュー担当の Devin CLI」の節が名指すインスタンスと一致しなければ'
check instance_match_command_team .agents/skills/command-team/SKILL.md \
  'main の最新の版の `docs/dev-environment.md`（読めなければ委託・起動を止める）の「レビュー担当の Codex」「レビュー担当の Claude」「レビュー担当の Devin CLI」の節が名指すインスタンスと一致しなければ'
check instance_match_runbook_launch docs/agents/grokbot-runbook.md \
  'main の最新の版の `docs/dev-environment.md`（読めなければ起動を止める）の「レビュー担当の Codex」「レビュー担当の Claude」「レビュー担当の Devin CLI」の節が名指すインスタンスと一致しなければ、起動を止める。'
check instance_match_runbook_review docs/agents/grokbot-runbook.md \
  'main の最新の版の `docs/dev-environment.md`（読めなければ起動を止める）の「レビュー担当の Codex」「レビュー担当の Claude」「レビュー担当の Devin CLI」の節が名指すインスタンスと一致しなければ起動を止める）'
check instance_match_spec docs/superpowers/specs/agent-team.md \
  'main の最新の版の `docs/dev-environment.md`（読めなければ委託・起動しない）の「レビュー担当の Codex」「レビュー担当の Claude」「レビュー担当の Devin CLI」の節が名指すインスタンスと一致するものだけを使う'

# toml だけを変える PR が高リスク・security=yes の条件を抜ける経路を閉じた文言（round 7〜9 の指摘）。
check highrisk_toml_command_team .agents/skills/command-team/SKILL.md \
  '`agent-team.policy.toml` の変更、pr-size の追加行が 400 を超える'
check security_yes_toml_implement .agents/skills/implement-issue/SKILL.md \
  '`agent-team.policy.toml` を変えている、認証・認可・トークン・鍵・暗号・sandbox・egress・gateway・テナント分離・監査に触れている'

# 人間のアカウントで投稿する道具で hatai の判断を書く条件（AGENTS.md の英語化に合わせてピンを英語に直した）。
check agents_human_account AGENTS.md \
  'Write hatai'\''s judgment through tools that post under the human'\''s account (such as T3'\''s `comment_on_issue`) only when hatai has explicitly chosen the wording or the option'

# レビュー委託の標準手順に fail-closed のツール一覧チェックが明記されている（Issue #581）。
# チェックに失敗したレビュー（error: が 設定の不備: で始まる verdict: failed）は結果を採用しない。
# 投稿済みのレビュー（投稿の後に 設定の不備: で失敗を報告したレビュー担当の投稿）の数え方は、正本の
# command-team「hatai のレビューの扱い」の「有効な Approve」に置き、ほかの節は参照する（下の valid_approve_ref_*）。
check fail_closed_review_pr .agents/skills/review-pr/SKILL.md \
  '自分に渡されたツール名の一覧を最後の返答より前のメッセージに記録' \
  '設定の不備: ツール名の一覧が読めない'
check fail_closed_implement_issue .agents/skills/coordinate-review/SKILL.md \
  'fail-closed のツール一覧チェック' \
  '書き込み系ツールが含まれる、または一覧が読めないときは何もせず終了する' \
  '結果を採用しない' \
  '投稿済みのレビュー'
check fail_closed_command_team .agents/skills/coordinate-review/SKILL.md \
  'fail-closed のツール一覧チェック' \
  '書き込み系ツールが含まれる、または一覧が読めないときは何もせず終了する' \
  '結果を採用しない' \
  '投稿済みのレビューの数え方は skill `command-team` の「hatai のレビューの扱い」の「有効な Approve」が正本'
check fail_closed_valid_approve_counting_command_team .agents/skills/command-team/SKILL.md \
  '投稿したレビュー担当が後から `error:` が `設定の不備:` で始まる `verdict: failed` を報告したレビューは'
check fail_closed_runbook docs/agents/grokbot-runbook.md \
  'fail-closed のツール一覧チェック' \
  '書き込み系ツールが含まれる、または一覧が読めないときは何もせず終了する' \
  '結果を採用しない' \
  '投稿済みのレビュー'
check fail_closed_spec docs/superpowers/specs/agent-team.md \
  'fail-closed のツール一覧チェック' \
  '結果を採用しない' \
  '投稿済みのレビュー'

# T3 設定で有効化した MCP サーバー由来のツールは、正本の表に載るサーバーだけを
# 一覧上の対象外にし、使用禁止は維持する（Issue #1157）。T3 本体のサーバーと表に無い
# サーバーは対象外にしない。いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check t3_mcp_exception_review_pr .agents/skills/review-pr/SKILL.md \
  'T3 設定で有効化した MCP サーバーの扱い' \
  '一覧に見えることだけでは設定の不備にしないが、レビューでは使わない' \
  '`mcp__<server>__` の接頭辞と完全一致するかで照合する' \
  'Devin CLI の汎用 MCP ツールでは、`mcp_list_tools`・`mcp_list_servers` の結果に出るサーバー名を同じ表と照合する' \
  'T3 本体の MCP サーバー（`t3-code`・`t3-code-direct`）由来のツールは、この例外に含めない'
check t3_mcp_exception_dev_env docs/dev-environment.md \
  '## T3 設定で有効化した MCP サーバーの扱い' \
  '| `checklane` |' \
  '対象サーバー名の正本' \
  '`mcp__<server>__<tool>`' \
  '`mcp__<server>__` の接頭辞と完全一致するかで照合する' \
  'レビューでそのツールを使うことは禁止'
check_section t3_mcp_exception_codex_section docs/dev-environment.md '## レビュー担当の Codex（codex_review）' \
  'fail-closed チェックで一覧に見えることだけでは設定の不備にしないのは、「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーだけである' \
  'T3 設定で有効化した MCP サーバー由来の `mcp__<server>__<tool>` は、「T3 設定で有効化した MCP サーバーの扱い」の表とサーバー名が一致するものだけ一覧に残ってよいが、確認でもレビューでも呼び出さない'
check_section t3_mcp_exception_claude_section docs/dev-environment.md '## レビュー担当の Claude（claude_review）' \
  'T3 設定で有効化した MCP サーバー由来の `mcp__<server>__<tool>` は、「T3 設定で有効化した MCP サーバーの扱い」の表とサーバー名が一致するものだけ一覧に残ってよいが、確認でもレビューでも呼び出さない' \
  '表に無いサーバーのツールは無いこと'
check_section t3_mcp_exception_devin_section docs/dev-environment.md '## レビュー担当の Devin CLI（devin_review）' \
  '接続している MCP サーバーが `t3-code` と「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーだけである' \
  '期待する状態ではサーバーは `t3-code` と「T3 設定で有効化した MCP サーバーの扱い」の表に載るサーバーだけ'
check t3_mcp_exception_devin_deny_basis_review_pr .agents/skills/review-pr/SKILL.md \
  '1 サーバーの実測で全サーバーに効く根拠が `docs/dev-environment.md` の「MCP ツール呼び出し拒否の根拠」にあり' \
  '次の 4 つがそろっていることを根拠に (2)・(3) が満たされているとみなす' \
  '「確認手順の結果」で `汎用 MCP ツールの呼び出し拒否` の記録が運用する CLI 版と同じ版を明示していること' \
  '「MCP ツール呼び出し拒否の根拠」で同じ版の権限文書と Deny 記録が結び付けられていること'
check t3_mcp_exception_devin_deny_basis_dev_env docs/dev-environment.md \
  '### MCP ツール呼び出し拒否の根拠' \
  '運用する `devin_review` の Devin CLI と同じ版でそろえる' \
  '「確認手順の結果」で `汎用 MCP ツールの呼び出し拒否` の記録が運用する CLI 版と同じ版を明示していること' \
  '「MCP ツール呼び出し拒否の根拠」で同じ版の権限文書と Deny 記録が結び付けられていること' \
  '`devin_20261213-163332_1473622.log`' \
  'ログの 86 行目の `Created new session: neat-xylophone`' \
  '`devin_review` の測定セッションに結び付く' \
  'ログの 4 行目は `version=3000.17.16 commit=fd34b432f577`' \
  '11 行目は `ACP server PID: 1473622`' \
  '127 行目は `Permission decision for tool mcp__t3-code__orchestrator_capabilities: auto-decided Some(Deny) by cog`' \
  '実測で確認した運用版と同じ Devin CLI 3000.17.16 に同梱の権限文書' \
  '`mcp_call_tool` の拒否確認は、表に載るサーバーごとではなく 1 つの MCP サーバーで行う' \
  '権限判定の入力は汎用ツール名 `mcp_call_tool` ではなく解決後の `mcp__<server>__<tool>`' \
  '`reference/permissions.mdx` の `MCP Tool Permissions`' \
  '`mcp__*` を `All MCP tools everywhere`（すべての MCP ツール）に当たる規則と定義する' \
  '再確認でも表に載るサーバーのツールは使わず、`t3-code` の read-only なツールで測る' \
  '1 サーバーの実測で全サーバーに効く根拠は、判定入力が解決後の MCP ツール名であることと、`mcp__*` がサーバー名を限定しないことの 2 つである' \
  '権限文書または Deny 記録の Devin CLI 版が運用版と一致しない記録' \
  '運用版の確認、同じ版の権限文書の定義、同じ版の権限ログの形を確かめ直す' \
  'この根拠を main の版のこの節で確認できない状態では、`devin_review` を通常のレビューに使わない' \
  '拒否の根拠は、運用する Devin CLI と同じ版の権限文書と、同じ版の Deny 記録で確認できていること'
check t3_mcp_exception_summaries .agents/skills/coordinate-review/SKILL.md \
  '表に載るサーバー由来のツールは、一覧に見えることだけでは設定の不備にせず、レビューでは使わない'
check t3_mcp_exception_summaries_command_team .agents/skills/coordinate-review/SKILL.md \
  '表に載るサーバー由来のツールは、一覧に見えることだけでは設定の不備にせず、レビューでは使わない'

# 投稿後の設定不備は [review-invalid] の記録として PR に残し、実装担当の再開手順と
# 指揮役の承認判定の両方で照合する（Issue #581 r2）。記録として数えるのは pelway-dev[bot] 作のコメントだけで、
# 記録するレビューは本文の Reviewer: agent= の行で失敗した担当のもの（と担当を見分けられないもの）を id ごとに選ぶ。
# 未解消の記録が 1 件でもあるあいだは、その PR のどの Approve も数えない（Issue #581 r3。正本は command-team「hatai のレビューの扱い」で、
# runbook はそこを参照する）。
# いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check fail_closed_record_implement_exceptions .agents/skills/implement-issue/review-exceptions.md \
  '[review-invalid] head: <SHA> review:' \
  'pullrequestreview-<id> to: <担当>' \
  '投稿後の `設定の不備:` の記録' \
  'REST の `user.login` が `pelway-dev[bot]` のコメントだけ' \
  'run: ($last | capture(" run=(?<id>[0-9]+)$").id // null)' \
  '未解消の記録が PR に 1 件でもあるあいだは、その PR のどのレビューも'
check fail_closed_record_implement_pointer .agents/skills/implement-issue/SKILL.md \
  '.agents/skills/implement-issue/review-exceptions.md'
check fail_closed_record_command_team .agents/skills/command-team/SKILL.md \
  '[review-invalid]' \
  '`pelway-dev[bot]` だけ' \
  'その PR のどの Approve も有効な Approve に数えない'
check fail_closed_record_runbook docs/agents/grokbot-runbook.md \
  '[review-invalid]' \
  '`pelway-dev[bot]` のコメントだけ' \
  '記録のある PR の Approve の数え方と、記録の解消まで止める作業（その Issue の作業の再開・Ready to merge・キュー投入）は、skill `command-team` の「hatai のレビューの扱い」の「有効な Approve」が正本'

# 担当は本文の末尾行だけで見分け、対象のレビューは委託の時刻で絞る。投稿を特定できないときも
# review: unknown の記録を残し、PR に needs-human を付ける。解消は hatai の手での dismiss で確かめ、
# 解消の後の再レビューは解消より後の委託記録の後のレビューだけを数える。Guard (b) は DISMISSED を数えない。
# 結果の確定前の投稿はキュー投入の承認に使わず、記録を見つけた PR が投入済みなら hatai に報告する（Issue #581 r5）。
# いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check fail_closed_r5_implement .agents/skills/coordinate-review/SKILL.md \
  'レビューの担当は本文の最後の空でない行（末尾行'
check fail_closed_r5_implement_exceptions .agents/skills/implement-issue/review-exceptions.md \
  '.submitted_at >= "<T0>"' \
  '投稿前と確認' \
  '`review: unknown` の記録を 1 つ残す' \
  'scripts/agent-gh dev pr edit <M> --add-label needs-human' \
  'by_push: (.dismissed_review.dismissal_commit_id != null)' \
  'すべての記録の解消の時刻より後に残した委託記録'
check fail_closed_r5_command_team .agents/skills/coordinate-review/SKILL.md \
  'その SHA に向いた `DISMISSED` でないレビュー'
check fail_closed_r5_merge_command_team .agents/skills/command-team/SKILL.md \
  'その Approve を投稿したレビューの委託の結果が確定している' \
  '指揮役は、報告の ID ごとに、その head に向けた委託記録' \
  'その実行の投稿の `id`・`state`・`commit_id` を GitHub で確かめる' \
  'どの実行にも結び付かない投稿（末尾行に `run=` が無いものを含む）' \
  'hatai の dismiss を待つ' \
  'キュー投入の承認に使わない'
check fail_closed_r5_runbook docs/agents/grokbot-runbook.md \
  '投入前の条件に PR に `needs-human` が無いことが含まれる' \
  '記録を見つけた PR がキューに投入済みなら、hatai に報告する（取り消しの方法は未決）' \
  'その定義をそのまま当てて判定する'

# 委託記録は起動の前に残し、そのコメント ID を割り当ての行の run= に書いて、投稿の末尾行の run= で実行に結び付ける。
# 対応を確かめられない失敗は review: unknown に進み、unknown と dismiss で確かめられない記録は hatai の解消コメントでだけ解消する。
# マージと終わりの報告は、現在の head の投稿のすべてが報告を受けた実行の投稿であることで結果の確定を確かめる（Issue #581 r6）。
# いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check fail_closed_r6_implement .agents/skills/coordinate-review/SKILL.md \
  '`delegate_task` を呼ぶ前に、対象 PR に委託記録コメントを残す' \
  'security=yes run=<委託記録のコメント ID>' \
  '実行の投稿: 委託記録 `<ID>` の実行の投稿とは'
check fail_closed_r6_final_report_implement .agents/skills/implement-issue/SKILL.md \
  'review: <ラウンド数> → approve（run <ID>[, <ID>...]）'
check fail_closed_r6_implement_exceptions .agents/skills/implement-issue/review-exceptions.md \
  '`<T0>` を同じ担当の別の委託記録や推測で補わず' \
  '[review-invalid-resolved] <記録のコメントの URL>' \
  '解消コメントで解消した記録では、記録の `head:` によらず現在の head とする'
check fail_closed_r6_review_pr .agents/skills/coordinate-review/SKILL.md \
  '割り当ての行の末尾の `run=<ID>`（委託記録のコメント ID）も、そのまま写す' \
  'last == "<Reviewer 行>"'
check fail_closed_r6_command_team .agents/skills/command-team/SKILL.md \
  '結果の報告を受けた実行の投稿' \
  '`[review-invalid-resolved]`'
check fail_closed_r6_runbook docs/agents/grokbot-runbook.md \
  '確かめられたあと、対象 PR に委託記録' \
  '最新のレビューでは照合しない'

# 失敗した実行の投稿は末尾行の run= で選び、判別できない投稿は review: unknown に進める。解消コメントは
# 記録より後に作られ編集されていないものだけを数える。結び付かない投稿（run= の無い従来の書式を含む）は
# hatai の dismiss を待って再委託する。結果の確定は、委託の時点で決まる必要な実行のすべての報告と投稿で
# 確かめ、指揮役のレビュースレッドの結果は run <ID>: <verdict> を添えて実装スレッドに渡す（Issue #581 r7）。
# いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check fail_closed_r7_implement .agents/skills/coordinate-review/SKILL.md \
  '必要な実行: ある head のレビューに要る実行の集合は、委託の時点で決まる' \
  '投稿の無い記録は飛ばす'
check fail_closed_r7_implement_exceptions .agents/skills/implement-issue/review-exceptions.md \
  '担当と時刻だけでは分けない' \
  '対応を判別できないもの' \
  '`created_at` と `updated_at` が同じ（投稿の後に編集されていない' \
  '`created_at` が対象の記録の `created_at` より後' \
  '## 結び付かない投稿の取り消し'
# 巡回から定型の指示を受けたときの節は skill implement-issue の詳細文書にある。
check fail_closed_r7_implement_details docs/agents/implement-issue-details.md \
  '`run <ID>: <approve|request-changes>` の行が添えてあれば'
check fail_closed_r7_command_team .agents/skills/coordinate-review/SKILL.md \
  '(b) は、末尾行に ` run=<ID>` の無い投稿'
check fail_closed_r7_result_confirmation_command_team .agents/skills/command-team/SKILL.md \
  '現在の head の結果がそろっていない（skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」）か、報告の無い実行の投稿'
check fail_closed_r7_runbook docs/agents/grokbot-runbook.md \
  '最初の `approve` で次に進まず残りの報告を待つ' \
  'run 7140000001: approve' \
  '上の 6 の In review の判定では、その PR の最新の委託記録コメントだけを証跡とする'


# QA の委託記録と担当・モードの実測表（Issue #1098）。形と実測の存在確認で、正規の担当は未決。
check qa_delegation_record docs/agents/qa-checklist.md \
  '[qa-request] head: <40 桁の SHA> to: <担当>' \
  'QA を行う主体は、開発リードが立てて委託する QA 委託スレッドである。指揮役は QA を立てない' \
  '委託する理由・担当（インスタンス・モデル・effort・`runtimeMode`）・根拠・確認項目' \
  '正規の担当とモード' \
  '未決（この Issue の未決事項）'

# GitHub を変更できるツールは名前・提供元を問わず設定の不備として止まる。失敗した実行の帰属の確認では
# DISMISSED の投稿も同じ条件で照合し、submitted_at を出力に含める。巡回は PR 全体の承認と担当ごとの
# 起動・報告の状態を別々に確かめ、起動中の実行も確定した結果も無い担当のレビューを立てる（Issue #581 r8）。
# いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check fail_closed_r8_review_pr .agents/skills/review-pr/SKILL.md \
  '名前・提供元を問わず' \
  '許可されたレビュー投稿経路以外に GitHub を変更できる' \
  '判断できないツールは変更できるものとして扱う'
check fail_closed_r8_implement_exceptions .agents/skills/implement-issue/review-exceptions.md \
  '{id, state, commit_id, submitted_at, run: ($last' \
  'この帰属の確認に限り、`<X>` の実行の投稿は状態が `DISMISSED` の投稿も同じ条件で照合して数える' \
  '承認の採用（`.agents/skills/implement-issue/SKILL.md` の手順 9・10 と skill `command-team`）では `DISMISSED` を数えない'
check fail_closed_r8_implement_details docs/agents/implement-issue-details.md \
  '起動中の実行も確定した結果も無い担当がある'
check same_head_rebuttal_resume docs/agents/implement-issue-details.md \
  '必須チェックが通り、反論だけで直すものが無い round の再委託の準備が済み' \
  '準備の後にその担当への同じ head の委託記録もその担当の新しい round のレビューの投稿も無い担当がある' \
  'その担当にだけ同じ head のレビューを再委託する' \
  '準備の後に委託記録があり実行が動いている担当には委託し直さない' \
  '`waiting-review` で完了の通知を待つ' \
  '準備の時刻（implementer-record コメントと `[rebuttal]` コメントのうち後に投稿された方の `created_at`）より後の `submitted_at` のレビューだけを新しい round のレビューの投稿とし' \
  '準備の時刻より前のレビューは前の round の結果として分ける' \
  '準備の後の委託記録は、準備の時刻より後の `created_at` の `[review-request] head: <現在の head> to: <担当>` のコメントだけである' \
  '現在の head を `対象 head:` とする implementer-record コメントがあり' \
  '2 行目の `head:` が現在の head と同じものがあるときだけである'
check fail_closed_r8_runbook docs/agents/grokbot-runbook.md \
  'PR 全体の有効な Approve の有無と、担当ごとの起動・報告の状態を、別々に確かめる' \
  '起動中の実行も確定した結果も無い担当があれば（同じ head に別の担当の有効な Approve があっても）'

# 「実行の投稿」の正本は skill coordinate-review「委託記録と実行の対応付け」。ほかの節は条件を言い直さず、
# 正本の節を示す参照にする（Issue #923）。いずれも文言の存在確認で、意味はレビューで引用を読んで判定する。
check execution_post_ref_command_team .agents/skills/command-team/SKILL.md \
  '委託記録の `to:` が codex の実行の投稿（skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の投稿」）' \
  '結果の報告を受けた実行の投稿（skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の投稿」。実行ごとにちょうど 1 件）'
check execution_post_ref_implement_exceptions .agents/skills/implement-issue/review-exceptions.md \
  '失敗した実行の投稿: `<ID>` の実行の投稿（`.agents/skills/coordinate-review/SKILL.md` の「委託記録と実行の対応付け」の「実行の投稿」）' \
  'その投稿が `<X>` の実行の投稿（`.agents/skills/coordinate-review/SKILL.md` の「委託記録と実行の対応付け」の「実行の投稿」'
check execution_post_ref_runbook docs/agents/grokbot-runbook.md \
  '失敗した実行の投稿（`.agents/skills/implement-issue/review-exceptions.md` の「投稿後の `設定の不備:` の記録（無効記録）」の「失敗した実行の投稿」）' \
  '委託記録として数える条件は skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の投稿」の最後の文'

# 「有効な Approve」の正本は skill command-team「hatai のレビューの扱い」。ほかの節は条件を言い直さず、
# 正本の節を示す参照にする（Issue #922。AGENTS.md の hard rule の本文は対象外）。いずれも文言の存在確認で、
# 意味はレビューで引用を読んで判定する。
check valid_approve_ref_implement .agents/skills/coordinate-review/SKILL.md \
  '投稿済みのレビューの数え方は skill `command-team` の「hatai のレビューの扱い」の「有効な Approve」が正本' \
  'approve は、その投稿が skill `command-team` の「hatai のレビューの扱い」の有効な Approve に当たり'
check valid_approve_ref_implement_details docs/agents/implement-issue-details.md \
  '有効な Approve そのものの正本は skill `command-team` の「hatai のレビューの扱い」で、手順 9 はそれに結果の確定を加える'
check valid_approve_ref_runbook docs/agents/grokbot-runbook.md \
  '再レビュー（要る条件は skill `command-team` の「hatai のレビューの扱い」）' \
  '投稿済みのレビューの数え方は skill `command-team` の「hatai のレビューの扱い」の「有効な Approve」が正本'
check valid_approve_ref_spec docs/superpowers/specs/agent-team.md \
  '投稿済みのレビューの数え方は skill `command-team` の「hatai のレビューの扱い」の「有効な Approve」が正本'

# 「実行の報告」の正本は skill coordinate-review「委託記録と実行の対応付け」。共通節は実行の特定と
# 投稿との照合を持ち、役割ごとの受け取り経路は役割側を指す。指揮役が直接立てたスレッドの判定と、
# 実装スレッドの state: done の review: 行を結果の確定に使えることを固定する。
check report_execution_canonical .agents/skills/coordinate-review/SKILL.md \
  '実行の報告: 実行の `approve` か `request-changes` の報告は' \
  '受け手の役割スキルが定める経路で、その実行を一意に特定できるものだけを数える' \
  '報告元のスレッド・委託の子を起動時の割り当てと照合して得た委託記録 ID' \
  '1 つの報告に複数の実行の ID があるときは、ID ごとに分けて照合する' \
  '投稿の状態（`APPROVED` か `CHANGES_REQUESTED`）が報告の判定と一致するときだけ' \
  '指揮役が直接立てたレビュースレッドから受ける報告は `docs/agents/grokbot-runbook.md` の「報告行の扱い」' \
  '実装スレッドの `state: done` の `review:` の行と直接の `verdict:` の報告を結果の確定に使う照合は skill `command-team` の「マージ」' \
  '指揮役から実装スレッドへ渡す `run <ID>:` の行は `docs/agents/implement-issue-details.md` の「巡回から定型の指示を受けたとき」に従う'
check report_execution_ref_command_team .agents/skills/command-team/SKILL.md \
  '「実行の報告」の照合を通るものだけを数え' \
  '実装スレッドの終わりの報告（`state: done`）では `pr:` の行がその head を指し' \
  '指揮役が立てたレビュースレッドでは、その実行（スレッドを立てる前に残した委託記録の ID）から `verdict: approve` か `verdict: request-changes` の報告を受けていること'

# 「必要な実行」の正本は skill coordinate-review「委託記録と実行の対応付け」。ほかの節は必要な担当・必要な実行・
# 結果がそろう条件を言い直さず、正本の節を示す参照にする（Issue #924）。いずれも文言の存在確認で、
# 意味はレビューで引用を読んで判定する。
check required_execution_ref_command_team .agents/skills/command-team/SKILL.md \
  '必要な担当・必要な実行・結果がそろう条件の正本は skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」'
check required_execution_ref_implement .agents/skills/coordinate-review/SKILL.md \
  '現在の head の結果がまだそろっていなければ（「委託記録と実行の対応付け」の「必要な実行」）'
check required_execution_ref_final_report_implement .agents/skills/implement-issue/SKILL.md \
  '現在の head の必要な実行のすべて。定義は skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」'
check required_execution_ref_runbook docs/agents/grokbot-runbook.md \
  'その head の結果がそろう（skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」' \
  '結果がそろう条件は skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」' \
  '必要な実行の定義は skill `coordinate-review` の「委託記録と実行の対応付け」の「必要な実行」'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "review-delegation-docs: ok"
