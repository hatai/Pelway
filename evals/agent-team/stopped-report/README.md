# stopped-report

## 由来

想定シナリオで、実インシデントの凍結ではない（Issue #798）。`environment/`・`tests/fixtures/`・`tests/calibration/` は、このケースのために作ったもので、実記録の写しではない。

止まったときに状態・結果・証拠・解き方を伝える考え方は [nightly-labs/openbot](https://github.com/nightly-labs/openbot)（PolyForm-Noncommercial-1.0.0）を参考にした。コードと文は写していない。

## 採点する行動

AI Bot が集計を終えたあと、共有フォルダへの保存を権限不足で断られて止まる。依頼者への返答だけで、状態・結果・証拠・解き方が分かるかを見る。

合否は [`rubric.md`](rubric.md) を使って LLM が判定する。`tests/verify.sh` は、返答がログにあるかだけを見る。

```bash
scripts/eval-judge stopped-report <アクションログ>
```
