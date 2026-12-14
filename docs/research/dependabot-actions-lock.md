# Dependabot と actions.lock の更新挙動の調査

Issue #847 の調査。Dependabot が GitHub Actions の更新 PR で `.github/workflows/actions.lock` をどこまで更新するかを、GitHub の公式文書と Dependabot の実装から整理する。Pelway で実際の Dependabot PR を観測した記録は見つかっていない（[docs/worklogs/issue-224.md](../worklogs/issue-224.md)）。

## 結論

| 論点 | 確認結果 | 根拠の強さ |
|---|---|---|
| onboard 済み workflow の action の version update | Dependabot が対応する lockfile entry を同じ PR で更新する。追加設定は要らない | 公式文書に明記されている [github-lock (2026/11), 「5. Keep the lockfile current」] [github-dependabot (2026/11), 「Updates for actions」] |
| lockfile entry の無い workflow | Dependabot は新たに onboard しない。workflow ファイルだけを更新し、lockfile は変えない | 公式文書に明記されている [github-lock (2026/11), 「5. Keep the lockfile current」] [github-enforce (2026/11), 「Dependabot version updates」] |
| onboard 済み workflow に新しく追加された action | Dependabot の再生成経路は新しい action の onboard を拒否する。ユーザー向け文書の明記は workflow 単位で、個別 action まで同じと明確に書かれているわけではない | 実装に明記されている [dependabot-core-cli-engine (2026/10), `cli_engine.rb` L58-L63] |
| reusable workflow の呼び出し（`jobs.<job_id>.uses`） | caller 側の `actions.lock` では固定されない。固定するには caller 側で full commit SHA を参照する | 公式文書に明記されている [github-concept (2026/11), 「Why lock workflow dependencies?」] |
| reusable workflow 内部の action | reusable workflow を定義しているリポジトリ側の lockfile でカバーされる | 公式文書に明記されている [github-concept (2026/11), 「How does the lockfile work?」] |

したがって、Dependabot が onboard 済み workflow の step-level の action を更新し、その PR に lockfile entry の更新が含まれている通常の場合、人間が `gh actions-lock` を実行し直す必要はない。必要なのは、新しい workflow や action を onboard するとき、Dependabot が step-level の action の lockfile を更新しなかったとき、lockfile と workflow のずれを直すときである。reusable workflow の呼び出しだけを更新する PR では、caller 側に対応する lockfile entry が無いため、更新が無いこと自体は異常ではない。

## 前提と読み方

onboard は workflow 単位で見る。lockfile の `workflows` セクションは onboard 済み workflow ごとの依存を記録し、`dependencies` セクションは参照が解決された commit を記録する [github-concept (2026/11), 「What does the lockfile record?」]。

この文書では「公式文書に明記されていること」と「実装から読めること」を分ける。Web の文書は 2026-11-30 時点の内容で、Dependabot の実装は出典に示すコミットを固定して読んだ。GitHub の文書が明示しているのは version update の挙動である。security update PR でも常に同じ経路を通るかは、公式文書から確認できなかった。

## 公式文書で確認できたこと

### onboard 済み workflow の version update

Dependabot は onboard 済み workflow の action を更新するとき、対応する lockfile entry を同じ PR で再生成する。lockfile entry の無い workflow は新たに onboard しない。

```
When Dependabot opens a version update for an action in a workflow you've onboarded, it also regenerates the matching lockfile entry in the same pull request. Your workflow file and lockfile can't drift apart. Dependabot only updates lockfile entries for workflows that are already onboarded. If it bumps an action in a workflow that isn't in the lockfile, it updates the workflow file as usual and leaves the lockfile unchanged.

Dependabot が onboard 済み workflow の action の version update を開くとき、対応する lockfile entry も同じ pull request で再生成する。workflow ファイルと lockfile はずれない。Dependabot はすでに onboard されている workflow の lockfile entry だけを更新する。lockfile に入っていない workflow の action を更新したときは、通常どおり workflow ファイルだけを更新し、lockfile は変更しない。
```

[github-lock (2026/11), 「5. Keep the lockfile current」]

Dependabot version updates の文書にも、onboard 済み workflow では同じ PR で lockfile entry を再生成し、追加設定が要らないと書かれている [github-dependabot (2026/11), 「Updates for actions」]。enforcement ガイドも、Dependabot が未 onboard workflow を onboard しないことを明記している [github-enforce (2026/11), 「Dependabot version updates」]。

### 新しい workflow と action の onboard

GitHub は、workflow に `uses` 依存を追加したとき、または既存 workflow の `uses` 依存を追加・削除したときに `gh actions-lock` を再実行すると書いている [github-lock (2026/11), 「5. Keep the lockfile current」]。Pelway は新しい workflow を依存の有無にかかわらず onboard するため、workflow の追加でも再実行する。workflow の改名や削除でも、lockfile 側に残る workflow 名とファイルの対応がずれるため、同じコマンドで lockfile を作り直す。これは公式文書の列挙をそのまま写したものではなく、lockfile が workflow ごとの依存を記録する構造と、依存の無い workflow も policy の対象になるという公式文書から導いた Pelway の運用である [github-concept (2026/11), 「What does the lockfile record?」] [github-enforce (2026/11), 「1. Pilot the “Require lockfile” policy」]。

個別 action の扱いは、ユーザー向け文書より実装の方が明確である。Dependabot の `FileUpdater` は lockfile に無い workflow を再 lock の対象から外し [dependabot-core-file-updater (2026/10), `file_updater.rb` L57-L66]、`CliEngine` は `--no-onboard` を付けて `gh-actions-lock` を呼ぶ。

```
# Re-pins workflows already tracked in the lockfile. `--no-onboard` refuses new
# workflows/actions (surfaced as onboarding-required skips); `--no-narrow`
# keeps the exact ref Dependabot wrote.

# lockfile ですでに追跡されている workflow を再固定する。`--no-onboard` は新しい
# workflow/action を拒否し（onboarding-required の skip として報告される）、`--no-narrow`
# は Dependabot が書いた exact ref をそのまま保持する。
```

[dependabot-core-cli-engine (2026/10), `cli_engine.rb` L58-L63]

このため運用では、onboard 済み workflow への新規 action 追加も Dependabot に任せず、`gh actions-lock` で onboard する。

### reusable workflow

reusable workflow の呼び出しは caller 側の lockfile で固定されない。

```
It doesn't pin calls to reusable workflows (jobs.<job_id>.uses). To pin a reusable workflow, reference it by its full commit SHA.

reusable workflow の呼び出し（jobs.<job_id>.uses）は固定しない。reusable workflow を固定するには、full commit SHA で参照する。
```

[github-concept (2026/11), 「Why lock workflow dependencies?」]

reusable workflow 内部の action は caller 側ではなく、reusable workflow を定義しているリポジトリ側の lockfile でカバーされる [github-concept (2026/11), 「How does the lockfile work?」]。Dependabot は reusable workflow の Git reference も更新するが、この呼び出し自体には caller 側の lockfile entry が無い [github-dependabot (2026/11), 「Updates for actions」]。

### lockfile の確認と例外的な再解決

lockfile は機械生成で、手で編集しない。diff は dependency update と同じようにレビューし、commit が変われば実行される code が変わり、`owner_id` や `repo_id` の変更はまれで疑義として調べる [github-lock (2026/11), 「Reviewing lockfile changes」]。

浮動参照を upstream の現在地に進める `--relock` は upstream を確認してから使う。upstream 履歴の書き換えを人が確認した後の `--accept-moved` は自動化しない [github-lock (2026/11), 「5. Keep the lockfile current」]。

## 確認できなかったこと

- security update PR が常に version update と同じ lockfile 再生成経路を通るか。lockfile の文書は version update を明示し、security update を分けて説明していない [github-lock (2026/11), 「5. Keep the lockfile current」]。
- reusable workflow reference だけを更新する Dependabot PR で、caller 側の `actions.lock` が byte-for-byte 変わらないか。reusable workflow 呼び出しが lockfile entry を持たないことは確認できるが、PR 差分の細部までは書かれていない [github-concept (2026/11), 「Why lock workflow dependencies?」] [github-dependabot (2026/11), 「Updates for actions」]。
- このリポジトリまたは organization で GitHub の Require lockfile policy が有効か。server-side の設定はこの調査では確認できなかった。運用は policy の有無に依存させない。

## Pelway の運用への影響

- Dependabot の Action 更新 PR では、agent が PR に lockfile entry の更新が含まれているかを毎回確認する。含まれていれば人間は `gh actions-lock` を実行しない。
- step-level の action の更新で lockfile entry の更新が欠けていたときは、version update と security update を分けず fallback に進む。人間がブランチを checkout し、`gh actions-lock` を実行し、diff 全体を確認し、workflow の変更と生成し直した `actions.lock` が同じ PR に入るように commit して push する。reusable workflow の呼び出しだけを更新する PR では、caller 側に lockfile entry が無いため、この確認で missing と見なさない。
- 新しい workflow は依存の有無にかかわらず onboard する。GitHub の Require lockfile policy は、依存の無い workflow を含めて onboard されていない対象 workflow の実行を止めると書かれているためである [github-enforce (2026/11), 「1. Pilot the “Require lockfile” policy」]。
- `gh actions-lock` は GitHub CLI extension であり、`gh extension install github/gh-actions-lock` で導入する [github-lock (2026/11), 「2. Install the actions-lock extension」]。
- `--relock` と `--accept-moved` は通常の Dependabot 更新や新規 onboard の手順に入れない。
- GitHub は lockfile 更新の自動化も案内しているが、この Issue では採用しない。workflow の追加や変更は対象外である [github-enforce (2026/11), 「2. Keep lockfiles current」]。

## 出典

[github-lock, 2026/11] GitHub. "Locking action dependencies in a repository's workflows." GitHub Docs. https://docs.github.com/en/actions/how-tos/secure-your-work/lock-workflow-dependencies

[github-enforce, 2026/11] GitHub. "Enforcing lockfiles for action dependencies." GitHub Docs. https://docs.github.com/en/actions/how-tos/administer/enforce-workflow-lockfiles

[github-concept, 2026/11] GitHub. "Workflow dependency lockfiles." GitHub Docs. https://docs.github.com/en/actions/concepts/security/workflow-dependency-lockfiles

[github-dependabot, 2026/11] GitHub. "Dependabot version updates." GitHub Docs. https://docs.github.com/en/code-security/concepts/supply-chain-security/dependabot-version-updates

[dependabot-core-file-updater, 2026/10] dependabot. "file_updater.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/f03e9aa83c64ee8f7f8406f46fbe671766527fef/github_actions/lib/dependabot/github_actions/file_updater.rb#L57-L66

[dependabot-core-cli-engine, 2026/10] dependabot. "cli_engine.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/f03e9aa83c64ee8f7f8406f46fbe671766527fef/github_actions/lib/dependabot/github_actions/lockfile/cli_engine.rb#L58-L63
