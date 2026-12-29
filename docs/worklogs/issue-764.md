# Issue #764 の作業ログ

方式は hatai の決定（<https://github.com/hatai/Pelway/issues/764#issuecomment-8189536994>）の A。上限の行数を超えるので、PR を 2 つに分けた。

- 復旧の窓は、画面（renderer）ではなく OS のダイアログにした。起動に失敗する原因が画面の側にあっても出せる。
- ユーザーデータの退避は、アプリが移さず、手順とフォルダを見せて利用者に任せた。動いている間は Chromium が中のファイルを開いていて、Windows では名前を変えられない。
- 書き出しの入口は、画面の部品ではなく OS のメニューにした。画面が壊れていても使える。
- ダンプの伏せ字は長さを変えない。ダンプの中の位置の表がずれると、読めなくなる。
- 実際の Electron（Linux）で、SIGSEGV のダンプが `Crashpad/pending/` に残り、`unzip -t` で読める zip になることを確かめた。Windows と macOS では確かめていない。
