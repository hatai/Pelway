# Issue #773 の作業ログ

## 決めたこと

- openbot からは、全部のワークスペースを検査し、除外ごとに理由を書くという考え方だけを使った。設定は読まず、写していない（ADR 0014）。
- knip は 6.57.0 にした。最新の 6.58.0 は公開から 7 日経っておらず、`minimumReleaseAge` で入らない。
- 包みの入口（`index.ts`）の export も検査する。`packages/core` は `export *` で全部を出しているので、入口を除く既定のままでは、`core` に使わない export を足しても通ってしまう。
- knip が `package.json` や道具の設定から自分で見つける入口は、`entry` にも書かないと未使用の export を報告しない。`scripts/canary-bun.ts` などが漏れていたので、全部の `.ts`・`.tsx` に未使用の export を足して洗い出し、`entry` に書いた。
- 見つかった未使用の export と型の再 export は、除外せずに消すか `export` を外した。動作は変えていない。
- Rust の契約型の写しは除外した。`scripts/tests/contract-typegen.test.sh` が全部の型の公開を求めていて、画面が使うかどうかとは別に決まるため。

## 残っていること

- `client/package.json` にある依存（`octane` など）は、包みの `package.json` に書き忘れても見つからない。knip は上の階層の記載も認める。`--strict` は認めないが、試験と開発用の依存を見なくなり、今の構成では誤検出が多く使えない。
- 試験だけが使う export は見つからない。
- `index.html` が読む `apps/desktop/src/renderer/main.tsx` の未使用の export は、`entry` に書いても見つからない。
