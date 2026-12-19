# クライアント画面からの操作

状態: 失敗（依存機能が未完成）。Electron の開発版の土台は起動できるが、利用者の道筋（窓を開いてサーバーにつなぎ、#案件B でハルにメンションし、判断待ちカードで案を選ぶ操作）はまだ通せない。サーバーとの同時起動は #757、クライアント通信は #333・#817、Electron E2E は #762 で進める。

## Sub-features

- チャンネルの表示と投稿（作成欄・タイムライン）: 失敗（画面と通信が未完成）
- 判断待ちカードでの A/B の選択: 失敗（画面と通信が未完成）
- メール下書きの確認と送信の承認: 失敗（機能なし。`mail-draft.md` と同じ扱い）

## How to get to it (user POV)

利用者はデスクトップのクライアントで #案件B を開き、ハルにメンションし、判断待ちカードで案を選ぶ。現時点ではこの道筋は失敗であり、Electron の開発版が開くことだけを別途確かめられる。

## Driving it with verify-run

`verify-run` からは呼ばない。run の合否にも入れない。CDP での起動・入力・DOM 観測・スクリーンショット取得が技術的に可能なことは `docs/research/verify-pelway-driving.md` に記録したが、駆動方式は未決定で、`verify-run` には組み込んでいない。GUI を出せるデスクトップ環境で、人が次を確かめる補助手順だけを置く。

```bash
mise run client:bootstrap
PELWAY_UI_LOCALE=ja mise run client:dev
```

確かめるのは、Electron の窓に「Electron と Octane の土台が動いています。」と出ること。英語での見え方は `client/README.md` の言語ごとの表示確認で確かめる。確認したら、`PELWAY_UI_LOCALE=ja mise run client:dev` を実行した端末で Ctrl+C を押して終える。この手順は観察手順であり、証拠ファイルの形式やスクリーンショットの必須ルールは設けない。正式な E2E の証拠は #762 の自動化で作る。

## Gotchas

- 現在の `mise run client:dev` は Electron の開発版だけを起動する。ローカルの Pelway サーバーを一緒に起動する形は #757 で未完成。
- 起動確認ができても、サーバー接続・画面操作・D1 台本を合格にしない。利用者の道筋全体は、#757・#333・#817・#762 が済むまで失敗のままにする。
- Linux/WSL の `verify-run` は GUI の起動を自動確認しない。CDP での起動確認は調査済みだが、駆動方式は未採用である。Windows での D1 リハーサルは #824 で扱う。
- 起動の期待値は現在の `client/packages/ui/src/FoundationGreeting.tsx` が `client/packages/i18n` から引く表示に合わせている。画面の文言を変える変更では、この手順の期待値も同じ PR で直す。
