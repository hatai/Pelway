# Issue #769 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 宣言した invoke チャンネルに main のハンドラが無い、または同じチャンネルに重ねて登録されても検査が通る
  確かめ方: `client/apps/desktop/src/main/index.test.ts` の「宣言した invoke チャンネルそれぞれに main のハンドラがちょうど 1 つある」を `cd client && bun test apps/desktop/src/main/index.test.ts` で実行する。実装後にハンドラをわざと消した形と重ねた形でも `bun check` か `bun test` が失敗することを確かめる
- 失敗の筋: `IPC_INVOKE_CHANNELS` に同じチャンネルが重なって宣言され、重複登録を宣言どおりと誤認する
  確かめ方: `client/apps/desktop/src/main/index.test.ts` で宣言の重複が無いことを確かめる。宣言したチャンネルごとの登録を 1 回ずつ行う仕組みは `client/apps/desktop/src/main/ipc-registration.test.ts` で確かめる
- 失敗の筋: ビルドした preload が `electron` 以外を `require` する、または動的 import を残し、sandbox で読めない
  確かめ方: `client/scripts/verify-preload-bundle.test.ts` の拒否 fixture と、ビルドした `apps/desktop/out/preload/index.cjs` に対する `bun scripts/verify-preload-bundle.ts` の exit 0 を確かめる
- 失敗の筋: ビルドした preload が `invoke`/`on` 以外の橋を出す、片方を欠く、または宣言したグローバル以外に出す
  確かめ方: 同じ verifier の fixture で失敗を確かめ、実ビルドでは `BRIDGE_GLOBAL` に `invoke` と `on` だけが出ることを確かめる
- 失敗の筋: preload バンドルの検査が `mise run verify` から外れ、バンドルだけ壊れる
  確かめ方: `client/scripts/verify-preload-bundle.test.ts` で `mise.toml` の `client:verify` が desktop のビルドと verifier を実行することを確かめ、`mise run verify` が exit 0 で終わることを確かめる
- 失敗の筋: 作業ログ `docs/worklogs/issue-769.md` が無い
  確かめ方: `test -f docs/worklogs/issue-769.md`
- 失敗の筋: PR がレビューとマージまで届かない
  確かめ方: PR の `merged` が true

## 検証の記録

- 最初の red: `cd client && bun test apps/desktop/verify-preload-bundle.test.ts apps/desktop/src/main/index.test.ts apps/desktop/src/main/ipc-registration.test.ts` は exit 1（15 pass, 3 fail, 2 errors）。`verify-preload-bundle` と `ipc-registration` が無く、チャンネル網羅の試験も失敗した。
- `client:verify` への組み込み前の red: `cd client && bun test scripts/verify-preload-bundle.test.ts` は exit 1。`client:verify` に desktop のビルドが無かった。
- 実装後の green: `cd client && bun test apps/desktop/src/main/server-token.test.ts apps/desktop/src/main/index.test.ts apps/desktop/src/main/ipc-registration.test.ts scripts/verify-preload-bundle.test.ts` は exit 0（38 pass, 0 fail）。
- 欠落させた形の確認: `start-main.ts` から `OPEN_LINK_CHANNEL` の登録を外すと `cd client && bun check` は exit 1。`TS2741: Property '"app:open-link"' is missing` になった。
- 重ねた形の確認: `SERVER_CONFIG_CHANNEL` の登録を 2 回呼ぶ形にすると `cd client && bun test apps/desktop/src/main/index.test.ts` は exit 1。登録済みチャンネルに `app:server-config` が 2 回出た。
- 実ビルドの確認: `cd client/apps/desktop && node node_modules/electron-vite/bin/electron-vite.js build` は exit 0。続く `cd client && bun scripts/verify-preload-bundle.ts` も exit 0 で、実際の `apps/desktop/out/preload/index.cjs` が `electron` だけを require し、`invoke`/`on` だけを出した。
- `mise run client:verify` は exit 0。ログに desktop のビルドと `preload bundle: ... は electron だけを require し、invoke/on だけを出す` の行が出た。
