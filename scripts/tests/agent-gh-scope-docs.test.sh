#!/usr/bin/env bash
# agent-gh の適用範囲と tier ごとの参加経路（Issue #1233）の文言を固定するテスト。
# 位置づけ: 文言が文書に存在することだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や整合性は評価しない（AGENTS.md「LLM judges」。意味の確認は PR 本文での引用と
# skill review-pr のレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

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

# hard rule と正本は、agent-gh を必須にする範囲を AI 開発チームの役割に限定し、
# 人間の共同開発者と外部 sandbox の正規経路を閉じない。
check agents_hard_rule AGENTS.md \
  'Agents acting in AI dev team roles' \
  'fleet role identities' \
  'human collaborators use their own GitHub accounts' \
  'External sandboxes or external agents may use their platform' \
  'their PRs are reviewed and QA-checked by the fleet bots only after the authorization conditions' \
  'exactly one linked Issue in hatai/Pelway with acceptance criteria exists' \
  're-verified against the latest approved main before QA assignment and before applying or reapplying `automerge`' \
  'Silent fallback to a personal token remains forbidden'
check agent_team_constraint docs/superpowers/specs/agent-team.md \
  'AI 開発チームの役割として動くエージェント' \
  '人間の共同開発者は自分の GitHub アカウントで開発する' \
  '外部サンドボックス／外部エージェントはプラットフォーム自身の GitHub 連携で入ってよい' \
  'hatai/Pelway の受け入れ条件のある関連 Issue がちょうど 1 つあることを確かめ' \
  'QA の委託と `automerge` の付与・付け直しの前に同じ条件を最新の承認済み main で確かめ直したときだけ' \
  '個人トークンへの黙ったフォールバック禁止'

# invariants は agent-gh の行を範囲付きにし、#522 の原則を独立した不変条件として残す。
check invariants_scope docs/agents/invariants.md \
  'AI 開発チームの役割として動くエージェントの GitHub への操作は `scripts/agent-gh <dev\|review\|qa>` を通し' \
  'エージェントが人間の名義で無自覚に操作しない' \
  '環境の身分を明示して使う経路とは区別する' \
  'agent-gh.test.sh:dev_mints_token`・`review_mints_token`・`dev_git_identity`・`qa_comment_posts'
check invariants_external_pr_safety docs/agents/invariants.md \
  '`[external_participants]` に名義を足す、または所属一覧を変える決定の内容は、対象 PR のコメントで本文先頭の marker を持つ hatai 作・未編集のものに限り' \
  'login を削るだけで残る login の所属も変えない取消しは追加の決定を要しない' \
  '追加・置換ではその login を main で最後に取り消した時点より後の対象 PR のコメントに限り、時点を確かめられなければ根拠にしない' \
  '現行の external-pr-scope に一致し、違っていれば判定を取り直す' \
  '人間の再開判断が無ければ立てない'

# dev-environment は 3 tier の参加方法と、提供済みの env プロバイダおよび preflight の正本の参照を示す。
check dev_environment_tiers docs/dev-environment.md \
  '## GitHub へのアクセスの tier' \
  '| fleet（専用フリート） | fnox 設定と age 鍵で GitHub App のインストールトークンを作る' \
  '| sandbox（外部サンドボックス） | プラットフォーム自身の GitHub 連携を使う。AI 開発チームの role として `scripts/agent-gh` を使う場合は env プロバイダの注入トークンを使う' \
  '| collaborator（人間の共同開発者） | 自分の GitHub アカウントで `gh` を使う' \
  '`isCrossRepository` が `false` と明示されていること' \
  'main の承認済みの版の `agent-team.toml` の `[external_participants]`' \
  '`headRefName` が `agent/` で始まらないこと' \
  'hatai/Pelway の受け入れ条件のある関連 Issue がちょうど 1 つあること' \
  'QA の委託と `automerge` の付与・付け直しの前に、同じ条件を最新の承認済み main と GitHub の実状態で確かめ直す' \
  'GitHub の検証済み署名付きコミットを全ブランチで必須にする ruleset' \
  'fleet 外の作成者の push には `agent-gh` の pre-push の門（verify の印・pr-size・コミット名義）が効かず、CI の必須チェックと GitHub 側のブランチ保護・必須レビューだけが安全網である' \
  '`automerge` の前に hatai の承認を求めるかは hatai が決める' \
  '書き込み権限を持つ作成者本人が自分でマージしたり `automerge` などのラベルを操作したりすることは止めない' \
  'GitHub 側で強制する方法' \
  'fleet のレビュー・QA・承認ゲートを通らずに main へ入れうる' \
  'この残るリスクを hatai が受け入れるか' \
  '後者の注入トークンは Issue #1231 の env プロバイダで提供済み' \
  'preflight の項目名はこの文書の「環境契約と preflight（env-check）」が正本である'

check external_participants_list agent-team.toml \
  '[external_participants]' \
  '同じ login を両方の一覧に入れない' \
  'collaborators = []' \
  'platform_identities = []' \
  'main の承認済みの版を読む' \
  '決定として数えるのは、対象 PR にある、本文先頭が' \
  '対象 Issue のコメントやほかの PR のコメントは使わない' \
  '`<!-- external-participants-add login=<login> list=<collaborators|platform_identities> -->` の形で' \
  '未編集（`created_at` と `updated_at` が同じ）のコメントだけである' \
  'または base と head で所属する一覧が変わる login ごとに、そのコメントのうち次の時点条件に合うものがちょうど 1 件要る' \
  'その login の head 側の所属一覧は、そのコメントの list とちょうど一致する' \
  '対象 Issue に現在 `ready-for-agent` のラベルがあることを確かめる' \
  '対象 Issue に `ready-for-agent` が無い' \
  'ラベルは hatai がその Issue を受け入れた証拠にとどめ' \
  'login を削るだけで、新しい login を足さず残る login の所属一覧も変えない変更は、認可を狭める取り消し' \
  'その login を main で最後に取り消した時点より後に作られたものだけとする。調べるのは PR の base ではなく現在の main の履歴である' \
  'first-parent 履歴を新しい順にたどり、各コミットとその first parent のこのファイルを比べ' \
  'どちらにも含まれない状態へ変わった最初のコミットを最新の取り消しとする' \
  'GitHub 上で結び付く merged PR がちょうど 1 件あり' \
  '`created_at` が取り消し時点より後のものだけを数え、取り消し時点より前のものと取り消し時点と同時刻のものは数えない。取り消しを PR と `merged_at` に結び付けられないとき' \
  '指揮役とレビュー担当は、コメントの作成者と未編集であること' \
  'GitHub 側で強制する方法' \
  'fleet のレビュー・QA・承認ゲートを通らない残るリスク' \
  'この残るリスクを hatai が受け入れるか'

# fleet 外の作成者の PR の運用は、実装担当の引き継ぎではなく指揮役経由のレビュー・QA とする。
check external_pr_flow .agents/skills/command-team/SKILL.md \
  '認可条件を通った fleet 外の作成者（人間の共同開発者・外部 sandbox のエージェント）の PR は、指揮役がレビュースレッドに回す' \
  '条件を外れた fleet 外の PR はレビューにも QA にも回さず人間に確かめる' \
  'QA の委託前と `automerge` の付与・付け直しの前には認可条件を最新の承認済み main で確かめ直す' \
  '指揮役自身の PR または認可条件を通った fleet 外の作成者の PR: レビュー担当を割り当てる' \
  'fleet 外の作成者の PR では、`automerge` の前に hatai の承認を要するかの hatai の決定を確認できること' \
  'main の承認済みの版の `docs/agents/decisions.md` に ID `external-pr-automerge-approval`' \
  '本文先頭が `<!-- external-pr-automerge-approval required=yes -->` または `<!-- external-pr-automerge-approval required=no -->`' \
  '`commit_id` が現在の head の `hatai` の `APPROVED` レビュー' \
  '初回の付与と付け直しの直前に、`docs/agents/command-team-details.md` の「fleet 外の作成者の PR」の 6 のとおり認可条件を確かめ直していること' \
  'レビューと QA は fleet の bot 名義（`pelway-review`・`pelway-qa`）が担う' \
  '書き込み権限を持つ作成者本人が自分でマージしたり `automerge` などのラベルを操作したりすることは止めない' \
  '`agent-team.toml` の `[external_participants]` を変える PR では、名義の追加の根拠を' \
  'login ごとに、対象 PR `<M>` のコメントで' \
  '対象 Issue `<N>` のコメントやほかの PR のコメントは使わない' \
  '`<!-- external-participants-add login=<その login> list=<collaborators|platform_identities> -->` の形で' \
  'または base と head で所属する一覧が変わる login ごとに' \
  'その login の head 側の所属一覧が、そのコメントの list とちょうど一致することを確かめる' \
  '対象 Issue に現在 `ready-for-agent` のラベルがあることを確かめる' \
  '対象 Issue に `ready-for-agent` が無い' \
  'ラベルは hatai がその Issue を受け入れた証拠にとどめ' \
  'login を削るだけで、新しい login を足さず残る login の所属一覧も変えない変更は、認可を狭める取り消し' \
  'そのうち時点条件に合うものがちょうど 1 件あることを確かめる' \
  'その login を main で最後に取り消した時点より後に作られたものだけを数え、時点を確かめられないときは根拠を確かめられないとする'
check review_pr_external_participants .agents/skills/review-pr/SKILL.md \
  'login ごとに、対象 PR `<N>` のコメントで' \
  '対象 Issue `<Issue 番号>` のコメントやほかの PR のコメントは使わない' \
  'fleet 外の作成者の PR とは `author.login` が `app/pelway-dev` でなく、依存更新 bot（`dependabot[bot]`・`app/dependabot`・`renovate[bot]`・`app/renovate`）でもないものである' \
  '依存更新 bot の PR は fleet 外の作成者の PR ではなく、通常の PR として扱う' \
  'fleet 外の作成者の PR では、`closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` の Issue がちょうど 1 件あり' \
  '認可・レビュー・QA は同じ対象 Issue の受け入れ条件を使う' \
  'fleet 外の作成者の PR で、hatai/Pelway の候補が 0 件・2 件以上' \
  'external-pr-scope の現行記録を確かめる' \
  'repos/hatai/Pelway/issues/<N>/comments --jq' \
  '`error: external-pr-scope invalid`' \
  '`Scope:` の行は fleet 外の作成者の PR だけに書き' \
  '`agent-team.toml` の `[external_participants]` を変える PR では' \
  '`<!-- external-participants-add login=<その login> list=<collaborators|platform_identities> -->` の形で' \
  'または base と head で所属する一覧が変わる login ごとに' \
  'その login の head 側の所属一覧が、そのコメントの list とちょうど一致することを確かめる' \
  '対象 Issue に現在 `ready-for-agent` のラベルがあることを確かめる' \
  '対象 Issue に `ready-for-agent` が無い' \
  'ラベルは hatai がその Issue を受け入れた証拠にとどめ' \
  'login を削るだけで、新しい login を足さず残る login の所属一覧も変えない変更は、認可を狭める取り消し' \
  'そのうち時点条件に合うものがちょうど 1 件あることを確かめる' \
  'その login を main で最後に取り消した時点より後に作られたものだけを数え、時点を確かめられないときは根拠を確かめられないとする'
check qa_external_issue_selection docs/agents/qa-checklist.md \
  'fleet 外の作成者の PR では、`closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` の Issue がちょうど 1 件ある' \
  '認可・レビュー・QA は同じ対象 Issue の受け入れ条件を使う' \
  'fleet 外の作成者の PR で、hatai/Pelway の候補が 0 件・2 件以上' \
  'external-pr-scope の現行記録が有効であることを確かめる' \
  '`external-pr-scope invalid` を報告する' \
  '依存更新 bot（`dependabot[bot]`・`app/dependabot`・`renovate[bot]`・`app/renovate`）でもないものである' \
  '依存更新 bot の PR は fleet 外の作成者の PR ではなく、通常の PR として扱う' \
  'external-pr-scope が無効なために受け入れ条件を現 head に結び付けられないときは不合格ではなく判定不能' \
  '`Scope: external-pr issue=<N> record=<コメント ID>` の行があり' \
  '他リポジトリの Issue の番号を `hatai/Pelway` の同じ番号の Issue と読み替えない'
check dev_environment_external_pr docs/dev-environment.md \
  '条件を満たした fleet 外の作成者の PR は、指揮役が立てるレビュースレッドで扱う'
check notify_payloads_scope docs/agents/notify-payloads.md \
  'fleet 外の作成者の PR・外部投入）の報告だけ' \
  '作成者が `app/pelway-dev` であることを確かめる' \
  'fleet 外の作成者の PR のレビュー報告だけは、作成者が fleet 外のままでもよい'
check issue_tracker_scope docs/agents/issue-tracker.md \
  'Agents acting in AI dev team roles must execute those operations through `scripts/agent-gh` under the matching fleet role' \
  'Human collaborators use their own GitHub accounts, and external sandboxes use their platform'
check external_pr_details docs/agents/command-team-details.md \
  '## fleet 外の作成者の PR' \
  '`isCrossRepository` が `false` と明示されている' \
  '`[external_participants]` の `collaborators` か `platform_identities`' \
  '`headRefName` が `agent/` で始まらない' \
  '`agent/` で始まるブランチの fleet 外 PR は名義の食い違いとして扱い' \
  '`closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` の Issue がちょうど 1 件ある' \
  '認可・レビュー・QA は同じ対象 Issue の受け入れ条件を使う' \
  '`synchronize` の通知から再レビューへ進む' \
  '通知の `head_sha` が PR の現在の head と同じこと' \
  'fleet 外の候補 PR の変化キーに head の SHA を含めて出力する' \
  '作成者が依存更新 bot（`dependabot[bot]`・`app/dependabot`・`renovate[bot]`・`app/renovate`）なら' \
  'Dependabot または Renovate が立てた依存更新の PR は、fleet 外の作成者の PR ではなく、通常の PR として扱う' \
  '`scripts/agent-gh dev git log --format=%H --no-merges <RHEAD>..<HEAD> ^origin/main`' \
  '現在の head に向けた委託も未完了のレビュースレッドも無いことを確かめてから' \
  '前の head の完了済みのレビュースレッドは新規起動を止めない' \
  '後退や別系統への書き換えでは差分が 0 件に見えることがあるため' \
  'レビューにも QA にも回さず、runbook の 7 のエスカレーションにする' \
  '`automerge` の前に hatai の承認を求めるかは hatai が決める' \
  'ラウンドは `pelway-review[bot]` の有効なレビュー投稿' \
  '同じ head の複数のレビューは 1 ラウンドにまとめ' \
  'コンフリクトの解消を含まない main の取り込みだけで head が変わってもラウンドを増やさない' \
  'QA の委託の直前と、`automerge` の初回の付与・付け直しの直前に、1 の条件を最新の承認済み main と GitHub の実状態でもう一度確かめる' \
  '指揮役と実装担当はブランチを引き継がず' \
  'レビュー委託記録は fleet の運用記録として `pelway-dev` 名義で PR に残す' \
  '### 対象 Issue と受け入れ条件の版の記録（external-pr-scope）' \
  '<!-- external-pr-scope head=<SHA> issue=<N> -->' \
  '同じ水準の見出しでは `受け入れ条件` で始まる見出し（例: `## 受け入れ条件への追記`）が続く限りその節も含め' \
  'marker では `head`・`issue` の順に半角空白 1 つで並べ、ほかの属性を置かない' \
  '現行記録は、その条件に合うコメントのうちコメント ID が最大の 1 件とする' \
  '判定に書かれた `record` が現行記録のコメント ID と一致し' \
  '### レビューを立てる前の人間の判断待ちの確認' \
  'PR `<M>` と対象 Issue `<N>` に `needs-human` が付いていないこと' \
  '解消済みと記録されていない人間の判断待ちが無いこと' \
  '人間の判断待ちは、対象の `needs-human` が外れるか、後の巡回記録に解消と書かれた時点で解消済みとする' \
  '書き込み権限を持つ作成者本人が自分でマージしたり `automerge` などのラベルを操作したりすることは止めない'
check runbook_external_pr_finish docs/agents/grokbot-runbook.md \
  '指揮役自身の PR または fleet 外の作成者の PR なら「マージ」へ' \
  '指揮役がレビューを割り当てるのは、指揮役自身の PR・認可条件を通った fleet 外の作成者の PR・外部投入の分だけ' \
  'fleet 外の作成者の PR では、QA に頼む直前に `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」の 6 の再確認を行い' \
  '| PR が作られた・Draft が解除された（`pull_request` `opened`・`ready_for_review`） | `immediate` |' \
  '| verify が成功、レビューが Approve | `digest` | fleet 外の作成者の PR で Approve 済み・Draft でないものは' \
  '指揮役は Draft を解除せず、PR が Draft のときは作成者の Ready for review を待つ' \
  'Draft でなければ通知を待たず' \
  '通知の `head_sha` が Approve の対象と同じ現在の head であることを確かめる' \
  '「マージの条件」の QA 待ちの判定を現在の head で行う' \
  '必須チェックを確かめ直してから同じ判定をやり直す' \
  '「マージの条件」の QA 待ちの判定は現在の head で行う' \
  '`synchronize` の通知では再レビューの判定に進む' \
  '新しくレビューを立てる前に人間の判断待ちの確認を通す' \
  '「レビューを立てる前の人間の判断待ちの確認」を確かめ' \
  'fleet 外の作成者（依存更新 bot を除く）で本体リポジトリかつ hatai/Pelway の関連 Issue がちょうど 1 件の PR の変化' \
  '正しい記録が無ければ新しく残してから新しいレビュースレッドを 1 回だけ立て直す' \
  '現在の head と同じ SHA の QA 合格コメントが出てから skill `command-team` の「マージ」に進む'

# 各 skill は、素の gh を使わない決まりが fleet の役割に対するもので、
# 人間や外部 sandbox の明示的な名義の利用を禁止する意味ではないと読める。
check implement_scope .agents/skills/implement-issue/SKILL.md \
  'この skill に従う実装担当（AI 開発チームの役割として動くエージェント）' \
  '個人トークンへの黙ったフォールバックを防ぐためのもので' \
  '人間の共同開発者が自分の名義で行う操作を制限しない'
check write_pr_scope .agents/skills/write-pull-request/SKILL.md \
  'AI 開発チームの役割として動くエージェントは' \
  '人間の共同開発者と外部 sandbox のエージェントは、自分たちの明示した GitHub 名義の経路を使う'
check investigate_scope .agents/skills/investigate-bug/SKILL.md \
  'この skill に従う調査担当（AI 開発チームの役割として動くエージェント）'
check security_review_scope .agents/skills/security-review/SKILL.md \
  'AI 開発チームの役割として動くエージェントの GitHub 操作' \
  '人間の共同開発者と外部 sandbox のエージェントが自分たちの明示した名義で使う経路は対象外'
check pr_watch_scope .agents/skills/pr-watch/SKILL.md \
  'この skill を AI 開発チームの役割として使うとき' \
  '黙ったフォールバックを許す意味ではない' \
  '`PR_DIGEST_GH` に指定して使う' \
  'fleet 外での待ち方まで fleet の bot 名義に縛らない'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "agent-gh-scope-docs: ok"
