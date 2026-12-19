# verify-pelway の駆動面調査

- 確認日: 2026-12-10。Issue #1116 の調査結果。実測した基点は `1230162f1f126e1fc94750a196fc351cdf257782`。
- 範囲: Pelway のデスクトップ（Electron）を CDP などで駆動できるか、検証スキルの骨格に必要な制約、先行実装の比較。機能マップの作成と自動化の実装は対象外。
- 判定の区分: 「実測」と「一次資料」は事実、「採用判断のたたき台」は調査者の提案。最終の採用決定は hatai が行う。

## 1. 結論

1. **CDP で駆動できる。** 調査時点の main の本番ビルド（`electron-vite build` の出力）を、run 専用の `--user-data-dir` と `--remote-debugging-port` で起動すると、`pelway://app/index.html` の page target が現れた。loopback から CDP の WebSocket に接続し、`Input.dispatchMouseEvent` のクリックを renderer に通し、`Runtime.evaluate` で本文と probe 用の count を読み、`Page.captureScreenshot` で 11,443 バイトの PNG を取れた（実測は 3 節）。
2. **raw CDP は可能だが、第一候補にはしない。** CDP は入力・DOM・スクリーンショットを直接出せる一方、WebSocket 接続、target 管理、待機、座標計算、再試行、証拠収集を Pelway 側で育てる必要がある。Playwright Electron は `_electron.launch`、`firstWindow`、Locator、スクリーンショット、main process への `evaluate` を公式に持ち、ADR 0014 と Issue #762 の方向とも揃う。
3. **推奨する自動化の深さは段階的である。** 業務ロジックと HTTP 契約は既存の API 駆動を主証拠に残し、UI は主要な利用者の流れだけを実ブラウザ相当の Electron で証明する。OS ネイティブのメニュー・ダイアログ・IME・実際の読み上げ・ピクセル一致は初期の自動化範囲に入れない。
4. **調査時点の main では UI の業務流れを証明できない。** 画面は土台表示だけで、サーバーとの同時起動は #757、通信結線は #333、Electron からデモサーバーへの接続は #817 が未マージである。したがって、現段階で作れるのは駆動面の骨格と制約の記録までである。
5. **CDP を使う場合でも実験用の裏口を作らない。** remote debugging port は loopback に限定する設計にし、検証専用の user data dir と run-id で隔離する。本物の利用者プロファイルや永続ログイン状態へ接続してはいけない。今回の probe は loopback への接続を確認したが、listen address そのものは記録していない。正式な検証では起動後に確認する。

## 2. 前提となる現状

- クライアントは Electron + Octane。UI ライブラリは使わず、表示は HTML/CSS + Octane、ウィンドウ・OS 統合・配布は Electron、業務ロジックとサーバーは Rust という分担が ADR 0014 に書かれている [ADR 0014]。
- `client/README.md` は bootstrap、dev、verify の入口を持つ [client README]。依存版は `client/package.json` の catalog にまとめられ、Electron 45.3.0、electron-vite 6.0.0、Vite 8.3.8、Octane 0.25.0 である [client package]。
- `features/client-ui.md` は現時点で、利用者の道筋は失敗で、Electron の開発版の土台の起動だけを別途確かめられると書く [client-ui feature]。`docs/client-ui-testing.md` も bun/happy-dom の試験が実 Chromium・OS 統合・IME・focus・accessibility・窓の挙動を証明しないと明示する [client UI testing]。
- Issue #762 は Playwright Electron で偽サーバーにつなぐ E2E を求めているが、まだ open。したがって #1116 はその実装を先取りせず、検証スキル側の設計と制約を揃える位置づけである。

## 3. 実測: 調査時点の main を CDP で駆動する

実測環境は WSL2/Linux のこの作業用 worktree。`mise run client:bootstrap` は成功した。`client/bunfig.toml` の `ignoreScripts = true` と `client/package.json` の空の `trustedDependencies` により、bun は Electron の postinstall を走らせない。これは `client/README.md` が「Electron の本体は初めて起動したときに取ってくる」と書く遅延取得の形である。実測の前は `dist/electron` が無かったため、Electron package の `install.js`（CLI が初回起動時に呼ぶのと同じ取得処理）を一度手で実行して取り出した。この手順は依存導入の調査用で、検証スキルの恒久手順ではない。

`electron-vite build` の出力に対し、次の形で起動した。

```bash
cd client/apps/desktop
"$ELECTRON_BIN" \
  --user-data-dir="$PELWAY_WORKTREE/.scratch-1116/electron-profile-final" \
  --remote-debugging-port=39225 \
  .
```

結果:

- `/json/version` は `Chrome/156.0.8078.96` と `Electron/45.3.0` を返した。
- `/json/list` は `title: "Pelway"`、`type: "page"`、`url: "pelway://app/index.html"` を返した。
- `webSocketDebuggerUrl` へ Node 26 の WebSocket で接続し、`Runtime.evaluate` の結果は `Pelway\n\nElectron と Octane の土台が動いています。` だった。
- `Page.captureScreenshot` は 11,443 バイトの PNG を返した。画像には「Pelway」と土台の文が写っていた。
- 入力経路の probe では、ページに一時的な click listener を置き、`Input.dispatchMouseEvent` の `mouseMoved` → `mousePressed` → `mouseReleased` を送った。listener の count は `1` になり、CDP から renderer へ入力イベントを通せた。これは protocol の疎通確認であり、アプリの機能証明ではない。
- 起動後にプロセスを停止した。正式な検証 run の証拠形式ではなく、駆動可否の probe として記録した。
- listen address そのものは今回の probe では記録していない。loopback へ接続できたことの実測と、将来の検証で loopback だけを確認する契約は分ける。

制約:

- **プロファイルの隔離が必要。** `--user-data-dir` を付けないと、Linux では `~/.config/@pelway/desktop` にキャッシュと `DevToolsActivePort` を書きに行く。今回の sandbox では読み取り専用で失敗し、CDP 自体は起動したが、これは環境依存であり、利用者プロファイルを汚す。検証では書き込み可能な run 専用のディレクトリを必ず用意する。
- **表示サーバーが必要。** この環境では `DISPLAY` があったためそのまま起動できた。表示の無い CI/Linux では `xvfb-run -a` などが要る。Windows/macOS の起動差は未検証。
- **リモートデバッグはループバック限定。** `127.0.0.1` の動的ポートにだけバインドする設計にし、外部公開・共有プロファイル・既存インスタンスへの暗黙の接続を禁止する。
- **CDP の対象は `renderer` のページ。** OS ネイティブなメニュー、ファイルダイアログ、通知、IME 変換ポップアップまではページ対象の DOM 検査では証明できない。
- **CDP は Chromium/Electron 固有の面である。** `renderer` の入力・DOM・スクリーンショットには使えるが、WebDriver BiDi のようなブラウザ非依存の標準面ではない。Pelway は ADR 0014 で Electron を選んでいるためこの依存は受け入れられるが、`main` process のライフサイクル、ウィンドウ管理、OS 統合まで含めると Electron 固有の知識が要る。
- **Electron の実行ファイルの遅延取得を `doctor` で見る。** 実行ファイルが無いこと自体は現行の bootstrap では異常ではないが、検証 run がネットワークに出ず再現できるよう、取得済みか・版が合うか・build 出力が古くないか・ポートを占有していないかを起動前に報告すべきである。未取得のまま黙ってダウンロードさせない。

## 4. 比較した駆動面

| 方式 | 分かっていること | 採用したい点 | 落としたい点 |
|---|---|---|---|
| raw CDP | DevTools Protocol は `Input.dispatchMouseEvent` などの入力命令を持つ [CDP Input]。今回の実測で Pelway の `page` ターゲット、マウス入力、DOM 読み取り、スクリーンショットを確認した。 | 依存が少なく、起動中アプリを直接観測できる。障害時に低水準へ降りられる。 | WebSocket、target/session、待機、再試行、Locator、入力座標、証拠収集を自前で育てる費用。`Runtime.evaluate` に頼るとユーザー経路ではなく内部操作に化けやすい。 |
| Playwright Electron | 公式に `_electron.launch({ args })`、`electronApp.evaluate()`、`firstWindow()`、window の click/screenshot/title、browserWindow の操作がある [Playwright Electron] [ElectronApplication]。起動実装は main process 用の Node inspector（`--inspect=0`）と Chromium の remote debugging port（`--remote-debugging-port=0`）を足し、Linux では `chromiumSandbox` を有効にしなければ `--no-sandbox` を足す。`env` を指定しなければ呼び出し元の環境を継承する [Playwright launch implementation]。 | 起動、窓、Locator、待機、入力、screenshot、複数 window の扱いが揃う。ADR 0014 と #762 の方向に一致する。 | Electron 対応は experimental と明記される。`nodeCliInspect` fuse を false にしたアプリでは起動が timeout になることが公式に案内される。OS ネイティブ dialog そのものは intercept できず、main process の dialog API を `evaluate` で stub する形が案内される。`evaluate` を証明の主経路にすると内部操作になるので、証拠上は入力と可視状態を主にする。採用時は Chromium sandbox を維持する起動条件、子プロセスへ渡す環境の許可リスト、Node inspector を含むすべてのデバッグ用待ち受けの loopback と所有の確認を満たせない構成にしない。 |
| WebdriverIO + wdio-electron-service | Electron 26 以降では Chromedriver の setup、binary 検出、main process 実行、API mocking、window management を service が担う [wdio-electron-service]。 | Electron 特化の test runner 機能。window management や mocking もある。 | WebdriverIO という別の runner ecosystem を入れる。Pelway では Playwright を採る予定が既にあるのに二重化する。 |
| Electron Stagewright | Electron 用 MCP server。起動/attach、accessibility tree の stable refs、状態 assertion、証拠、token cost、CLI 駆動を掲げる [Stagewright README]。 | エージェントが実アプリを操作する用途に近く、accessibility tree を中心にする設計は Pelway の QA と相性がよい。 | 採用実績と保守性をまだ見極められない。MCP server の追加はエージェント環境の変更であり、検証スキルの依存として未検討のまま入れられない。 |
| OS レベルの UI automation / 手動操作 | 実際の focus、IME、読み上げ、ネイティブ dialog、OS 統合まで届く。 | 最終的な OS 統合や accessibility の受け入れに必要。 | OS ごとの差と権限が大きく、CI で安定させにくい。初期の自動化基盤には重い。 |
| API 駆動 | 既存の `verify-run` が HTTP の公開境界、冪等性、process cleanup、証拠 checksum まで証明している [verify-run]。 | 業務ロジックと契約の主証拠として速く堅い。UI が壊れていても fail できる。 | 画面で利用者が見て操作できることを証明しない。 |

### 検証スキル骨格の先行例

`poteto/verification-skill-example` は、架空の大きなデスクトップアプリを対象にしたプロジェクトローカルの検証スキル例である [poteto verification-skill-example]。駆動実装は省かれているが、骨格として次が参考になる。

- `doctor` が checkout の状況、CDP ポートの所有者、ビルドの新しさを見る。
- 隔離した checkout ではポートと user-data-dir を checkout から導き、利用者の main session と衝突させない。
- 証明の水準は「開いた」画像ではなく、製品の利用者経路、操作の契機、安定した終了状態、副作用の読み戻しを求める。
- `eval` は内部 handler を呼ぶ主経路にせず、利用者経路の後の状態読み取りに限定する。
- 到達できない経路は、阻んだ要因（アカウント・OS・権限・ネイティブ駆動）と、残る最も近い実経路を書く。
- OS の file drop、ネイティブコンテキストメニュー、システムブラウザでの認証は、駆動実装が直接扱えない限り manual とする。
- 大きなアプリでは feature map を 1 面 1 ファイルに分け、`Sub-features` / `How to get to it (user POV)` / `Driving it with control-atlas` / `Gotchas` の 4 見出しに揃える。

採用したいのは checkout 隔離、`doctor` による新しさと所有の確認、利用者経路中心の証明水準、skip に残る最も近い実経路の記録である。落としたいのは feature map の大量整備と駆動コマンドの先行拡張である。#1116 の対象外に合わせ、今回は feature map を作らず、コマンド面も責務の契約までに留めた。

## 5. 採用判断のたたき台

**第一案: Playwright Electron を UI 駆動の既定候補にし、raw CDP は診断用の退路に置く。**

ただし、この第一案は Chromium sandbox を維持する起動条件、子プロセスへ渡す環境の許可リスト、Node inspector を含むすべてのデバッグ用待ち受けの loopback と所有の確認を実装契約で満たせる場合に限る。満たせない構成なら Playwright だから採用する理由にはしない。

理由:

- 公式 API が起動・窓・入力・待機・証拠取得を一体化しており、Pelway が低水準 protocol を保守する量を減らせる。
- ADR 0014 と Issue #762 は既に Playwright Electron を向いている。検証スキルと E2E で別々の駆動方式を育てるより、同じ土台を共有できる。
- raw CDP で必要なことが実測できたため、Playwright が合わない部分（例: 特殊な target、低水準 protocol、将来の MCP 駆動）に降りる判断材料がある。

**CDP を直接既定にしない理由:** 可能であることと、維持しやすいことは別である。raw CDP は今回の 1 target で動いたが、本番の QA では待機・再試行・複数 window・証拠収集・失敗時診断が主な費用になる。そこを自前で持つなら、まず Playwright の欠点が具体的に出てからにする。

**Stagewright を今採用しない理由:** 方向は合うが、新しすぎる。依存を増やす前に、Playwright Electron の最小 loop を Pelway 自身で通し、accessibility tree や agent 向け evidence に足りないものが何かを実測してから再評価する。

## 6. 自動化の深さの推奨

| 層 | 推奨 | 理由 |
|---|---|---|
| HTTP/API の業務契約 | 自動化する。今後も主証拠にする。 | 速く、決定的で、公開境界を直接確かめられる。既存 `verify-run` がこの役割を持つ。 |
| Electron の起動・土台表示 | 自動化する。最初の client-ui 証明にする。 | 今回の CDP 実測で技術的に可能。起動不能・白紙・fatal console error を早く検出できる。 |
| 主要な利用者の流れ | #333/#757/#817/#762 の後に自動化する。 | 今は画面がサーバーにつながっていない。先に mock や test-only 経路で証明すると、実利用者の経路から外れる。 |
| アクセシビリティ属性・構造 | DOM/ARIA/accessibility tree で機械検査する。読み上げの実音声は別扱い。 | role/name/state は deterministic に見られる。実際の読み上げは OS と支援技術に依存する。 |
| OS ネイティブ統合、IME、実際の支援技術 | 初期は手動または専用環境の確認にする。 | CDP/Playwright の page target だけでは保証できず、環境差が大きい。 |
| pixel-perfect visual regression | 初期は採用しない。 | review 観点でも font/OS/描画差を考慮しない pixel-perfect は報告対象外。可視性・geometry・必須要素の存在を優先する。 |

深さの上限は「主要な利用者の流れ + accessibility の構造証拠 + screenshot/console/network の証拠」までにする。それより深い OS 統合は、QA 手順や専用の実機確認として記録する。

## 7. verify-pelway の骨格への反映

調査結果は次の 3 文書に分けて置いた。

- コマンド面: `.agents/skills/verify-pelway/references/command-surface.md`
- 証拠形式: `.agents/skills/verify-pelway/references/evidence-format.md`
- スキップ報告: `.agents/skills/verify-pelway/references/skip-reporting.md`

この Issue では実行可能な駆動実装を追加しない。現在の入口は既存の `verify-run` であり、骨格は今後の駆動実装が従う契約である。

## 8. 出典

- [ADR 0014] Pelway リポジトリ `docs/adr/0014-desktop-client-electron.md`
- [client README] Pelway リポジトリ `client/README.md`
- [client package] Pelway リポジトリ `client/package.json`
- [client-ui feature] Pelway リポジトリ `.agents/skills/verify-pelway/features/client-ui.md`
- [client UI testing] Pelway リポジトリ `docs/client-ui-testing.md`
- [verify-run] Pelway リポジトリ `.agents/skills/verify-pelway/verify-run`
- [Issue #762] hatai/Pelway. "クライアント：Playwright の Electron 対応で、偽のサーバーにつないだ E2E を入れる"（2026-12-10 確認時点で open）。https://github.com/hatai/Pelway/issues/762
- [Issue #757 / #333 / #817] hatai/Pelway. サーバー同時起動、通信結線、CORS/CSP の Issue（2026-12-10 確認時点で open）。https://github.com/hatai/Pelway/issues/757 https://github.com/hatai/Pelway/issues/333 https://github.com/hatai/Pelway/issues/817
- [Playwright Electron] microsoft/playwright. "class: Electron." commit `2bd93655b4dbc01b2688bad2ade512482234f3f3`. https://github.com/microsoft/playwright/blob/2bd93655b4dbc01b2688bad2ade512482234f3f3/docs/src/electron-api/class-electron.md
- [ElectronApplication] microsoft/playwright. "class: ElectronApplication." commit `2bd93655b4dbc01b2688bad2ade512482234f3f3`. https://github.com/microsoft/playwright/blob/2bd93655b4dbc01b2688bad2ade512482234f3f3/docs/src/electron-api/class-electronapplication.md
- [Playwright launch implementation] microsoft/playwright. `packages/playwright-core/src/server/electron/electron.ts`. commit `2bd93655b4dbc01b2688bad2ade512482234f3f3`. https://github.com/microsoft/playwright/blob/2bd93655b4dbc01b2688bad2ade512482234f3f3/packages/playwright-core/src/server/electron/electron.ts
- [wdio-electron-service] webdriverio-community/wdio-electron-service README と `docs/electron-apis/accessing-apis.md`、`docs/window-management.md`. commit `1736ebedaaa60fd0c03c85fcdf37a1bb98161864`. https://github.com/webdriverio-community/wdio-electron-service/tree/1736ebedaaa60fd0c03c85fcdf37a1bb98161864
- [Stagewright README] electron-stagewright/electron-stagewright README. commit `743e252f0225404430c4f213dc87720225179596`. https://github.com/electron-stagewright/electron-stagewright/blob/743e252f0225404430c4f213dc87720225179596/README.md
- [CDP Input] ChromeDevTools/devtools-protocol. `Input.dispatchMouseEvent` command definition. commit `b93c739124ab9ed1d9476b76508886489affd09c`. https://github.com/ChromeDevTools/devtools-protocol/blob/b93c739124ab9ed1d9476b76508886489affd09c/pdl/domains/Input.pdl
- [poteto verification-skill-example] poteto/verification-skill-example. README と `.cursor/skills/verify-atlas/SKILL.md`、`.cursor/skills/verify-atlas/references/features/README.md`. commit `d5abe70d0d8c671672b6cef4069363f26c488feb`. https://github.com/poteto/verification-skill-example/tree/d5abe70d0d8c671672b6cef4069363f26c488feb
