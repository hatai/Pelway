# agent ブランチの署名必須 ruleset

## 境界と残る制限

`scripts/agent-gh` の gh 経路にある許可リストは、誤操作を減らす事故防止です。実装担当と同じ環境が GitHub App の秘密を使える以上、故意の実装担当はクライアント側の制限を迂回できます。攻撃者への境界は GitHub 側の ruleset と、main へのマージを止める必須チェック `mise run verify`（`pr-size` が失敗すると、このチェックも失敗する）に置きます。

`scripts/setup/agent-signed-commit-ruleset.json` は、全ブランチで GitHub の検証済み署名付きコミットだけを受け付ける repository ruleset の定義です。これにより、REST の Git Data API で作る署名なしコミットをブランチに置けなくなります。

残る制限として、GitHub GraphQL の `createCommitOnBranch` は credential owner を author にし、GitHub が自動署名します。そのため、この API で直接作った署名付きコミットと、`agent-gh-resign` が正規に作り直した署名付きコミットは、ruleset の署名条件だけでは区別できません。この制限は Issue #684 の判断で受け入れられています。`agent-gh` の gh 経路では GraphQL mutation を拒否しますが、読み取りの query は pr-digest や必須チェックの判定に必要なため残します。どちらの判定も事故防止です。

## 適用手順

この操作は hatai が自分の `gh` で行います。`pelway-dev` では行いません。

適用の前提: Issue #685 の修正が main に入っていること。現在の運用は署名なしコミットを push してから `agent-gh-resign` が署名付きに付け替えます。署名必須 ruleset を先に有効にすると、付け替え前の通常 push が拒否されます。Issue #685 で付け替え側の fail-closed 化を済ませてから適用してください。

1. 既存の同名 ruleset を確認する。

   ```bash
   gh api repos/hatai/Pelway/rulesets --jq '.[] | select(.name == "agent-signed-commits") | {id, name, enforcement}'
   ```

2. 既存が無ければ作成する。既存があれば、出力した id で更新する。

   ```bash
   gh api repos/hatai/Pelway/rulesets -X POST --input scripts/setup/agent-signed-commit-ruleset.json
   ```

   ```bash
   gh api repos/hatai/Pelway/rulesets/<id> -X PUT --input scripts/setup/agent-signed-commit-ruleset.json
   ```

3. 定義が入ったことを確認する。

   ```bash
   gh api repos/hatai/Pelway/rulesets --jq '.[] | select(.name == "agent-signed-commits") | {id, name, enforcement, target}'
   ```

4. 使い捨てブランチで、署名なしの Git Data API 更新が拒否されることを確認する。確認は hatai が行い、確認後にブランチを消す。拒否されずにブランチが作られた場合は ruleset が効いていないため、直ちに戻し方の手順で無効化して調べる。

5. main 側の必須チェックが変わっていないことを確認する。

   ```bash
   gh api repos/hatai/Pelway/rules/branches/main --jq '.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context'
   ```

   期待する値は `mise run verify` です。`pr-size` は単独では必須チェックに入っていません。

## 失敗時の戻し方

ruleset を無効化します。定義自体は残るため、原因を直したあと同じ JSON で再有効化できます。

```bash
jq '.enforcement="disabled"' scripts/setup/agent-signed-commit-ruleset.json > /tmp/agent-signed-commit-ruleset-disabled.json
gh api repos/hatai/Pelway/rulesets/<id> -X PUT --input /tmp/agent-signed-commit-ruleset-disabled.json
```

誤って作成した ruleset を消す必要があるときだけ削除します。

```bash
gh api repos/hatai/Pelway/rulesets/<id> -X DELETE
```
