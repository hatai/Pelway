# Issue #1121 の mise.toml 変更（PR #1132）の作業ログ

Issue #1121 の調査の記録は `docs/worklogs/2026-12-11-rust-analyzer-mcp-audit.md` と `docs/worklogs/issue-1121.md`（どちらも PR #1129）に置く。このファイルには PR #1132（`mise.toml` の `rust.components` への成分の追加）の分だけを書く。同じ名前のファイルを両方の PR に置くと、マージのときに衝突するためである。

## 失敗の筋（実装前）

- 失敗の筋: 成分名を rustup が一覧に出す名前と変えて書き、mise が導入済みと判定できずに `mise exec` のたびに rust を入れ直す（#596）。
  確かめ方: `mise run toolchain-check` が `rust.components match rustup installed components: …` を出すこと。`bash scripts/tests/mise-exec-quiet.test.sh` が終了コード 0 になること。
- 失敗の筋: `mise.toml` と `mise.lock` の `components` が食い違い、`mise install --locked` が失敗する。
  確かめ方: `MISE_CONFIG_DIR=<空ディレクトリ> mise install --locked --dry-run` が `mise all tools are installed` を出すこと。Draft の解除後に走る CI の `mise install --locked` が通ること。

この節は round 2 で遡って書いた。round 1 の時点では PR 本文の「失敗の筋」にだけ書いていた。

## 失敗の筋（最終）

上の 2 つと同じで、実装中に増えた筋はなし。確かめ方も同じ。

## 実装者メモ（round 1）

対象 head: 6c285f3668f208f5f3012cb1ef4cb447cd143311

1. 詰まった箇所: 手順 6 の `mise run verify`: `.agents/skills/verify-pelway/verify-run.test.sh` が 6 件失敗した。差分を含まない親コミット `9a50ed27` の木でこの試験を単独に実行しても同じ 6 件が失敗したため、環境起因として `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。
2. 曖昧だった文: 「成分名は rustup が一覧に出す名前（llvm-tools）で書く。」（`mise.toml` の `[tools]` の注釈）。rust-analyzer の成分名が配布の manifest では `rust-analyzer-preview`、rustup の一覧では `rust-analyzer`で、どちらを書くか迷った。
3. 仮定と解釈: `mise.lock` の `[tools.rust.options]` の `components` は手で編集してよいと解釈した（前例はコミット `f2013dce3`）。選ばなかった解釈は `mise install` で再生成する方法。
4. 足りなかった情報・検証手段: CI の `mise install --locked` が通ることは Draft の解除まで確認できない。ローカルでは `docs/worklogs/issue-904.md` に倣い、`MISE_CONFIG_DIR` を空ディレクトリにして `--dry-run` で確かめた。
5. 改善案: `mise.toml` の `[tasks.toolchain-check]` の `description` を、成分名の照合を含む内容に直す（round 2 で実施）。

使ったスキル: `write-pull-request`、`ja-text-communication`（`implement-issue` は手順 6・8・9 だけを参照した。この PR は Issue を実装する PR ではない）

## 実装者メモ（round 2）

対象 head: 561646e9270be430182b81247e67a3534c2cf40f

1. 詰まった箇所: 手順 6 の `mise run verify`: 1 回目（10:55）は `client:verify` の `bun test` が負荷（開始時の負荷の平均 44.67）で 5 秒の制限を超え、run が 49 秒で止まった。中止された `contract:typegen-check` が `client/` の下に一時ディレクトリを残したので、それを worktree の外へ移してやり直し、3 回目（11:00〜11:11）は `script-test` の既知の 1 件だけになった。
2. 曖昧だった文: 「（または PR #1129 と分担を決めたうえでの同等の memo）を足し」（PR #1132 のレビュー round 1 の must-fix）。同等の memo の置き場所が決まっていなかった。`docs/worklogs/issue-1121.md` は PR #1129 が持つことにして、この PR はこのファイルにした。
3. 仮定と解釈: レビュー担当の求める「失敗の筋の記録」は、PR の head にあればよいと解釈した。選ばなかった解釈は、PR #1129 に任せてこの PR には足さないこと。
4. 足りなかった情報・検証手段: Issue 番号を持たない PR の実装者メモの置き場所の規則。`AGENTS.md` の「Agent workflow」の既定は `docs/worklogs/issue-<N>.md` だけである。
5. 改善案: `AGENTS.md` の「Agent workflow」の「Implementer memos go in `docs/worklogs/issue-<N>.md`」に、Issue を持たない PR は日付付きの worklog にメモを置き PR 本文で明示する旨を足す。

使ったスキル: `implement-issue`（手順 5・6・8・9）、`write-pull-request`、`ja-text-communication`
