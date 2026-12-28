# Issue #827 の作業ログ

TypeScript に移し終えた `crates/pelway-client-core` の Rust 版を消した。

## 決めたこと

- #828 と 1 本の PR で出す。どちらも Slint の片付けで、合わせても pr-size の上限に収まるため。
- `.ael/system.k` から `component.client_core` を外す。hatai の承認は #827 のコメントにある。
- 変異検査の対象は `pelway-contract` だけになる。承認カードの状態機械は TypeScript にあり、cargo-mutants では変異させられない。TypeScript 側の変異検査は #827 の対象外。
- `docs/technical/v0.7/` と `docs/worklogs/` の記述は、過去の検討の記録なので残した。
- 作業ログを新しく作らない既定（skill `implement-issue` の `references/memo.md`）から外れる。根拠は #827 の受け入れ条件で、範囲はこのファイルだけ。
