# Issue #758 の作業ログ

- 配布物の検査は、Linux では AppImage を展開した中身を見る。Windows と macOS では、インストーラーに詰める前のフォルダを見る。NSIS と dmg を展開する道具を OS ごとに足すより、CI（#759）で実際に作れるようになってから決めるほうがよいと判断した。どちらも、最後のビルドが記録したものだけを検査する（`client/apps/desktop/packaging/sums.ts`）。
- 手元で作って確かめたのは Linux の x64 だけ。Windows と macOS の設定は、作っても起動してもいない。
- `app.pelway.desktop` をアプリの ID にした。リポジトリに決まった ID もドメインも無かったため、アプリの画面の Origin（`pelway://app`）に合わせた。配り始めた後に変えると別のアプリとして扱われるので、変えるなら最初の配布の前にする。
- AppImage の道具は、electron-builder の既定の古い版ではなく 1.0.3 にした。既定の版の AppImage は、起動に libfuse2 が要る。
- 試しの版を既定の系統にした。本番の版は、系統を明示したときだけ作る。
- electron-builder の AppImage は、ユーザー名前空間を使えない Linux で `--no-sandbox` を付けて起動する。ADR 0014 は `sandbox: true` を採るので、配布版はこの引数を見つけたら理由を出して終わるようにした。起動スクリプトの差し替えや deb の配布は、この Issue では扱わない。
