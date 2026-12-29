# Issue #772 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 規則が負例を拒否しない、または正例まで拒否する
  確かめ方: `cd client && bun test scripts/test-hygiene.test.ts`。`scripts/test-hygiene-fixtures/*.fixture` の `// flag` の行番号と lint の診断行が一致する。
- 失敗の筋: lint を通すために直した既存試験が、振る舞いの確認を失う
  確かめ方: `cd client && bun test`。主に `apps/desktop/src/main/index.test.ts`・`packages/ui/src/components.test.tsx`・`apps/desktop/src/renderer/thread.test.tsx`・`apps/desktop/src/renderer/App.test.tsx`・`packages/core/src/live.test.ts`・`scripts/type-ratchet.test.ts`。
- 失敗の筋: `mock.module` を外すための依存注入の切り分けが、main の起動時の CSP・IPC・権限の振る舞いを変える
  確かめ方: `cd client && bun test apps/desktop/src/main/index.test.ts`。
- 失敗の筋: 規則の一覧と理由が文書に無い、または lint の対象外と実装が食い違う
  確かめ方: `client/README.md` の「試験の書き方の lint」を読み、規則名が `client/bunfig.toml` と fixture の一覧に対応することを確かめる。
- 失敗の筋: fixture 自身が lint 対象になり、意図した違反で `bun run lint` が失敗する
  確かめ方: `cd client && node scripts/canary-bun.ts lint` が exit 0。

## 実装中の記録（round 1）

- 赤: 規則を入れる前の `cd client && bun test scripts/test-hygiene.test.ts` は exit 1。7 規則とも lint の exit code が 0 で、負例を拒否しなかった。fixture の一覧だけは通った。
- 方式の確かめ: `bun lint` の `no-restricted-syntax` だけでは、await の内側の形や試験コールバックの内側かを表しにくい。小さい plugin で `node.parent` を読めることを probe で確かめたため、GritQL を写さず、Pelway 側に ESLint 形の規則を書いた。
- 緑（fixture）: 正例と負例を分けた後の `cd client && bun test scripts/test-hygiene.test.ts` は exit 0。15 pass・0 fail。正例では診断が無く、負例では `// flag` の行だけに診断が出た。
- 既存試験の抵触: 最初の lint では `mock.module` 1 件、固定時間の待ち 2 件、クラスセレクター 31 件が出た。`toHaveClass`・`*ByTestId`・スナップショットの既存の使用は無かった。
- main の切り分け: `apps/desktop/src/main/index.ts` にあった起動手順を `start-main.ts` に移し、electron の実体と環境変数を引数で渡す形にした。`index.ts` は実体を渡すだけ、試験は構造が同じ偽物を渡す。`cd client && bun test apps/desktop/src/main/index.test.ts` は exit 0。
- 固定時間の待ち: `live.test.ts` は応答を止める明示の Promise に、`App.test.tsx` は実行中の polling の Promise に替えた。wall clock の 10ms・20ms は残っていない。
- クラスセレクター: 操作・role・名前・状態で見つける形に直した。形そのものの確認は、既存のストーリーと VRT に任せる単体試験から外した。CSS 変数との結線を対象にする `toasts.test.tsx` だけは `getComputedStyle` を残し、要素の見つけ方だけ role に替えた。
- type-ratchet: `scripts/test-hygiene.ts` の index signature への property access で悪化したため、文字列・数値を読むヘルパー経由にした。`index.ts` では `process.env` の property access が減ったので `client/type-ratchet-baseline.json` を改善へ更新した。
- knip: `bunfig.toml` から読む plugin は import としてたどれないため、入口と default export の除外理由を `client/knip.jsonc` に書いた。
- 緑（client）: `mise run client:verify` は exit 0。lint は 0 error・11 warning（既存の warning）、型検査は 423 ファイルで error 無し、`bun test` は 927 pass・0 fail、Storybook の build は成功。

## 実装中の記録（round 2）

- レビュー 1 回目で、テンプレートリテラルのクラスセレクター、分割代入した `*ByTestId`、ブロック本体の中の固定時間タイマーを通すことを指摘された。3 件を 1 つの入力にして確かめると lint は exit 0 だった。
- 赤: 指摘に合わせて正例と負例を足した後の `cd client && bun test scripts/test-hygiene.test.ts` は exit 1 で、3 規則の負例が `// flag` の行を逃した。
- 緑: 文字列の評価は既存の `scripts/source-ast.ts` の `staticStringText` にそろえ、`*ByTestId` は直接呼び出しも対象にし、Promise に渡す関数の中は `parent` をたどらない走査で固定時間タイマーを探すようにした。同じ試験は exit 0 で 15 pass・0 fail。
- 疑似送信の承認カードの試験には、「国内限定の外」とその説明が出ないことを翻訳済みの表示文で足した。`cd client && bun test apps/desktop/src/renderer/approval.test.tsx` は exit 0 で 44 pass・0 fail。

## 実装中の記録（round 3）

- レビュー 2 回目で、失敗時の期限を置いた Promise を固定時間の待ちと誤検知することを指摘された。指摘の形を正例に足した後の `cd client && bun test scripts/test-hygiene.test.ts` は exit 1 で、正例が拒否された。
- 緑: Promise を成功させる名前と、その名前へ代入した別名を集め、タイマーがその名前を呼ぶ、またはコールバックの中でその名前を使う場合だけを待ちとして扱うようにした。同じ試験は exit 0 で 15 pass・0 fail。失敗時の期限だけを置く入力は lint が exit 0、別名や成功させる関数を経由して固定時間に解決する入力は exit 1 だった。README の対象も「Promise を成功させる」待ちと書きそろえた。

## 実装中の記録（main の取り込み後）

- a510798d で main を取り込んだ際、main に後から入った 2 件のクラスセレクターが今回の規則に抵触した。`decision.test.tsx` は空の読み上げ領域を role で探し、`dialog.test.tsx` は説明を `group` role と名前で探す形に替わった。
- その修正では `expect(region).toBeDefined()` が型を絞らず、`client:type-ratchet` が `TS18048` を悪化として拒否した。領域が無ければ例外で失敗させる形に直し、`cd client && node scripts/type-ratchet.ts` は exit 0、`bun test apps/desktop/src/renderer/decision.test.tsx` は 19 pass・0 fail、`bun test packages/ui/src/dialog.test.tsx` は 4 pass・0 fail だった。
- main の読み上げ領域も `role="status"` を持つため、接続状態を 1 件だけ探す query が複数一致で失敗した。`App.test.tsx` と `list-status.test.tsx` は、接続状態の文字から最も近い `role="status"` を確かめる形に直した。`bun test apps/desktop/src/renderer/App.test.tsx` は 17 pass・0 fail、`bun test packages/ui/src/features/conversation/list-status.test.tsx` は 17 pass・0 fail だった。

## openbot の 22 規則への対応

PolyForm Noncommercial の制約があるためコードは写さず、規則の意図だけを比較した。Issue の未決事項に従い、今回の採否は次のとおりである。

| openbot の規則 | 今回の扱い | 理由 |
| --- | --- | --- |
| `no-snapshot-tests` | 採用 | Issue の例にあり、写しでは振る舞いを示せない |
| `no-class-assertions` | 採用 | Issue の例にあり、CSS クラスは利用者の契約ではない |
| `no-class-selector-queries` | 採用 | Issue の例にあり、クラス名や DOM の入れ子への結合を断つ |
| `no-inner-html-assertions` | 採用 | 背景に例としてあり、HTML の写しは実装の詳細である |
| `no-testid-queries` | 採用 | 背景に例としてあり、試験だけの id は利用者の見つけ方を示さない |
| `no-sleep-in-tests` | 採用 | Issue の例にあり、実時計への依存は不調と低速化を招く |
| `no-module-mocking` | 採用 | Issue の例にあり、依存注入と境界を守る偽物に替えられる |
| `no-active-element-assertions` | 見送り | Pelway ではフォーカスの移動が明示の受け入れ条件になっている。happy-dom で焦点を読む実用的な代替が無く、今回の例にも無い |
| `no-dom-containment-assertions` | 見送り | カードが会話の `log` に入ることのように、意味のある包含を確かめる既存試験がある。代替となる支援技術に沿った問い方を決める必要がある |
| `no-dom-traversal-assertions` | 見送り | 全件の置き換えには部品の意味づけの見直しが要る。今回はクラスセレクターだけを先に断つ |
| `no-icon-query-assertions` | 見送り | Pelway の client には openbot の想定する icon 問い合わせの体系が無い |
| `no-style-assertions` | 見送り | `toasts.test.tsx` の CSS 変数との結線は現在の VRT では置き換えられない。単に消すと確かめ方を弱める |
| `no-title-copy-assertions` | 見送り | `title` に出す URL のように、利用者へ見せる写しそのものを確かめる既存試験がある。今回の例には無い |
| `no-cleanup-in-effect-callbacks` | 対象外 | Solid の store/effect 向けで、Pelway の Octane/React 形の hooks にそのままは当たらない |
| `no-collections-in-stores` | 対象外 | Solid の store 向けで、Pelway の client には対応する仕組みが無い |
| `no-raw-sqlite-transaction` | 対象外 | client の試験の書き方ではなく、openbot 側の SQLite 利用に結び付く規則である |
| `no-known-value-widening` | 見送り | 型の広がりの規則で、振る舞いを確かめない client 試験の lint とは別の設計が要る |
| `no-object-parameters` | 見送り | 関数の引数設計の規則で、試験の写し・実装の詳細を止める今回の範囲を超える |
| `no-reflect-escapes` | 見送り | `Reflect` の型の逃げ方に関する規則で、client 試験の今回の目的とは別である |
| `no-unknown-returns` | 見送り | 型の穴の規則で、type-ratchet との重なりと適用範囲を別に決める必要がある |
| `no-unknown-type-aliases` | 見送り | 同上 |
| `no-unsafe-dictionary-type` | 見送り | 同上 |

## 失敗の筋（最終）

- 規則が負例を拒否しない、または正例まで拒否する。`scripts/test-hygiene.test.ts` が正例の exit 0・負例の診断行を固定する。
- lint を通すために直した既存試験が振る舞いの確認を失う。`mise run client:verify` の 927 件の試験で確かめる。
- main の起動時の CSP・IPC・権限の振る舞いを依存注入の切り分けが変える。`apps/desktop/src/main/index.test.ts` が CSP、IPC、権限、読み込み先、デバッグポートを確かめる。
- 規則の一覧と lint 対象が食い違う。`client/README.md` の規則名、`client/bunfig.toml` の override、fixture の名前を突き合わせる。
- fixture 自身が lint 対象になり、`bun run lint` が常に失敗する。`ignorePatterns` と `.ts` を付けない fixture の拡張子で外し、`mise run client:verify` の lint で確かめる。
