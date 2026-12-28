# Issue #775 の作業ログ

## 決めたこと

- openbot からは、秘密めいた環境変数を消し、HOME・TZ・LANG を固定するという考え方だけを使った。コードは読まず、写していない（ADR 0014）。
- `process.env` を書き換えるだけでは足りなかった。bun 1.5.0 の `Bun.spawn` は `env` を省くと起動時の環境を子に渡し、`os.homedir()` は起動時の HOME を返す。前処理でこの 2 つも差し替えた。
- 一時 HOME は `bun test` の 1 回ごとに 1 つにした。受け入れ条件はファイルごとの HOME を求めておらず、bun の前処理は 1 回の実行につき 1 度しか走らない。
- `PELWAY_*` も消す。`PELWAY_SERVER_URL` と `PELWAY_CLIENT_DEBUG` を設定した端末では、`client/scripts/dev.test.ts` の試験が落ちた。

## 残っていること

- Worker は起動時の環境を受け取る。前処理では塞げず、いまの試験は Worker を使っていない。
- Windows と macOS では動かしていない。
