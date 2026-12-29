# Issue #770 の作業ログ

- 置き場所: 模擬は `client/apps/desktop/src/renderer/preview/mock-bridge.ts` に置いた。`packages/ui` は橋も `@octanejs/electron` も読めない（ADR 0014 の依存の向き）ので、カタログの側には置けない。
- 決まりの変更: ADR 0014 と `client/README.md` は、画面を別の変更に分けるとき、模擬も画面と一緒に後で足してよいとしていた。Issue の受け入れ条件（宣言にあって模擬に無いチャンネルがあると失敗する試験）と両立しないので、模擬は宣言と同じ変更で足す、に直した。
- 試験の置き換え: 画面の試験がファイルごとに書いていた橋の模擬を `installMockBridge` に替えた。前の模擬は、どのチャンネルにも接続先を返すものが多かった。
- 残したもの: `client/apps/desktop/e2e/fixtures.ts` のブラウザ用の橋は、関数を文字列にしてブラウザへ渡すので、この模擬を読み込めない。
