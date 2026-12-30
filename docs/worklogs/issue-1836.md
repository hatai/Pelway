# Issue #1836 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 非同期 API へ移すときに利用可否の確認だけを見て、Linux の PosixKeyProvider fallback が返す固定 v10 key の bytes を保存してしまう
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「Linux で PosixKeyProvider の v10 bytes なら保存を拒み、ファイルを作らない」「Linux でも秘密ストアの v11 bytes なら保存する」
- 失敗の筋: 移行で既存の `server-token.enc` の bytes を読み替えたり捨てたりして、Electron が互換を保証する同期 API 形式の暗号文を読めなくなる
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「既存ファイルの bytes を decryptStringAsync にそのまま渡して復号する」と、この作業ログの互換性の判断
- 失敗の筋: `shouldReEncrypt` を無視して鍵 rotation 後も古い鍵のファイルを残す、または再暗号化の失敗を読み出しの失敗にしてしまう
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「shouldReEncrypt が真なら読み出したトークンを今の鍵で暗号化し直す」「再暗号化が拒否されても読み出しは返し、ファイルを残す」
- 失敗の筋: 非同期化で例外・ログ・保存結果へ平文トークンが漏れる
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「保存 IPC の成功と失敗で、ログにトークンを出さない」「保存の結果とエラーにトークンを出さない」
- 失敗の筋: 再暗号化をキューの外で行い、保存・消去とファイル更新が競合する
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「保存のあとに受け付けた消去は、保存の残りを待ってからファイルを消す」と実装のキュー構造の確認

## 先行技術の比較と採用した方式

- Electron Fiddle（`packages/app/src/main/github/credentials.ts`）は、非同期 safeStorage を注入する形にし、保存時に `getSelectedStorageBackend()` が `basic_text`・`unknown` の弱い保存を拒み、読み出し時の `shouldReEncrypt` を best-effort で再暗号化する。注入する形と best-effort の再暗号化は採る。`getSelectedStorageBackend()` を主な判定に使う部分は採らない。この値は同期 OSCrypt が選んだ Linux backend で、非同期 API の provider 選択（Secret Service・Portal・Posix fallback）と一致するとは限らないため。
- stablyai/orca（`src/main/host/safe-storage-availability.ts`）は、OS の鍵が掴めない環境で safeStorage を呼ばない wrapper を作り、非同期 API の無い古い Electron では同期 API へ落とす。fail-closed の wrapper は採るが、同期 API への fallback は Electron 46 で消える方向と逆なので採らない。
- Electron 45.8.2 と Chromium の実装では、非同期暗号文の先頭に provider tag が入る。Linux の `PosixKeyProvider` は PBKDF2-HMAC-SHA1 の固定 password から作った AES128-CBC key を `v10` tag で返し、`UseForEncryption()` が真なので `isAsyncEncryptionAvailable()` だけでは fallback を拒否できない。Freedesktop Secret Service は `v11`、Secret Portal は `v12`、Windows DPAPI と macOS Keychain は `v10` を使う。したがって、この PR は Linux だけ、保存しようとして得た bytes の先頭 3 bytes が `v10` のときを固定 key fallback とみなして拒否する。

## 既存ファイルの互換性

Electron の breaking changes は、同期 API で暗号化したデータは同じ platform ごとの key store を使う `decryptStringAsync` で復号できると書いている（<https://github.com/electron/electron/blob/main/docs/breaking-changes.md>）。Electron 45.8.2 の safeStorage 仕様試験にも、同期 API で暗号化した値を `decryptStringAsync` で復号する試験と、逆方向の試験がある（<https://github.com/electron/electron/blob/v45.8.2/spec/api-safe-storage.spec.ts>）。ただしレビューで確かめたとおり、この記述は Linux の全 backend に当てはまらない。環境ごとの判断は次のとおり。

- Windows・macOS: 同期 API と非同期 API は同じ OS の鍵の仕組みを使う。OS の鍵が残っている環境では読み出せる見込み。
- Linux の libsecret / Secret Service: 通常は読み出せる見込み。同期 API と非同期 API はどちらも application 属性にアプリ名を使う。ただし同期 API の libsecret 検索は全 collection を対象にし（<https://gnome.pages.gitlab.gnome.org/libsecret/method.Service.search_sync.html>）、非同期 API は default collection を読む（<https://github.com/chromium/chromium/blob/main/components/os_crypt/async/browser/freedesktop_secret_key_provider.cc>）。利用者が鍵の item を default collection の外へ移した場合は、同期 API で読めた鍵を非同期 API が見つけられない。
- Linux の KWallet: 読み出せない。同期 API は `Chromium Keys` / `Chromium Safe Storage` を使い、非同期 API は `<アプリ名> Keys` / `<アプリ名> Safe Storage` を使う。どちらの暗号文も `v11` tag だが鍵が違うため、`decryptStringAsync` は同期 API が書いた bytes を復号できない。上流にも未解決の報告がある（<https://github.com/electron/electron/issues/55760>）。根拠は Electron 45.8.2 の `revert_oscrypt_remove_sync_backend.patch`、`browser_process_impl.cc`、`refactor_allow_customizing_config_in_freedesktopsecretkeyprovider.patch`。

したがって、既存の `server-token.enc` は環境によって読み出せるとは限らないと判断する。KDE と、Secret Service の鍵が default collection に無い環境では、読み出しは不明な失敗になり、トークンの再入力が要る。keyring が消えた・鍵が一時的に開かない・ファイルが壊れた場合も復号できず、この判断の対象外。

同期 API へ一時的に戻って読み、非同期 API で書き直す移行は入れない。デスクトップの Release はまだ無く、head の画面から `saveServerToken` を呼ぶ経路も無いので、実利用者の既存ファイルを移す必要は今は発生しない。同期 API への依存を残すと Electron 46 へ上げる目的に反する。将来、同期 API で書いた実利用者のファイルができる Release を出すときは、Electron 46 へ上げる前に移行を別途扱う。

単体試験は Electron を起動しないため OS の鍵そのものは確かめられない。ファイルから読んだ bytes を変えずに `decryptStringAsync` へ渡し、fake の暗号化形式で復号できることを「既存ファイルの bytes を decryptStringAsync にそのまま渡して復号する」で確かめる。この試験は OS backend 間の互換性を示すものではない。

`shouldReEncrypt` の扱いは、読み出した平文を `encryptStringAsync` で現在の鍵へ暗号化し直し、atomic に同じファイルへ書き戻す方式にした。Electron 45.8.2 の型定義と文書には「`decryptStringAsync` をもう一度呼ぶ」とあるが、Chromium の `Encryptor::DecryptFlags` は「re-encrypted with a call to Encrypt」と説明しており、文書側は誤記と判断した。再暗号化が失敗したとき、または Linux で再暗号化結果が固定 key の `v10` だったときは、読み出したトークンを返し、ファイルは変えない。KWallet のように復号そのものが失敗する既存ファイルでは `shouldReEncrypt` が返らないので、この再暗号化は移行の手段にならない。

## 実装中の記録（round 1）

- 赤（実装前）: `cd client && bun test apps/desktop/src/main/server-token.test.ts` は exit 1。非同期 mock に同期 API が無く、`safeStorage.isEncryptionAvailable is not a function` で保存・読み出しの試験が失敗した。実装を書いたあとに追加した Linux 以外の v10 の試験も含め、`scripts/red-check origin/main --keep client/apps/desktop/src/main/server-token.test.ts -- bash -c '... bun test apps/desktop/src/main/server-token.test.ts'` は exit 1 で、同じ同期 API 欠如で失敗した。
- 実装: `SafeStorageLike` を `isAsyncEncryptionAvailable`・`encryptStringAsync`・`decryptStringAsync` に置き換えた。保存では利用可否・暗号化の失敗・空 bytes・Linux の固定 key `v10` を拒否し、ファイルを作らない。読み出しでは bytes をそのまま復号へ渡し、`shouldReEncrypt` のときだけ同じキューの内側で best-effort の再暗号化を行う。
- 緑（単体試験）: `cd client && bun test apps/desktop/src/main/server-token.test.ts` は exit 0、23 pass / 0 fail。`cd client && bun test apps/desktop/src/main/index.test.ts` も exit 0、16 pass / 0 fail。
- 緑（同期 API の不使用）: `rg 'isEncryptionAvailable|encryptString\(|decryptString\(' client/apps/desktop/src/main/server-token.ts` は一致なし。
- 緑（整形・型・lint）: `cd client && bun fmt --check` は exit 0、`bun check` は exit 0。`node scripts/canary-bun.ts lint` は exit 0。lint 出力には既存の warning が残るが、この差分の server-token に関する warning は無い。
- verify: `mise run verify` は exit 0（mode=targeted, checks=hk-check,typos-check,doc-links-check,media-dirs-check,client:verify,script-test）。

## 実装中の記録（round 2）

- レビュー: Claude と Codex の 1 回目は、既存ファイルの互換性の判断が Linux KWallet で成り立たないことを指摘した。Electron 45.8.2 の patch と上流 Issue を確かめ、作業ログの結論を環境ごとに直した。
- 分類: 互換性の記述の誤りは受け入れ条件を満たさないのでこの PR で直す。同期 API へ戻す移行と実 OS keyring を使う回帰試験は、現在の Release と利用経路が無く、同期 API への依存を残すため、この PR では入れないと判断した。
- 試験: 既存ファイルの試験が固定の平文を返すだけにならないよう、fake の暗号化形式で往復する bytes を使うように直した。

## 失敗の筋（最終）

- 失敗の筋: 非同期 API へ移すときに利用可否の確認だけを見て、Linux の PosixKeyProvider fallback が返す固定 v10 key の bytes を保存してしまう
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「Linux で PosixKeyProvider の v10 bytes なら保存を拒み、ファイルを作らない」「Linux でも秘密ストアの v11 bytes なら保存する」「Linux 以外では v10 bytes を保存する」
- 失敗の筋: 移行で既存の `server-token.enc` の bytes を読み替えたり捨てたりして、Electron が互換を保証する同期 API 形式の暗号文を読めなくなる
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「既存ファイルの bytes を decryptStringAsync にそのまま渡して復号する」と、この作業ログの互換性の判断
- 失敗の筋: `shouldReEncrypt` を無視して鍵 rotation 後も古い鍵のファイルを残す、または再暗号化の失敗を読み出しの失敗にしてしまう
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「shouldReEncrypt が真なら読み出したトークンを今の鍵で暗号化し直す」「再暗号化が拒否されても読み出しは返し、ファイルを残す」「再暗号化の例外は読み出しを失敗させない」
- 失敗の筋: 非同期化で例外・ログ・保存結果へ平文トークンが漏れる
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「保存 IPC の成功と失敗で、ログにトークンを出さない」「保存の結果とエラーにトークンを出さない」
- 失敗の筋: 再暗号化をキューの外で行い、保存・消去とファイル更新が競合する
  確かめ方: `cd client && bun test apps/desktop/src/main/server-token.test.ts` の「保存のあとに受け付けた消去は、保存の残りを待ってからファイルを消す」と実装のキュー構造の確認
