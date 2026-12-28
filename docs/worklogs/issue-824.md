# Issue #824 の作業ログ

Windows ネイティブで開発版を起動する手順と、実機での確認項目を `docs/testing/windows-client-dev.md` に置いた。

## 決めたこと

- 台本の「判断と決定」（#821）と「担当変更と引き継ぎ欄」（#823）は画面が無いので、確認項目には入れたうえで、画面ができるまで合格にしないと書いた。
- Node・bun・Rust は個別に入れず、mise に任せる。版を `mise.toml` だけで決めるため。
- 作業ログを新しく作らない既定（skill `implement-issue` の `references/memo.md`）から外れる。根拠は、hatai が `ready-for-agent` を付けた Issue #824 の受け入れ条件「作業ログが `docs/worklogs/issue-824.md` にある」。範囲はこのファイルだけ。

## Windows での試行

2026-12-27 に、hatai の Windows（10.0.26300、git・mise・Node・bun・Rust は無く、Visual Studio Build Tools 2022 はある）で、main の `e7c11658b` を一時フォルダーに置いて試した。mise 2026.12.17 は zip 版を使い、PATH やシステムの設定は変えていない。

| 試したこと | 結果 |
|---|---|
| `mise trust`、`mise run client:bootstrap`（道具の導入を含む） | exit 0、111 秒 |
| `mise install`（導入済みの状態） | exit 0 |
| `cargo build -p pelway-http --bin pelway-demo-server` | exit 0、132 秒 |
| Electron の本体の取得（`install.js`） | exit 0、42 秒 |
| `mise run client:dev`。Electron の代わりに、API と画面を取得して終わる実行ファイルを `ELECTRON_EXEC_PATH` で渡した | exit 0。API は開発版の Origin で 200、画面も 200。サーバーは残らない |
| `client:dev` の実行中に `mise run client:stop` | exit 0。サーバーは残らない |

試行で作ったフォルダーは消した。

## 確かめていないこと

- Electron の窓の表示、Microsoft IME、台本の通し。実機の操作は hatai が行い、#535 に記録する。
- winget での git・mise・Build Tools の導入と、Git for Windows での clone。winget に 3 つの ID があることだけを確かめ、clone は WSL の git で行った。
- fnox で LLM のキーを渡す起動。
