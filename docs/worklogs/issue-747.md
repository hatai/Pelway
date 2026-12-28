# Issue #747 の作業ログ

- 起動の判定: `client/scripts/canary-bun.ts` は、`import.meta.main` が `undefined` の処理系では例外を投げて終わる。直接動かされたかをパスの比較で判定する方式は採らなかった。リンクや拡張子の扱いで比較が外れると、同じ「lint をせずに成功で終わる」穴が残るため。この例外は、その処理系で import しただけでも出る。
- 起動の試験: `import.meta.main` を持たない Node を試験の環境に求めず、写したスクリプトの先頭で `import.meta.main` を消して再現する。
- `bun` の包みが無いときの試験: 1 つの木で包みを消して前後を比べると、Bun が解決の結果を覚えていて、消した後も本体が返る。包みのある木と無い木を分けて確かめる。
- 残したもの: `client/scripts/type-ratchet.ts`、`client/scripts/ui-text-check.ts`、`client/packages/tokens/src/write-themes-css.ts` も `if (import.meta.main)` で起動する。Issue の対象外なので変えていない。
