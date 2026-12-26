# Issue #777 の作業ログ

## 選んだ形

- ポートは固定せず、Chromium に空きポートを選ばせ、ユーザーデータの `DevToolsActivePort` から読む。複数の worktree で同時に動かしても衝突せず、記録に起動ごとの ID が入るので、前の起動の残りからほかのプログラムにつながることも無い。
- 開発版でも `PELWAY_CLIENT_DEBUG=1` のときだけ開く。`.agents/skills/verify-pelway/references/command-surface.md` の「既定の dev 起動に常時開ける設計にはしない」に合わせた。
- パッケージにした版では、開かないだけでなく、起動引数の `--remote-debugging-port` と `--remote-debugging-pipe` も消す。Electron は引数だけでポートを開くためである。
- openbot からは、読み取りと操作を分けて明示のフラグを求める考え方だけを使った（ADR 0014）。録画は Issue の受け入れ条件に無いので作っていない。

## 確かめたこと

- WSLg で開発版を起動し、文言の取得、撮影、`--write` 無しの拒否、入力と投稿を通した。待ち受けは 127.0.0.1 だけだった。
- Electron の実行ファイルの名前を変えて `app.isPackaged` を真にし、ビルドした画面を載せて `--remote-debugging-port` 付きで起動した。待ち受けは無かった。引数を消す行だけを外すと待ち受けが出た。

## 確かめていないこと

- 本物の配布物（インストーラーで作る版）、Windows、macOS での動作。
- main の Node inspector（`--inspect`）。CDP のデバッグポートとは別の口で、この変更では扱っていない。
