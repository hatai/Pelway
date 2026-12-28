# Issue #825 の作業ログ

検証用の `crates/dev-client-probe` を消した。前提の #751 は閉じていて、ts-rs の書き出しは `pelway-contract` にある。

## 決めたこと

- Issue が挙げた設定のほかに、crate を指していた現行の文書も直した: `docs/agents/review/client-ui.md` の `paths`、`docs/dev-environment.md` の Semgrep の台帳、ADR 0014 の構成図、技術仕様の出典の台帳。
- `docs/research/slint-tauri-client-measurements.md` は測定の記録なので残し、再現手順に crate を含むコミットを書いた。
- `scripts/tests/deny-warn-extract.test.sh` の `pelway-dev-client-probe` は、cargo-deny の出力を写した試験の入力なので残した。
- `deny.toml` の slint の台帳は、`pelway-client-ui` が slint に依存しているので残した（#826 で外す）。
- 作業ログを新しく作らない既定（skill `implement-issue` の `references/memo.md`）から外れる。根拠は、hatai が `ready-for-agent` を付けた Issue #825 の受け入れ条件「作業ログが `docs/worklogs/issue-<この Issue の番号>.md` にある」。範囲はこのファイルだけ。
