# Issue #1155 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 影ジョブが集約ジョブ `mise run verify` の `needs` に入り、試行の失敗や冷たいキャッシュが必須チェックを止める。
  確かめ方: `bash scripts/tests/verify-trigger.test.sh` の `verify-aggregate-needs` と、影ジョブに `needs` が無いことを確かめる検査。
- 失敗の筋: `jdx/mr-boxington-action` が本体の `lint`・`test`・coverage・nightly に紛れ込み、試行の保存ポリシーが本体のキャッシュに広がる。
  確かめ方: 同テストの Action を使うジョブ一覧の完全一致と、本体ジョブへ Action を足した変異への陰性検査。
- 失敗の筋: 影ジョブで `CARGO_TARGET_DIR` が `target-ci` のまま残り、Action の `target` ペイロードがビルド成果物を運ばない。
  確かめ方: 同テストのジョブ `env` の完全一致。
- 失敗の筋: `lint` と `test` の影ジョブが同じ復元キーの接頭辞を使い、依存の digest が変わったときに互いの成果物を復元する。
  確かめ方: 同テストの Action 入力の完全一致（`cache-generation` と `cache-key-suffix` にジョブ ID が入ること）。
- 失敗の筋: 影ジョブが実行する検査（`mise run verify-lint`・`mise run test`）や docs-only 判定が本体とずれ、時間比較の意味が無くなる。
  確かめ方: 同テストで、導入・docs-only 判定・fetch・検査の各ステップを本体ジョブと正規化した JSON で比較する。
- 失敗の筋: Action のステップが mise の導入前や `Fetch dependencies` の後に移り、mbx の版やキャッシュキーが意図と変わる。
  確かめ方: 同テストのステップ順の完全一致。
- 失敗の筋: Draft PR の間に試行ジョブが起動せず、レビュー前に温めたキャッシュの測定が取れない。逆に、恒久化したあともすべての Draft PR で試行ジョブが動き続ける。
  確かめ方: 同テストのジョブ `if` の完全一致（この Issue のブランチだけ Draft でも動かす条件）。
- 失敗の筋: PR スコープのキャッシュ保存が試行ブランチ以外に広がり、ほかの PR が GitHub Actions cache の上限を圧迫する。
  確かめ方: 同テストの `save-on-pull-request` の式の完全一致。
- 失敗の筋: `actions.lock` に Action の commit pin が無く、第三者 Action の参照がタグの移動に追従する。
  確かめ方: `bash scripts/actions-lock-check.sh`。
- 失敗の筋: CI の測定が 1 回だけで、キャッシュの温まり方や run 間のばらつきを判断材料にできない。
  確かめ方: PR の複数 run の GitHub Actions ログで、cache restore / save の時間とサイズ、`Report mbx cache state`、Verify ステップ時間を Issue #1155 に記録する。

## 実装の判断

- 本体の `lint`・`test` は `actions/cache` のまま残し、`jdx/mr-boxington-action` は影ジョブにだけ置く。Issue が求めるのは採用ではなく試行と数値の比較で、採用判断は hatai に残すためである。
- 影ジョブは `lint`・`test` の両方に置く。受け入れ条件が cargo を伴う 2 ジョブを挙げているためである。nightly は受け入れ条件が対象外を認めているため今回は足さず、PR の verify で同じコミットを比べる範囲に限定する。
- 試行ジョブは main に入るまで main の push では動かない。そのため厳密な意味で「main push で温まった後の PR run」を merge 前に作ることはできない。今回の PR で採れるのは、同じブランチの PR スコープのエントリで温めた証拠である。`save-on-pull-request` は試行ブランチだけに true になる式に狭め、この制限を測定結果に明記する。merge 後に影ジョブが残れば、main の push で温まったエントリを使う run を追加で測れる。
- 影ジョブは集約ジョブ `mise run verify` の `needs` に入れない。必須チェックの構成を変えず、試行の失敗や冷たいキャッシュが merge の判定を止めないようにするためである。検査の中身は本体ジョブと同じステップを残し、キャッシュの設定と測定用の出力だけを足す。

## 失敗の筋（最終）

- 失敗の筋: 影ジョブが集約ジョブ `mise run verify` の `needs` に入り、試行の失敗や冷たいキャッシュが必須チェックを止める。
  確かめ方: `bash scripts/tests/verify-trigger.test.sh` の `verify-aggregate-needs` と、影ジョブに `needs` が無いことを確かめる検査。
- 失敗の筋: `jdx/mr-boxington-action` が本体の `lint`・`test`・coverage・nightly に紛れ込み、試行の保存ポリシーが本体のキャッシュに広がる。
  確かめ方: 同テストの Action を使うジョブ一覧の完全一致と、本体ジョブへ Action を足した変異への陰性検査。`bash scripts/actions-lock-check.sh` で commit pin も確かめる。
- 失敗の筋: 影ジョブで `CARGO_TARGET_DIR` が `target-ci` のまま残り、Action の `target` ペイロードがビルド成果物を運ばない。
  確かめ方: 同テストのジョブ `env` の完全一致。
- 失敗の筋: `lint` と `test` の影ジョブが同じ復元キーの接頭辞を使い、依存の digest が変わったときに互いの成果物を復元する。
  確かめ方: 同テストの Action 入力の完全一致（`cache-generation` と `cache-key-suffix` にジョブ ID が入ること）。
- 失敗の筋: 影ジョブが実行する検査（`mise run verify-lint`・`mise run test`）や docs-only 判定が本体とずれ、時間比較の意味が無くなる。
  確かめ方: 同テストで、導入・docs-only 判定・fetch・検査の各ステップを本体ジョブと正規化した JSON で比較する。
- 失敗の筋: Action のステップが mise の導入前や `Fetch dependencies` の後に移り、mbx の版やキャッシュキーが意図と変わる。
  確かめ方: 同テストのステップ順の完全一致。
- 失敗の筋: Draft PR の間に試行ジョブが起動せず、レビュー前に温めたキャッシュの測定が取れない。逆に、恒久化したあともすべての Draft PR で試行ジョブが動き続ける。
  確かめ方: 同テストのジョブ `if` の完全一致（この Issue のブランチだけ Draft でも動かす条件）と、Draft 例外を外した変異への陰性検査。
- 失敗の筋: PR スコープのキャッシュ保存が試行ブランチ以外に広がり、ほかの PR が GitHub Actions cache の上限を圧迫する。
  確かめ方: 同テストの `save-on-pull-request` の式の完全一致。
- 失敗の筋: CI の測定が 1 回だけで、キャッシュの温まり方や run 間のばらつきを判断材料にできない。
  確かめ方: PR の複数 run の GitHub Actions ログで、cache restore / save の時間とサイズ、`Report mbx cache state`、Verify ステップ時間を Issue #1155 に記録する。PR スコープで温めた証拠と、main の push で温まった証拠は分けて書く。

## 実装者メモ（round 1）

対象 head: 86af104481d41fcaeaa786cdbe21e25e50b5db64

1. 詰まった箇所: 手順 6: 1 回目の `mise run verify` は、sandbox で実ディレクトリに戻された `target` を使う並行コンパイル中に `couldn't create a temp dir` を出した。2 回目はコンパイルを通り抜けたが、`.agents/skills/verify-pelway/verify-run.test.sh` が sandbox の `/tmp` の所有者（nobody）を拒んで失敗し、origin/main の一時 worktree でも同じ失敗を再現した。
2. 曖昧だった文: 「1 回の偶然で判断しない（main push で温まった後の PR run で比べる）」（Issue #1155 本文「受け入れ条件」）
3. 仮定と解釈: 試行ジョブは merge 前には main に無いため、merge 前の測定は PR スコープで温めた証拠として扱う。厳密な main push 由来の証拠は、影ジョブが main に入った後の追測定だけが満たすと解釈した。本文の保存ポリシーの既定からは外れるが、`save-on-pull-request` を全 PR ではなく試行ブランチだけに限って使う解釈を選び、影ジョブのない main の push で温めたと見なす解釈は選ばなかった。
4. 足りなかった情報・検証手段: `save-on-pull-request` を試行ブランチに限定してよいという hatai の直接の文は Issue 上では見つからず、根拠にできるのは PR #1156 の記録が伝える承認と、merge 前には main 由来のキャッシュを作れないという構造上の制約だけだった。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「手順 6」の「verify の失敗が自分の変更と無関係に見えるとき」に、「同じツリーでの再実行が成功したときは、その成否だけで環境起因と判断せず、無関係な理由をファイル単位で説明する」という文を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/diagnosing-bugs`、`.agents/skills/write-pull-request`（PR 作成時）
