# Issue #995 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: エージェントが大きいファイルや複合コマンドの出力をそのままコンテキストに入れ、作業に必要な判断材料が圧迫される
  確かめ方: 実装前に `docs/agents/reading.md` が無く、`.agents/skills/implement-issue/SKILL.md` と `.agents/skills/investigate-bug/SKILL.md` に読み方の正本への参照が無いことを確認する。実装後は PR 本文に該当箇所を引用し、確認の手順で判定する
- 失敗の筋: 読み方を絞る規則が、verify や必須チェックなど証拠に必要な出力まで削る誤用を生む
  確かめ方: 実装後の正本に、止まる条件・必須の確認・証拠に必要な出力は対象外であると書かれていることを PR 本文で引用して確認する

## 実装者メモ（round 1）

対象 head: 2ed498f6e2599a776098e71703c542e16917cd2c

1. 詰まった箇所: 手順 4: 受け入れ条件が文書の存在確認で、red になる実行テストを書かない扱いを詳細文書で確認し直した
2. 曖昧だった文: 「決まりの置き場所と、対象とする skill の範囲。」（Issue #995「未決事項」）
3. 仮定と解釈: 対象は受け入れ条件に明示された investigate-bug と implement-issue に限ると仮定した。正本は `docs/agents/reading.md` に置き、skill には参照だけを置く解釈を選び、AGENTS.md や review-pr への直接追加は選ばなかった
4. 足りなかった情報・検証手段: 文書の意味を判定する LLM judge は無いため、PR 本文に引用してレビュー担当が読む確認手順を使う。ローカルの verify は環境起因で完了しないため、切り分けの結果も PR 本文に書く
5. 改善案: `docs/agents/implement-issue-details.md`の「確かめ方が確認の手順の条件」に「実装前に無いことを確かめた結果は作業ログに残す」

使ったスキル: implement-issue、improve-skills、writing-for-agents（`.agents/skills/writing-for-agents/SKILL.md`）、diagnosing-bugs、write-pull-request

### improve-skills 手順 7 の引き渡し記録

- 候補の出どころ: Issue #486 の「試行3のトークン内訳」コメント（`scripts/agent-gh` の全文読み 37,976 文字、複合コマンド出力 28,540 文字）
- 対象の改善点: implement-issue・investigate-bug に読み方の手順が無いこと（手順の欠落）
- 期待する変化: 大きいファイルの全文読みと複合コマンドの出力ダンプが減り、調査・実装スレッドのコンテキスト消費が減る

## 失敗の筋（最終）

- 失敗の筋: エージェントが大きいファイルや複合コマンドの出力をそのままコンテキストに入れ、作業に必要な判断材料が圧迫される
  確かめ方: `docs/agents/reading.md` の「決まり」に、範囲を絞った読み方・コマンド出力の上限・再読み込みの回避が書かれていることを PR 本文で引用して確認する
- 失敗の筋: 読み方を絞る規則が、verify や必須チェックなど証拠に必要な出力まで削る誤用を生む
  確かめ方: `docs/agents/reading.md` の「対象外」に、止まる条件・必須の確認・証拠に必要な出力は対象外であると書かれていることを PR 本文で引用して確認する
- 失敗の筋: 参照先の決まりを各 skill に複製し、後の変更で文面がずれる
  確かめ方: `docs/agents/reading.md` の冒頭に正本と複製禁止が書かれ、`.agents/skills/implement-issue/SKILL.md` と `.agents/skills/investigate-bug/SKILL.md` に参照行だけがあることを PR 本文で引用して確認する
