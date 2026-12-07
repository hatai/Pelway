# Issue #994 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 様式文書が現役の試行手順のまま残り、終了済みの層を新しいスレッドが手順として読んでしまう。
  確かめ方: `scripts/tests/start-procedure-format-retired-docs.test.sh` で、終了状態・非活性であること・吸収済みであること・吸収しなかった部分と理由・試行記録への参照を確認する。
- 失敗の筋: `investigate-bug` が試行参照を残したままになり、吸収する決まり（開始時に principles と止まる条件を確認すること、証拠なしに完了と言わないこと）が本体に入らない。
  確かめ方: `scripts/tests/investigate-bug-split-docs.test.sh` で試行参照の除去と吸収した決まりの文言を確認する。
- 失敗の筋: `implement-issue`、`command-team`、詳細文書、`principles.md` が終了した様式への参照を残し、正本の優先順位を読む者が終了済みの層へ誘導される。
  確かめ方: `scripts/tests/start-procedure-format-retired-docs.test.sh` と `scripts/tests/implement-issue-split-docs.test.sh` で、各文書から `start-procedure-format.md` への運用参照が無いことを確認する。

## 失敗の筋（最終）

- 失敗の筋: 終了した様式が現役の手順のまま残り、新しいスレッドが終了済みの層を手順として読む。
  確かめ方: `bash scripts/tests/start-procedure-format-retired-docs.test.sh` が、様式文書の終了状態、吸収済みの記録、運用参照の除去を確認する。
- 失敗の筋: `investigate-bug` 側に吸収すべき決まりが入らず、開始時の確認と証拠つき報告が本体の規則にならない。
  確かめ方: `bash scripts/tests/investigate-bug-split-docs.test.sh` が、試行参照の除去と 2 件の決まりの文言を確認する。
- 失敗の筋: `implement-issue`・`command-team`・詳細文書・`principles.md` が終了した様式を現役の優先先として参照し続ける。
  確かめ方: `bash scripts/tests/start-procedure-format-retired-docs.test.sh` と `bash scripts/tests/implement-issue-split-docs.test.sh` が、参照の除去を確認する。

## 実装者メモ（round 1）

対象 head: 4c744192dc577ec582f0bb917ef58136442228f0

1. 詰まった箇所: 手順 4〜6: 終了記録の線引きで、様式の「優先順位」を残すと終了した層への参照が残り、消すと正本の優先関係の説明が薄くなる点を調整した。edit では隣接行を写した置換で同じ行を一時重複させ、diff で直した。
2. 曖昧だった文: 「吸収する部分が決まり、investigate-bug 本体（SKILL.md または詳細文書）に反映される。」（Issue #994「受け入れ条件」）
3. 仮定と解釈: 吸収する部分は Issue に挙がった 2 点だけと仮定した。骨格読み・todo コピーは構造的に守れないため吸収せず、応答の規律と優先順位は独立した規則を足さないと解釈した。選ばなかった解釈: 様式の全要素を investigate-bug に移す（終了ではなく恒常化になる）。
4. 足りなかった情報・検証手段: `mise run verify` は `cargo deny check` の yanked crate（pin-project-lite）で失敗し、変更を退避した同じツリーでも同じ失敗を再現した。`conductor-watch-ensure.test.sh` も退避後の同じツリーで `stall test passes beside managed watch` が 2 系統で失敗した。verify 全体はこの既知失敗で完走しない。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「手順 5」に「対象 head は push 前は未確定なので、push 後に同じメモへ記入する」と足す。

使ったスキル: `implement-issue`

## 失敗の筋の見直し（round 2）

- 失敗の筋: `check_absent` が対象ファイルの不存在を残っていないものと扱い、参照除去を確かめるテストが fail-open になる。
  確かめ方: `bash scripts/tests/start-procedure-format-retired-docs.test.sh` が、対象ファイルが無いときに失敗を記録する helper の文言を含むことを確認する。
- 失敗の筋: トークン消費の記述が全試行の結論に見え、Issue #486 の測定範囲を超えて読まれる。
  確かめ方: `bash scripts/tests/start-procedure-format-retired-docs.test.sh` が、Issue #486 の範囲を明示する文言を確認する。
- 失敗の筋: 吸収した決まりを 2 つのテストが二重に pin し、片方だけの更新で意図しない失敗を起こす。
  確かめ方: `bash scripts/tests/start-procedure-format-retired-docs.test.sh` と `bash scripts/tests/investigate-bug-split-docs.test.sh` が、同じ 2 文字列を重複して pin していないことを確認する。
- 失敗の筋: 優先順位の pin を外した理由が PR 本文に無く、確かめ方を弱めた変更として扱われる。
  確かめ方: push できる場合に PR 本文の「変更内容」へ「確かめ方を弱める変更」の見出しと理由を書く。push できない場合は本文更新を行わず、保留したことを報告する。

## 失敗の筋（round 2 の最終）

- 失敗の筋: `check_absent` が対象ファイルの不存在を残っていないものと扱い、参照除去を確かめるテストが fail-open になる。
  確かめ方: テスト本体を `.pelway-verify/failopen-check/scripts/tests/` にコピーし、対象文書の無い合成ルートで `bash .pelway-verify/failopen-check/scripts/tests/start-procedure-format-retired-docs.test.sh` を実行すると、`<file> が無い` の失敗で exit=1 になる。
- 失敗の筋: トークン消費の記述が全試行の結論に見え、Issue #486 の測定範囲を超えて読まれる。
  確かめ方: `bash scripts/tests/start-procedure-format-retired-docs.test.sh` が、`Issue #486 の測定の範囲では` の文言を確認する。
- 失敗の筋: 吸収した決まりを 2 つのテストが二重に pin し、片方だけの更新で意図しない失敗を起こす。
  確かめ方: `bash scripts/tests/start-procedure-format-retired-docs.test.sh` と `bash scripts/tests/investigate-bug-split-docs.test.sh` が通り、同じ 2 文字列を pin するのは `investigate-bug-split-docs.test.sh` だけであることを grep で確認する。
- 失敗の筋: 優先順位の pin を外した理由が PR 本文に無く、確かめ方を弱めた変更として扱われる。
  確かめ方: push できる場合に PR 本文の「変更内容」へ「確かめ方を弱める変更」の見出しと理由を書く。push できない場合は本文更新を行わず、保留したことを報告する。

## 実装者メモ（round 2）

対象 head: e6f6585f723c382d3959a653cfe627bd2306a012

1. 詰まった箇所: 手順 4〜6: `check_absent` の fail-open、測定範囲、二重 pin、mode 100755 を直した。mode を 100644 にしても、round 1 の実装コミット自体が 100755 の新規ファイルを含むため、履歴を書き換えない限り `agent-gh-resign` で全コミットを署名付きにできる見込みは無い。
2. 曖昧だった文: 「Chronological information lives in `git log` and in documents where the timeline itself is the point, such as worklogs under `docs/worklogs/`.」（AGENTS.md「Facts over history」）
3. 仮定と解釈: Issue #994 が終了記録と吸収しなかった理由を求めるため、この文書に限り `Facts over history` の既定を外れて試行の記録を残すと解釈した。選ばなかった解釈: 記録を worklog だけに寄せる（受け入れ条件の終了記録が docs 側に残らない）。
4. 足りなかった情報・検証手段: main は `0c11a2b0469b32d41396c73137a66677bcdad422` のままで #993 の修正を含まず、round 2 の `mise run verify` も `pin-project-lite` の yank（`advisories FAILED`）で失敗した。`4c744192` は新規ファイル mode 100755、`082fa259` は mode 変更を含み、署名付き化には履歴の書き換えが要るが、implement-issue は force push・履歴の書き換えを禁じる。
5. 改善案: `docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」に、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` は hatai の明示許可が無い round では使わないと足す。

使ったスキル: `implement-issue`

## 実装者メモ（round 2 文書のずれ再対応）

対象 head: 4a1f3a845830913f2414f08111f5f7225eb57e81

1. 詰まった箇所: PR 本文「リスクとセキュリティへの影響」: head の mode 100644 と、署名付け替えが効かない履歴上の理由（初回追加 `4c744192` の mode 100755、後続 `082fa259` の mode 変更）を分けて書く必要があった。
2. 曖昧だった文: 「有効な Approve のレビュー（複数の担当ならその全員）の nit に、行頭が `[文書のずれ]` のものが残っていれば、`pr ready` の前に直す。」（`.agents/skills/implement-issue/SKILL.md`「Approve のとき」）
3. 仮定と解釈: この指摘は PR 本文の記述だけを直せば足り、テストファイルや履歴は変えないと解釈した。選ばなかった解釈: 署名なし履歴を消すために履歴を書き換える（implement-issue が禁じる）。
4. 足りなかった情報・検証手段: 実装差分は無いため、確認は `git ls-tree` の mode と PR 本文の記述の照合に限られる。verify は手順どおり再実行する。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「Approve のとき」に、PR 本文だけを直す再対応でも現在の head と履歴上の状態を分けて書くと足す。

使ったスキル: `implement-issue`
