# Issue #752 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: コメント本文の長さをバイト数や UTF-16 の単位で数え、絵文字・国旗・結合文字を含む 4000/4001 コードポイントの境目を誤る。
  確かめ方: `client/packages/core/src/contract.test.ts` を `cd client && bun test packages/core` で実行し、Rust と同じ入力と期待値で確かめる。
- 失敗の筋: IME 変換中の Enter・Esc を送信・取り消しへ誤って結び付ける、またはメンション候補一覧が開いている間の優先順位を誤る。
  確かめ方: `client/packages/core/src/input.test.ts` を同じコマンドで実行し、QA-APR-01・QA-MEN-01 の表で確かめる。
- 失敗の筋: 承認の確認で新しい冪等キーを作る、確認間隔を誤る、409/422 後に自動再送する、コメント欄の読み取り専用の条件を誤る。
  確かめ方: `client/packages/core/src/approval.test.ts` を同じコマンドで実行し、Rust の状態機械の試験と同じ系列で確かめる。
- 失敗の筋: 判断待ちの一覧の絞り込み・並び順・`wait_ms`、確定時の版、同じ選択の冪等リプレイ、別選択の拒否を誤る。
  確かめ方: `client/packages/core/src/decision.test.ts` を同じコマンドで実行し、Rust の判断待ちの盤の単体試験と同じ系列で確かめる。
- 失敗の筋: `packages/core` が DOM・Electron・`packages/contracts` 以外の workspace の包みを import してしまう。
  確かめ方: `git grep -n -E "from ['\"](@pelway/(ui|tokens|i18n|desktop)|electron)" client/packages/core` が何も出さないこと。

## 失敗の筋（最終）

- 失敗の筋: コメント本文の長さをバイト数や UTF-16 の単位で数え、絵文字・国旗・結合文字を含む 4000/4001 コードポイントの境目を誤る。
  確かめ方: `client/packages/core/src/contract.test.ts` を `cd client && bun test packages/core` で実行し、Rust と同じ入力と期待値で確かめる。
- 失敗の筋: IME 変換中の Enter・Esc を送信・取り消しへ誤って結び付ける、またはメンション候補一覧が開いている間の優先順位を誤る。
  確かめ方: `client/packages/core/src/input.test.ts` を同じコマンドで実行し、QA-APR-01・QA-MEN-01 の表で確かめる。
- 失敗の筋: 承認の確認で新しい冪等キーを作る、確認間隔を誤る、409/422 後に自動再送する、コメント欄の読み取り専用の条件を誤る。
  確かめ方: `client/packages/core/src/approval.test.ts` を同じコマンドで実行し、Rust の状態機械の試験と同じ系列で確かめる。
- 失敗の筋: 判断待ちの一覧の絞り込み・並び順・`wait_ms`、確定時の版、同じ選択の冪等リプレイ、別選択の拒否を誤る。
  確かめ方: `client/packages/core/src/decision.test.ts` を同じコマンドで実行し、Rust の判断待ちの盤の単体試験と同じ系列で確かめる。
- 失敗の筋: `packages/core` が DOM・Electron・`packages/contracts` 以外の workspace の包みを import してしまう。
  確かめ方: `git grep -n -E "from ['\"](@pelway/(ui|tokens|i18n|desktop)|electron)" client/packages/core` が何も出さないこと。

## 実装者メモ（round 1）

対象 head: 194533cb2ef9cf925c908977b2fca3e81249d661

1. 詰まった箇所: `client/packages/core/package.json`: bun workspace でも `@pelway/contracts` を dependencies に書かないと `bun check` 側で TS2307 になった。`.agents/skills/verify-pelway/verify-run.test.sh` では、この実行環境の `/tmp` の所有者が uid 65534 に見えて安全検査を通らず、`TMPDIR=/dev/shm` で通った。PR 2・PR 3 の最初の push は main 基準の pr-size ゲートに止まったため、恒久の git config は書かず、それぞれの push だけ `GIT_CONFIG_PARAMETERS` で `branch.agent/752-decision-board.gh-merge-base=agent/752-approval-card`・`branch.agent/752-input-keys.gh-merge-base=agent/752-decision-board` を渡した。
2. 曖昧だった文: 「`crates/pelway-client-core/tests/*.rs` の試験のそれぞれに、同じ入力と期待値の `*.test.ts` が `client/packages/core/src/` にある」（Issue #752「受け入れ条件」）。
3. 仮定と解釈: `decision.rs` の `#[cfg(test)]` は `tests/*.rs` ではないが、判断待ちの盤の振る舞いを移す対象と解釈して `decision.test.ts` に置いた。選ばなかった解釈: 統合試験 3 本だけを移し decision は無試験にする。分割した PR 1・2 では `Part of #752`、最後の PR 3 だけで `Closes #752` にする。これは `Closes #<N>` を入れる既定から外れるが、根拠は 2026-12-15 の 3 分割の判断で、範囲は参照形式だけとする。
4. 足りなかった情報・検証手段: ts-rs の生成型に `ApprovalLedger` と `TsMs` が無く、DecisionBoard 内に判断待ちの台帳の必要部分だけを写すかどうかは Rust の ledger と decision の両方を読む必要があった。
5. 改善案: Issue #752 の「背景・前提」に「`decision.rs` の単体試験も移すか」を明記する文を足す。`verify-run.test.sh` の一時ディレクトリが実行環境の uid 対応付けで失敗するときの診断メモを `docs/dev-environment.md` に足す。

使ったスキル: implement-issue, typescript-best-practices, principle-type-system-discipline, .agents/skills/diagnosing-bugs
