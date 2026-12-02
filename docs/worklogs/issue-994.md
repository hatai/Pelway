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
