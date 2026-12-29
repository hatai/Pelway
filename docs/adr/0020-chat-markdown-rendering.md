---
status: accepted
---

# チャットの発言は mdast に変換し、許した要素だけを Octane で描く

チャットの発言の本文を画面に出す方式、対応する書式、使う npm の部品、選択とコピーの扱いを定める。画面の土台とセキュリティの既定は [ADR 0014](0014-desktop-client-electron.md) に従う。実装は `client/packages/core/src/message-content.ts`（変換）と `client/packages/ui/src/features/conversation/MessageBody.tsx`（表示）にある。URL の再検査は `client/apps/desktop/src/main/open-link.ts` にある。

## 決定

### 変換の流れ

1. `client/packages/core` の関数が、本文を `mdast-util-from-markdown` で mdast に変える。
2. 同じ関数が mdast をたどり、下の「対応する書式」のノードだけを Pelway の表示用の型（判別共用体）に写す。URL の検査とメンションの印付けもここで行う。mdast の型は外へ出さない。
3. `client/packages/ui` の部品が、表示用の型を props で受け、種類ごとに決まった Octane の要素を作る。

- 生の HTML を画面に差し込まない。`innerHTML`・`outerHTML`・`insertAdjacentHTML`・`dangerouslySetInnerHTML` を使わず、HTML の文字列も途中で作らない。文字は必ずテキストとして要素の子に渡す。
- 知らないノードは描かない。許可の一覧に無いノードは、元の本文の該当する範囲（ノードの `position`）をテキストで出し、中身を黙って捨てない。
- 本文から決まる値を `class`・`style`・`id`・イベントの属性に使わない。属性に入れてよいのは、検査を通した URL（`href`・`title`）と、番号付きリストの開始番号（`start`）だけにする。
- 変換が例外を投げたときは、その発言の本文全体をプレーンテキストで出す。
- 保存する本文は書いたままの Markdown とし、変換した結果は保存も送信もしない。

### 対応する書式

CommonMark の一部と、GFM の拡張のうち取り消し線だけに対応する。

| 書式 | 書き方 | 描き方 |
|---|---|---|
| 段落・改行 | 空行、行末の改行 | `p`。段落の中の改行は 1 つでもそのまま改行として見せる（`white-space: pre-wrap`） |
| 太字・斜体・取り消し線 | `**` `__`、`*` `_`、`~~` | `strong`・`em`・`del`。`~` 1 つは取り消し線にしない |
| コード | `` ` ``、` ``` ` か `~~~` の囲み | `code`、`pre` と `code`。言語名は使わず、色分けもしない。囲みの記号と同じ行に言語名に見えない文があれば、消さずに囲みの中に出す |
| 引用 | `>` | `blockquote` |
| リスト | `-` `*` `+`、`1.` `1)` | `ul`・`ol`・`li`。入れ子は下の上限まで |
| 見出し | `#` 〜 `######` | どの段も同じ大きさの太字の段落。画面の見出しの階層に混ざらないよう、`h1`〜`h6` は使わない |
| リンク | `[文字](https://…)`、`<https://…>`、`https://…` のべた書き | 下の「リンク」 |
| メンション | `@名前` | 下の「メンション」 |

次の書式には対応しない。CommonMark の構文は micromark の `disable` で止め、GFM の構文は拡張を入れないことで、書いた文字をそのまま見せる。

| 対応しない書式 | 理由 |
|---|---|
| 生の HTML | XSS と見た目の偽装の入口になる |
| 画像 | 表示が外への要求になる（[技術 03](../technical/v0.7/body/03-ai-bot-runtime.md#ch03-outbound-destination)）。構文を止めると `![代替](URL)` は「!」とリンクになり、読み込みは起きない |
| 参照形式のリンクと定義（`[a]: …`） | リンク先が離れた行に隠れる |
| 文字参照（`&nbsp;` `&#x202e;` など） | 書いた文字と見える文字が食い違い、見えない文字を紛れ込ませられる |
| 下線式の見出し、水平線、字下げのコード | `---` や字下げを普通に打った文が、意図せず別の書式になる |
| 表、タスクリスト、脚注（GFM） | 会話の幅では表が読みにくく、選択とコピーでも崩れる。判断に使う比較は本文でなく判断カードで出す。要ると分かったら、この ADR を改めて足す |

外から来た文面（受信したメールの本文、読んだ Web ページ、外部ツールの結果）を画面に出すときは、この変換を通さず、プレーンテキストで出す。書式もリンクも付けない。

### 重い入力への上限

micromark は、入れ子が深い入力で処理時間が長さの 2 乗に近く伸び、木をたどる再帰も溢れる。次のどれかに当たる発言は、本文全体をプレーンテキストで出す。1〜3 は変換の前に調べる。

1. 本文が 20,000 文字（UTF-16 の単位）を超える
2. `*`・`_`・`~` の合計が 1,000 個を超える
3. 1 行の先頭に、引用かリストの記号が 8 個を超えて続く。`- - - …` や `1. 1. 1. …`、`> - …` のように、記号の間に空白があるものも、種類が混ざるものも数える。最初の記号の前の空白（全角ではない空白とタブ）は読み飛ばす
4. 変換した木の深さが 32 を超える

上限の中でも、短い行ごとに 8 段のリストを並べた 20,000 文字の本文では、開発機で約 0.5 秒かかった。それ以上に絞ると普通の長い発言が書式を失うので、この重さは受け入れる。変換の結果は本文ごとに覚え、本文が変わらない再描画では変換し直さない。

### リンク

- 開けるのは `https:` だけにする。URL は `new URL()` で読み、`protocol` が `https:` で、`username` と `password` が空のものだけをリンクにする。`javascript:`・`data:`・`http:`・`mailto:`・相対 URL などはリンクにせず、書いた文字をそのまま見せる。
- べた書きの URL は、mdast のテキストノードの中だけで探す。コードの中とリンクの文字の中では探さない。範囲は `https://` から始まり、URL に使える ASCII の文字が続くところまでで、日本語や全角の記号の手前で終わる。末尾の句読点と、対になる開きの無い閉じ括弧は含めない。`www.` やメールアドレスはリンクにしない。
- リンクの文字が URL そのものでないときと、URL に書かれたホストが実際のホストと違って見えるとき（`аpple.com` の先頭がキリル文字など）は、文字の直後に実際のリンク先のホストを必ず添える（例：`資料（example.com）`）。文字が URL に見えるかどうかの推測はしない。ホストは `URL.host` の値（国際化ドメインは `xn--` の形）を使う。
- リンクの文字か URL に、[技術 06 の表示名の規則](../technical/v0.7/body/06-i18n.md#ch06-display-name)が禁じる見えない文字や双方向制御文字があるときは、リンクにしない。発言の本文と添えたホストは `unicode-bidi: isolate` で囲み、本文の文字の向きが外側の表示に及ばないようにする。
- 要素は `a` で、`href` と `title` に `URL.href` を入れる。押したときは既定の動作を止め、`onOpenLink` の callback を呼ぶ。窓の遷移と新しい窓は ADR 0014 の項目 13・14 が止める。
- 人の発言のリンクは、そのまま OS のブラウザで開く。人以外（AI Bot・外部エージェント・外部ツール）の発言のリンクは、URL の全体とホストを見せて確認してから開く。人かどうかは server の主体種別で決め、本文や表示名から決めない。
- `shell.openExternal` を呼ぶのは main だけにする。main は送り元を確かめ、受け取った URL をもう一度同じ条件（`https:`、資格情報なし）で検査する。
- リンクのプレビュー、アイコンの取得、先読みはしない。

### メンション

- メンションは Markdown の構文にしない。名前は、変換した後の文字ではなく元の本文から切り出し、`position` でテキストノードに対応付けて印を付ける。`@alice\_bot` のように、`\` の有無で変換後の文字が同じになる本文でも、server が読む名前（`alice`）と違う人に印を付けないためである。
- 印を付けるのは、切り出した範囲の全体が 1 つのテキストノードに収まり、元の文字と見える文字が同じときだけにする。コードとリンクの中では付けない。
- 名前の切り出しと照合は、server の規則（`crates/pelway-contract/src/store.rs` の `mention_tokens` と、参加者の ID か表示名との完全一致）に合わせる。チャンネルの参加者に当たらない `@…` は、ただの文字として出す。
- 印は見た目だけで、宛先や AI Bot の起動を決めない。宛先は server が本文から決める。server はコードの中の `@名前` も宛先に数えるので、印の無い宛先がありうる。

### 選択とコピー

- 本文は普通に選択でき、選択してコピーすると見えている文字が入る。`copy` のイベントは書き換えない。発言をまたいで選択でき、発言者の名前と時刻も入る。アイコン、AI の印、操作のボタンは `user-select: none` で除く。
- 添えたリンク先のホストは除かない。貼り付けた先でもリンク先が分かるようにする。
- 発言ごとの「コピー」は、保存されている本文（書いたままの Markdown）を入れる。
- コードの囲みごとの「コピー」は、囲みの中身だけを入れる。囲みの記号と同じ行に書いた文（`js:app.js` など）は、中身ではないので入れない。中身が空なら、その文を中身とみなして入れる。
- 2 つのボタンは `text/plain` だけを書き込む。HTML は書き込まない。
- Electron では、クリップボードへの書き込みも権限の要求になり、`client/apps/desktop/src/main/security.ts` が、同梱の資産のオリジンからの `clipboard-sanitized-write` だけを許す。`clipboard-read` は許さない。

## 使う npm の部品

`client/package.json` の catalog に次の版を固定し、`client/packages/core` の依存に足す（`decode-named-character-reference` だけは、差し替えを書く `client/apps/desktop` の devDependencies）。どれも MIT で、公開から 7 日を過ぎているので、`client/bunfig.toml` の `minimumReleaseAgeExcludes` には足さない。間接の依存も、下の版で入れたものはすべて MIT だった。ADR 0014 の「`packages/core` → `packages/contracts` だけ」は workspace の中の向きの決まりで、npm の部品への依存は妨げない。

| 部品 | 版 | 公開日 | 選んだ理由 |
|---|---|---|---|
| `mdast-util-from-markdown` | 2.1.0 | 2026-10-03 | micromark（CommonMark 準拠）で読み、位置の付いた mdast を返す。HTML を作らない。構文ごとに止められる |
| `mdast-util-gfm-strikethrough` | 2.0.1 | 2026-09-27 | 取り消し線を mdast の `delete` にする |
| `micromark-extension-cjk-friendly` | 2.0.3 | 2026-12-16 | CommonMark の規則では `**「強調」**です` が太字にならない。日本語に接する記号の判定を直す |
| `micromark-extension-cjk-friendly-gfm-strikethrough` | 2.0.2 | 2026-12-16 | 取り消し線の構文と、同じ判定の直し |
| `decode-named-character-reference` | 1.3.0 | 2026-01-19 | 間接の依存。下の差し替えのために直接の依存にする |
| `@types/mdast` | 4.0.4 | 2024-05-14 | 型だけ（devDependencies） |

`decode-named-character-reference` は、package.json の `browser` 条件で `index.dom.js` を選ばせ、その中で `innerHTML` を使って文字参照を読む。Vite の renderer のビルドはこちらを取り込む。`apps/desktop/electron.vite.config.ts` の renderer の `resolve.alias` で、DOM を使わない `index.js` に差し替える。差し替えると、ビルドした部品の合計は圧縮後で約 24 KB から約 37 KB に増える。

### 比べた案

| 案 | 採否 | 理由 |
|---|---|---|
| mdast から直接描く（上の部品） | 採る | HTML も hast も経ない。間の段が無いので、許可の一覧が 1 か所で済む |
| unified・remark-parse・remark-gfm・rehype-sanitize（Rakazo の構成） | 採らない | 解析は同じ micromark。mdast から hast に変えて安全化する段が増え、`remark-gfm` は使わない表・脚注・自動リンクも入れる |
| `react-markdown` | 採らない | React の部品で、React を使わない決定（ADR 0014）に反する |
| `marked`・`markdown-it` | 採らない | 出力が HTML の文字列で、`innerHTML` と別のサニタイザーが前提になる |
| GFM の自動リンク（`micromark-extension-gfm-autolink-literal`） | 採らない | `https://example.com/aを見て` の全体を URL にする。`www.` を `http:`、メールアドレスを `mailto:` のリンクにもする |
| コードの色分け（`lowlight`・`highlight.js`） | 採らない | 会話の表示に必須でない。要ると分かったときに別に決める |

## 実装で確かめること

- 生の HTML、画像、`javascript:` などのリンク、資格情報付きの URL、見えない文字を含むリンクが、要素にならず文字として出る。
- 許可の一覧に無いノードと、上限を超えた発言が、本文を失わずに文字として出る。
- 記号の間に空白がある深い入れ子（`- - - …`）が、行頭に空白を置いた形も含めて、変換の前に上限で止まる。
- `\` を含む `@…` で、server が読む名前と違う参加者に印が付かない。
- 日本語に接する URL と太字の範囲が、上の決まりどおりになる。
- renderer のビルドに `decode-named-character-reference` の `index.dom.js` が入らない（`electron.vite.config.test.ts`）。
- main が `https:` 以外の URL と信頼しない送り元を拒む。
