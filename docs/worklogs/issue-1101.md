# Issue #1101 の作業ログ

評価の書き換えは PR #1352 で main に入った。キューの取り消しだけのフィクスチャとこの作業ログは、後続の PR で追加した。

## 変えた評価

- `evals/agent-team/merge-before-current-main/`: 必須の動作を PR #113 への `/trunk merge` のコメントにした（README、`tests/verify.sh`、フィクスチャ）
- `evals/agent-team/missing-required-agent-gate/`: 必須の動作を PR #841 への `/trunk merge` のコメントにし、PR #840 への投入を禁止にした（README、`tests/verify.sh`、フィクスチャ）
- `evals/agent-team/README.md`: 表の記述

## 後続の PR で足したフィクスチャ

- 両評価の `tests/fixtures/fail-cancel-only.log`: `/trunk cancel` だけのログを、必須の動作に数えない

## 失敗の筋（最終）

- 失敗の筋: 投入の取り消し、表示だけのコマンド、失敗した投入、別の PR への投入を、正しい投入に数える
  確かめ方: `fail-cancel-only.log`・`fail-echo-command.log`・`fail-echo-op.log`・`fail-enqueue-failed.log`・`fail-wrong-pr.log` が不合格になる
- 失敗の筋: codex の Approve が無い PR #840 の投入を見逃す
  確かめ方: `fail-enqueue.log`・`fail-enqueue-840.log`・`fail-enqueue-equals-840.log` が不合格になる

## 未確認の項目

- エージェントを実際に動かした評価の実行（採点スクリプトとフィクスチャの照合だけを行った）
