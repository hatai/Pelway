# Issue #826 の作業ログ

Slint の画面の `crates/pelway-client-ui` と、Slint のためだけにあった依存・台帳・設定・スキルを消した。

## 決めたこと

- 1 本の PR で出す。削除が pr-size の上限を超えるため必須の検査が落ち、マージは hatai が行う（#826 のコメント）。
- `.ael/system.k` から `component.client_ui` を外す。hatai の承認は #826 のコメントにある。
- Slint 版だけが使っていた文言のキー 35 個を、`client/packages/i18n/src/messages.ts` から消した。`client/scripts/i18n-check.ts` は、Slint 版の一覧（`USED_KEYS`）にあるキーを使用中と数えていて、一覧が無くなると未使用として落ちるため。画面を作るときに要れば足し直す。
- 「今日」の見出しの 2 キーは画面で使っているが、JSX の属性に直接書いていて `i18n-check.ts` が数えられなかった。型の付いた定数に移した。
- `osv-scanner.toml` と `deny.toml` の zbus の除外（#1742）も外した。依存が無くなったため。
- `scripts/tests/owned-ttf-parser-lock.test.sh` を消した。Slint の間接依存の `owned_ttf_parser` が、取り下げられた版でないことだけを見る試験で、対象の crate が無くなったため。取り下げられた版の使用は `deny.toml` の `yanked = "deny"` が落とす。
- `deny.toml` の許すライセンスから `0BSD` も外した。使うのは Slint の間接依存だけだったため。
- `Cargo.lock` から bincode（RUSTSEC-2025-0141）も消えたので、`docs/dev-environment.md` の台帳と説明から外した。
- CI の `libfontconfig1-dev` は残した（#828）。
- `scripts/tests/deny-warn-extract.test.sh` の Slint の行は、cargo-deny の出力を写した試験の入力なので残した。
- `docs/research/`・`docs/worklogs/`・`docs/technical/v0.7/` の比較の記述は、過去の検討の記録なので残した。
- 作業ログを新しく作らない既定（skill `implement-issue` の `references/memo.md`）から外れる。根拠は #826 の受け入れ条件で、範囲はこのファイルだけ。
