# Issue #1272 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 印のスクリプト（agent-verify-run / agent-verify-record / agent-verify-marker-read / agent-verify-paths.sh / agent-gh-verify-gate）とそのテストが残ったままになる
  確かめ方: `bash scripts/tests/verify-stamp-abolished.test.sh`（scripts/tests/。ファイルの不在と参照の不在を確かめる）
- 失敗の筋: スクリプトを消しても `mise.toml` の `[tasks.verify]` が `scripts/agent-verify-run` を呼んだままで、`mise run verify` が壊れる
  確かめ方: `mise run verify` の通過（手順 6 の verify）と、`verify-stamp-abolished.test.sh` の参照の不在の検査
- 失敗の筋: 文書（invariants.md・decisions.md・dev-environment.md・implement-issue-details.md・investigate-bug-details.md・agent-gh-threat-model.md・review-risk-input.md・principles.md・skill implement-issue・verify.yml のコメント）に印の記述が残り、文書とコードが食い違う
  確かめ方: `verify-stamp-abolished.test.sh` の対象ファイルの grep 検査
- 失敗の筋: `scripts/agent-gh` のフックに verify ゲートの呼び出しが残り、印が無い push が止まる（受け入れ条件 3 が成り立たない）
  確かめ方: `scripts/tests/agent-gh.test.sh` の `shell_env_valid_push`（印を作らずに push して通ること）と、この PR の push が印なしで成功すること
- 失敗の筋: agent-gh.test.sh / agent-gh-resign.test.sh / env-check.test.sh / agent-gh-scope-docs.test.sh が印の前提を残したままで script-test が失敗する
  確かめ方: `mise run script-test`（verify-test に含まれる）の通過
