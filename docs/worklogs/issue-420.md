# Issue #420 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 調査報告が metadata の読み違いで、失敗時と成功時の worktree の違いを取り違える。
  確かめ方: `docs/worklogs/bugs/devin-claude-review-bridge/report.md` の「失敗・成功の確認」の表と、T3 thread id・GitHub のレビュー記録を照合する。
- 失敗の筋: `curve25519-dalek` の lockfile 更新が Rust crate の互換性を壊す。
  確かめ方: `mise run verify`（cargo test / clippy / cargo-deny を含む）を通す。

## 失敗の筋（最終）

- 失敗の筋: 調査報告が metadata の読み違いで、失敗時と成功時の worktree の違いを取り違える。
  確かめ方: `docs/worklogs/bugs/devin-claude-review-bridge/report.md` の「失敗・成功の確認」の表と、T3 thread id・GitHub のレビュー記録を照合する。
- 失敗の筋: `curve25519-dalek` の lockfile 更新が Rust crate の互換性を壊す。
  確かめ方: `mise run verify`（cargo test / clippy / cargo-deny を含む）を通す。

## 実装者メモ（round 1）

対象 head: 253a17191bde0079d1bb4942053ddd8bd4e7c86a

1. 詰まった箇所: 検証: 共有 `cargo-deny` の advisory lock が他エージェントの verify と競合し、既定 `/tmp` は sandbox 内で owner `nobody` になるため verify-pelway の権限テストが落ちた。`CARGO_HOME` の advisory DB 複写と短い `TMPDIR=/dev/shm/p420` で通した。
2. 曖昧だった文: 「レポートは `docs/worklogs/bugs/<slug>/report.md` に書き、`agent/investigate-<slug>` の Draft PR にする」（.agents/skills/investigate-bug/SKILL.md「調査の進め方」）
3. 仮定と解釈: hatai が直接このスレッドを立てた旨の指示を、Issue 本文の「調査開始に hatai の明示許可」を満たすものと解釈した。実装スレッドの通常形 `agent/420-claude-review-bridge` を使い、`agent/investigate-<slug>` にはしなかった。
4. 足りなかった情報・検証手段: 2026-11-17 当時の delegated subagent のプロセス親子関係と環境変数が残っていない。probe では sandbox 起動と `pwd` を確認できたが、`socat` 本体の実行は reviewer-role の permission policy が拒否した。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「レビュー委託」に「委託後に子スレッドの worktreePath が親と同じなら失敗として扱う」を足す。`scripts/agent-verify-run` か `verify-pelway` のテストに、sandbox の `/tmp` が root 所有でない環境での扱いを書く。

使ったスキル: `.agents/skills/triage`、`.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`。`.agents/skills/investigate-bug` からは保存場所の慣習（`docs/worklogs/bugs/<slug>/report.md`）と証跡・根本原因の切り分け方だけを借り、手順 5 の報告形式（報告の読み取り・症状・修正済みか・再現・根本原因・修正案・未解決の問い・使ったスキル）には寄せていない

## 実装者メモ（round 2）

対象 head: 673bbd38f619b3ccbe57fc86570a041392efdb1e

1. 詰まった箇所: レビュー指摘の確認中に、開発リードから「ほかのスレッド（c1b8ace9 など）や #397 は調べない・触らない」という範囲指示が入った。#397 と無関係なスレッドには触れず、must-fix が要求する PR #416 の委託 metadata だけを T3 thread metadata で確認した。round 2 の `mise run verify` は初回 33.79s で `target` 配下の多数の `No such file or directory` により失敗し、1 回のやり直しは 528.82s で通った。
2. 曖昧だった文: 「範囲はこのレビューの must-fix と nit だけ。ほかのスレッド（c1b8ace9 など）や #397 は調べない・触らない。」
3. 仮定と解釈: この指示は #397 と無関係なスレッドへの追加調査を止める意味と解釈した。must-fix が要求する PR #416 の委託 metadata は範囲内と判断し、実装スレッドと Claude 子スレッドの metadata を確認した。
4. 足りなかった情報・検証手段: 2026-11-17 08:45Z の委託入力と子スレッド metadata、当時のプロセス親子関係は残っていない。
5. 改善案: 委託の調査では、子スレッドが settle される前に `delegate_task` の入力・子 thread id・branch・worktreePath を worklog に残す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`

## 検証ログ

- `socat` TCP listener probe: `socat_tcp_echo_ok=1`
- `claude_review` isolated-worktree probe: sandbox initialized, `pwd` succeeded in `/home/hatai/.t3/worktrees/Pelway/t3-7c0839b9-dee8f36f90ba9610`; bridge sockets error did not reproduce

- round 1 `mise run verify`: PASS（`TMPDIR=/dev/shm/p420`、advisory DB を複写した一時 `CARGO_HOME`。共有 lock と `/tmp` owner の環境問題を避けるため。実効の検査は全件通過）
- round 2 `mise run verify`: FAIL（33.79s。`target/debug`・`target/check/debug` 配下で多数の `No such file or directory`。コードのエラーではなく環境側の失敗と判断し、push せず停止）
- round 2 `mise run verify` retry: PASS（528.82s。`TMPDIR` は `mktemp -d /dev/shm/p420final.XXXXXX` で作った所持ディレクトリ）
