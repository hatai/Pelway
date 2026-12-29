# マージ

skill `command-team` の「PR Steward」「マージ」「PR を分割するとき」で、レビューの済んだ PR を扱う・投入する・投入後を確かめるときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

マージの決まりの正本は `AGENTS.md`「Hard rules」の「Agent workflow」、マージキューの仕組みの正本は `docs/superpowers/specs/agent-team.md` の「マージキュー」、PR の作成者の手順の正本は skill `implement-issue` の `references/results.md` の「マージする」。この文書には、指揮役が行うことだけを書く。

## だれが投入するか

投入するのは PR の作成者か、作成者が任せたエージェントである。指揮役が投入するのは次の PR だけで、手順は PR の作成者と同じである。

- 指揮役が自分で作った PR
- 作成者が指揮役に任せた PR（実装スレッドの `state: waiting-conductor` を含む）
- 指揮役がレビューを頼んだ調査の報告の PR
- 作成者が依存更新の bot（Dependabot・Renovate）の PR。作成者としての対応（レビューを頼む、指摘を扱う、投入する）を指揮役が行う。更新の種類ごとの扱いは「ほかの PR 操作」が指す節に従う

投入の前に、今の head について次の 3 つを確かめる。変更したパス、レビューの回数、bot の Approve の有無は見ない。

1. 必須チェックが通っている。`skipping`・`pending`・行が無い・読めないは、通過とみなさない

   ```bash
   gh pr checks <M> --json name,bucket --jq '.[] | select(.name == "mise run verify" or .name == "pr-size")'
   ```

2. レビューの指摘の扱いが済んでいる（AGENTS.md の「Review findings」から「After the second pass」まで）。作成者から任された PR では、作成者が分類を決め、「この PR で直す」を直し、「別の Issue」をまとめたことを PR のコメントで確かめる。済んでいなければ、投入せずに作成者へ戻す
3. レビュー結果のコメントがある。確かめ方は skill `implement-issue` の `references/results.md` の「マージする」の 3 と同じ。無ければ、投入せずにレビューを頼むか、作成者へ戻す

投入は `gh pr comment <M> --body '/trunk merge'` で行う。結果を伴う操作なので、巡回記録に残す（`SKILL.md` の「決まり」）。

`agent-team.policy.toml` の `[external_participants]` か `[decision_makers]` に login を足す PR は、hatai の決定が要る変更である。決定の確かめ方は、同じファイルのその節のコメントと skill `review-pr` の `references/basis.md` に従う。確かめられなければ `needs-human` を付けて hatai に確かめる。

## PR Steward

指揮役は、作成者が進められなくなった PR を見つけて、マージまで進むように手配する。見張り（conductor-watch）の PR・CI の変化の通知と、巡回で見つける。

- 競合: `CONFLICTING` の PR には GitHub が `pull_request` の workflow を動かさず、チェックが 1 つも付かない。実装スレッドに、main を取り込んで衝突を解消するよう指示する。解消の手順は skill `implement-issue` の `references/results.md` の「衝突を解消する」
- CI の失敗: PR の変更による失敗、インフラの失敗、main の劣化に分ける。切り分けの基準は skill `pr-watch` の「失敗のトリアージ」。PR による失敗は作成者へ戻し、インフラの失敗だと確かめられたときだけ Actions を再実行する。マージキュー用の実行の失敗は再実行せず、次の「キューからの外れ」で扱う
- main の劣化: PR への修正の依頼や再実行を繰り返さず、runbook の `nightly` の行に従って main の修復を先に進める。何が壊れたかが未解明なら、「調査（入口B）」に回す。main の検査が通る状態に戻ったら、待たせていた PR を再開する
- キューからの外れ: 「だれが投入するか」に挙がらない PR では、指揮役は投入し直さない。実装スレッドに「続きをやり直す」を送り、作成者に `docs/superpowers/specs/agent-team.md` の「キューから外れたとき」の手順で判定と再投入をさせる。スレッドを再開できないときは、runbook の「既存の PR ブランチを引き継ぐ」で引き継ぐスレッドを立て、それもできなければ `needs-human` を付けて人に知らせる
- 投入の忘れ: 実装スレッドが `done` で終わっていないのに、必須チェックが通り、指摘の扱いも済んでいる PR には、「続きをやり直す」を送る。スレッドを再開できないときは、runbook の「既存の PR ブランチを引き継ぐ」で引き継ぐスレッドを立てる

ブランチの最新化はキューが検査用の merge branch で行うので、衝突の解消のほかでは `gh pr update-branch` で main を取り込まない。

## 投入したあと

- キューに入ったことは `trunk-io[bot]` のコメントで、マージされたことは `gh api repos/hatai/Pelway/pulls/<M> --jq .merged` が `true` になったことで確かめる。待ち方は skill `pr-watch` の「待ち方」（T3 のスレッドでは `watch_pull_request`）
- キューに入る前に断られたときは、理由を読んで直し、上の 3 つを確かめ直してから投入し直す
- キューから外れたときは、`docs/superpowers/specs/agent-team.md` の「キューから外れたとき」に従う。「だれが投入するか」に挙がる PR は指揮役がその手順で判定し、当たるときだけ 1 回だけ投入し直す。テストの失敗を含め、当たらないものは人の判断に回す。ほかの PR は「PR Steward」の「キューからの外れ」のとおり作成者に任せる
- 投入の後に push や Draft への戻しがあったときは、今の head で上の 3 つを確かめ直す
- Trunk そのものが動かないときの手作業のマージは hatai が行う
- マージされたら、Issue に残っている `agent:working` と割り当てラベル（`agent:devin`・`agent:claude`）を外し、人間に報告する
- ローカルの `main` は fast-forward だけで `origin/main` に合わせる: `git fetch origin main` の後、`main` で `git merge --ff-only origin/main` を行う。できないときは rebase も reset もせず、報告する

スレッドの報告と GitHub が食い違ったら GitHub を正とする（runbook の「報告行の扱い」）。

## 積んだ PR

分割で、前の PR（親 PR）のブランチを base にした PR の扱い。

- base が main でない PR では必須チェックが走らない（`.github/workflows/verify.yml` は base が main の PR だけで動く）。レビューも投入も、base が main になってから行う
- base は親 PR のマージの前には替えない。親 PR がマージされて head ブランチが消えると、GitHub が base を main に替える
- 親 PR がマージされたら、後の PR のスレッドに「続きをやり直す」を送る。作成者は main を取り込み、base が main であることを確かめてから push する

## ほかの PR 操作

- マージ以外の操作（base の変更、Draft の扱い、Issue のクローズ）は、先に「手当て・引き継ぎの前の確認」を通す
- Dependabot と Renovate の PR は、詳細文書の「Dependabot の PR の扱い」に従う
