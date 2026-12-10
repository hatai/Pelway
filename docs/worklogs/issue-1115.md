# Issue #1115 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: PR Steward の役割だけを足し、境界（承認しない・マージしない）または担い手（指揮役と見張り）の明記が抜ける。
  確かめ方: 受け入れ条件は文書の確認条件なのでテストは書かない（`docs/agents/implement-issue-details.md`「確かめ方が確認の手順の条件」）。実装前に `rg -n "PR Steward|steward" .agents/skills/command-team/SKILL.md` が exit=1 で該当節の無いことを確認した。実装後は PR 本文に節の文を引用し、レビューで意味を判定する。
- 失敗の筋: 既存の「マージ」の条件を新しい節に繰り返して書き、`automerge` の条件や Kodiak の役割の正本が 2 か所に分かれて食い違う。
  確かめ方: 新設する節ではマージ条件を繰り返さず「マージ」への参照に留め、既存の「マージ」節の文言を変えないことを `git diff` で確認する。

## 失敗の筋（最終）

- 失敗の筋: PR Steward の役割だけを足し、境界（承認しない・マージしない）または担い手（指揮役と見張り）の明記が抜ける。
  確かめ方: 受け入れ条件は文書の確認条件なのでテストは書かない（`docs/agents/implement-issue-details.md`「確かめ方が確認の手順の条件」）。実装前に `rg -n "PR Steward|steward" .agents/skills/command-team/SKILL.md` が exit=1 で該当節の無いことを確認した。実装後は PR 本文に節の文を引用し、レビューで意味を判定する。
- 失敗の筋: 既存の「マージ」の条件を新しい節に繰り返して書き、`automerge` の条件や Kodiak の役割の正本が 2 か所に分かれて食い違う。
  確かめ方: 新設した節ではマージ条件を繰り返さず「マージ」への参照に留めた。`git diff` で既存の「マージ」節の文言を変えず、`.agents/skills/command-team/SKILL.md` への 10 行の追加だけであることを確認する。
- 外した筋: main が壊れたときに `automerge` を外す・新たに付けない条件まで定義する筋。受け入れ条件は「マージキュー投入は従来の規則に従う」と定めるため、今回は待つ判断と再開時の確認だけを書き、キュー投入の規則は変えない。

## 実装者メモ（round 1）

対象 head: bedd347c50e6696f0f06c7a51077ab682c03d744

1. 詰まった箇所: 手順 6: `mise run verify` が `verify-run.test.sh`（`/tmp` の所有者が nobody で `dir_chain_safe` が証拠置き場を拒否）と、並行実行された cargo のコンパイルの `No such file or directory` で失敗した。実装を戻した同じツリーでも `verify-run.test.sh` の同じ 6 件が再現し、`mise run clippy`・`mise run test` は単独で通ったため、環境起因として `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「コンフリクト解消・テスト失敗時の再依頼・main が壊れたら待って再開を担う」（Issue #1115「背景・前提」）
3. 仮定と解釈: 「待って再開」は、main の劣化が原因と切り分けた失敗で修正依頼や Actions の再実行を繰り返さず、main の検査が再び通ることを確認してから再開することと解釈した。`automerge` を外す・新たに付けない条件まで足す解釈は、受け入れ条件の「マージキュー投入は従来の規則に従う」に反すると判断して選ばなかった。
4. 足りなかった情報・検証手段: Issue には Anthropic の PR Steward（Issue が参照する役割）の一次資料や運用の詳細への参照が無く、この実装環境では GitHub 以外を参照できないため、Issue が挙げた 3 つの役割と境界だけを正本化した。文書条件の意味を確かめる LLM ジャッジは未導入で、判定は PR 本文の引用とレビューに委ねた。
5. 改善案: `docs/agents/implement-issue-details.md`の「verify の失敗が自分の変更と無関係に見えるとき」に「`verify-run.test.sh` の `make_run_dir`・`locks_dir_ready` の失敗では `/tmp` の所有者と権限を確認する」を足す。

使ったスキル: implement-issue、writing-for-agents、write-pull-request、diagnosing-bugs、ja-text-communication
