# Issue #757 の作業ログ

`mise run client:dev` でローカルの Pelway サーバーと Electron の開発版を一緒に起動する。

## 決めたこと

- サーバーは `pitchfork.toml` の常駐プロセスにせず、起動スクリプトの子プロセスにした。Issue の関連情報と ADR 0014 の案は `pitchfork.toml` を挙げていたが、`client:dev` と一緒に止める受け入れ条件では常駐させるものが無い。`pelway-demo-server` は標準入力の EOF で終わるので、その口をスクリプトが握れば、強制終了でも残らない。pitchfork の管理下では、`client:dev` が強制終了されると止める人がいない。
- `connect-src` の絞り込みは、main が応答のヘッダーで行う。ポートが起動ごとに変わりうるので、静的な `<meta>` だけでは 1 つのオリジンに絞れない。`<meta>` は `http://127.0.0.1:*` に広げて残した。CSP は重ねると両方を満たす通信だけが通るので、実際に通るのは接続先 1 つになる。ヘッダーが付かない不具合があっても loopback の外には出ない。

## 途中で見つけたこと

- まっさらな checkout の `client:dev` は、この変更の前から `Electron uninstall` で失敗していた。electron-vite は Electron の本体の有無だけを見て、`electron` パッケージの自動取得を通らない。`client:dev` の先頭で `electron/install.js` を実行するようにした。
- Vite は既定のポートが使用中だと別のポートへ移る。Origin が変わってサーバーの CORS に拒まれ、画面は出るのにつながらないので、移らずに失敗させる設定にした。

## 確かめていないこと

- Windows ネイティブと macOS での起動と終了。Windows の手順と実機の確認は #824 で扱う。
