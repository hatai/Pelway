# Issue #1029 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: Pullfrog の前提 (1)〜(6) をソースの断片や console 設定の記録だけから楽観的に断定し、レビュー結果が PR に出る経路と出ない経路の区別を誤る。
  確かめ方: Pullfrog v0.1.166 のソース（`pullfrog/pullfrog`）でイベント、コンテキスト、checkout、出力、権限の経路を辿り、本文に証拠の場所を残す。
- 失敗の筋: 評価セットを must-fix 件数だけで選び、PR サイズ層が偏る。
  確かめ方: `scripts/review-extract --start 2026-11-12 --end 2026-12-09` の出力と PR ごとの増減行数を集計し、サイズ層別の件数を本文に残す。
- 失敗の筋: 既知の見落とし約 5 件の根拠が曖昧になり、再現できない。
  確かめ方: 抽出結果の `bug_investigations` と抜き取りレビューの記録から PR と根拠を特定し、各件に URL を付ける。

## 失敗の筋（round 1 の最終）

- 失敗の筋: review モードの投稿抑制を過大に評価し、本番 PR に影のレビューが出る。
  確かめ方: `docs/research/pullfrog-shadow-operations.md` の前提 6 と「実行方法の記録」。`action.yml` lines 36-37 の根拠を示す。
- 失敗の筋: 評価セットのサイズ層が偏る。
  確かめ方: 同文書の small / medium / large の表。10 件ずつ固定した。
- 失敗の筋: known-miss の根拠が追えない。
  確かめ方: 同文書の known-miss 表に、調査報告・Issue・security-review 記録への対応を書いた。
- 失敗の筋: ソース確認を実機確認と誤認し、#1030 の評価設計が成り立たない。
  確かめ方: 同文書の結論表に「確認の手段」列を置き、実機未確認の前提を明示した。実応答と summary snapshot の実動作は #1030 に残す。

## round 1

対象 head: 047f13d85c98a60bfeaa4dd2123b8f9b52e25609

1. 詰まった箇所: `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 8` は 11 分経っても終わらず、stdout は最後にまとめて書くため途中の進捗を読めなかった。評価セットの抽出は、同じ `scripts/review-extract` の parsing functions（reviewer 識別、finding section、round、撤回・反論受入の解決）を import し、GitHub GraphQL で必要な PR・review・comment を一括取得する方法に切り替えた。GraphQL 100 件ページは HTTP 504 だったため 20 件ページに分け、更新 PR 430 件を取得した。
2. 曖昧だった文: 「直近 4 週間」。実施日 2026-12-09 に合わせ、UTC 2026-11-12〜2026-12-09（両端を含む）に固定した。評価を再現できるよう、調査文書に期間を明示した。
3. 仮定と解釈: 「確定 must-fix」は自然言語の最終判定ではなく、抽出器の構文的候補から `[残る]`・撤回・反論受入を除いた件数とした。意味的な真値と LLM judge は #1030 の範囲と解釈した。「サイズ層」は additions+deletions で small `<100`、medium `100-499`、large `500以上` とした。
4. 足りなかった情報・検証手段: console 手動起動に必要な GitHub 権限は公開ソースでは確定できなかった。`pelway-dev[bot]` で `workflow_dispatch` を試すと HTTP 403 だったため、直接 dispatch は現行 App 権限では使えないことだけ確認した。z.ai の実応答も hatai の記録どおり初回影実行に残る。
5. 改善案: `scripts/review-extract` に進捗の stderr 出力か逐条出力があり、PR ごとの additions/deletions も入ると、今回のような評価セット選定を同じ正規経路だけで再現しやすい。

### 確認したこと

- Pullfrog v0.1.166 のソースを `/tmp/pelway-issue-1029/pullfrog-src/pullfrog-pullfrog-f06b548` に展開し、`configuration.ts`、`external.ts`、`utils/reviewCleanup.ts`、`utils/prSummary.ts`、`utils/instructions.ts`、`mcp/checkout.ts`、`utils/agent.ts`、`utils/payload.ts`、`mcp/currentObject.ts`、`modes.ts`、`action.yml`、README を読んだ。
- `docs/research/pullfrog-shadow-operations.md` に 6 前提の判定、根拠、30+5 件の評価セット、実行方法の決定を書いた。
- 実行方法は「評価専用コピー repo で console の手動トリガー」と決めた。根拠は、review モードでは最終 review/result comment/failure report を止められず、standalone output に変えると測定対象の review モードではなくなるため。

### 検証

- `mise run verify-static`: exit 0（hk / fnox / pitchfork / cargo-deny / actions-lock / shellcheck / client。shellcheck は 129 files checked, 0 findings。client は 55 pass）。
- `mise run pr-size`: exit 0。初回は新規ファイルが untracked の時点で `+0 / -0` だったため、コミット後に測り直し、`+195 / -0` を確認した。
- `mise run verify`: exit 1。Rust の test は通り script-test は 94/95 まで進んだが、`.agents/skills/verify-pelway/verify-run.test.sh` が `make_run_dir` 系で失敗した。単体再実行でも同じ失敗。`/tmp` は `drwxrwxrwt nobody nogroup` で、既知の環境起因 Issue #692 と同じ見え方だった。この PR の差分は Markdown のみで、失敗した shell helper のテストに触れていない。


## round 2

対象 head: 20acefdf6d42f4f13cc230aa9c9481123209a9ba

1. 詰まった箇所: claude の round 1 レビューで、前提表がソース確認を実機確認のように読めること、README の行番号の引用が実在しないこと、実装者メモに最終の失敗の筋が無いことが指摘された。指摘を確認すると、前提表は「実機は未確認」を列ごと明示していない形で、README lines 105-111・176-180・24-37, 111 の引用は v0.1.166 の本文とずれていた。実機確認を行わずに Issue を閉じる根拠は無いため、PR 本文は `Closes #1029` から `Part of #1029` に変える。
2. 曖昧だった文: 「実行方法の決定」。実機確認の完了ではなく、ソース確認に基づく評価開始時の運用決定と解釈し、文書にその一文を足した。
3. 仮定と解釈: 実機で確認できない前提を隠したまま `Closes` にするより、確認の手段と未確認の範囲を明示して部分 PR として残す方を選んだ。#1030 で summary snapshot・z.ai 応答・console 権限を実機確認する。
4. 足りなかった情報・検証手段: `mise run verify` は前回と同じ環境起因が残るため、round 2 では `mise run verify-static`（exit 0）と `mise run pr-size`（exit 0、`+195 / -0`）を確認した。push は前回と同じ理由で `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使う。


### main の取り込み（CI 修正）

対象 head: 5d4fb6afcaf06c450bc3533ecba49a3e79b79ef6

ready 後の CI で `static` が `cargo-deny` の yanked crate `ecdsa 0.17.0` で失敗した。差分は Markdown のみで原因は main 側の `Cargo.lock` であり、main では `ecdsa 0.17.1` への修正が入っていたため、merge で `origin/main` を取り込んだ。コンフリクトはなかった。取り込み後の確認は `mise run verify-static` exit 0（shellcheck 136 files / 0 findings）と `mise run pr-size` exit 0（`+216 / -0`）。マージコミットは `agent-gh-resign` が GitHub API で表現できないため署名なしのままである。


## round 3

対象 head: 8be05fd7e2a6ce1955e42818242e9a85329d562b

1. 詰まった箇所: codex round 2 の評価版固定・採点範囲・出典修正に対応した。hatai の判断コメント 7580719430 で scope が確定した。
2. 曖昧だった文: 「確定 must-fix」は最終 head の期待値ではなく意味判断の入力と解釈した。
3. 仮定と解釈: 元 PR で対象外またはマージ前レビュー済みの問題は主採点から外し、補助指標にする。
4. 足りなかった情報・検証手段: `mise run verify` は既知の環境起因で 1 件失敗。`verify-static` exit 0、`pr-size` exit 0（対象 head `8be05fd` では +266 / -0。当時の記録 +223 / -0 は前 head `a64cf67` の値）、CI を正本にする。
5. 改善案: 抽出時に base/head SHA と最終レビュー URL を保存する。


## round 4

対象 head: c4858652d093f782671ea9e275164fb4d4ed8620

1. 詰まった箇所: codex round 3 で、再評価版の表が最終 head を使いながら以前の head のレビューを根拠にしていたことが指摘された。claude round 3（旧 head への遅延結果）では、base set の多くが approve 版に固定されて再現率の分母が消えること、#466 が修正後の版になっていたこと、base.sha を merge-base にする必要があることがより具体的に指摘された。
2. 曖昧だった文: 「最終レビュー」。dismiss 後の最終レビューではなく、期待指摘の根拠となるレビューと解釈し直し、列名を「対象版レビュー」にした。
3. 仮定と解釈: base set は request-changes を出したレビューの `commit_id` を対象版にする。#1012 は対象版レビューに確定 must-fix の根拠が無かったため small 層から外し、同じ層で request-changes の根拠がある #1007 に入れ替えた。known-miss は #466 だけ修正前の版を使い、#286/#562/#705/#888 は最終 head に残る欠陥または補助指標として扱う。`base.sha` はその版の head と merge 直前の base branch tip の merge-base を使う。
4. 足りなかった情報・検証手段: 35 件について `base.sha` が `head.sha` の ancestor であることを `git merge-base --is-ancestor` で確認した。出典レビューの agent/model を表に残した。`mise run verify-static` exit 0（shellcheck 136 files / 0 findings）、`mise run pr-size` exit 0（`+288 / -0`）。
5. 改善案: 評価セット抽出の正規経路に、レビューの `commit_id`、レビュー担当 agent/model、merge-base、後続修正コミットの対応を保存する。


## round 5

対象 head: 9da2ff030771d55797d9306acdf7c6fd33dcdf9e

1. 詰まった箇所: claude round 4 で、#1007 と #610 の対象版レビューが差分の欠陥ではなく外部証拠待ち・CI 失敗を指すこと、同じ head に向いた must-fix を持つレビューが表から漏れていることが指摘された。抽出 JSON を読み直すと、#1007 の唯一の must-fix は PostgreSQL nightly の証拠待ち、#610 の固定版の唯一の must-fix は必須チェック失敗だった。
2. 曖昧だった文: 「確定 must-fix 件数が多い順」。CI 失敗・外部証拠待ち・pr-size だけの版は複製しても欠陥を再現できないため除外し、依存更新だけの PR も外部 release notes 依存になりうるため除外する意味に限定した。同件数は PR 番号の小さい順とした。
3. 仮定と解釈: #1007 は small 層から外し、同じ層で差分内の不整合を指す #248 に替えた。#610 は最終版ではなく、差分の欠陥 4 件が出た `f6f13101df6c` に固定した。#662・#698・#835 で同じ head に向いた must-fix を持つレビューをすべて一次資料に足し、#349・#835 の同内容の再投稿もリンクした。known-miss の調査報告・Issue 行はレビュー commit_id 規則の対象外とした。
4. 足りなかった情報・検証手段: `scripts/review-extract --start 2026-11-12 --end 2026-12-09 --jobs 16` の JSON で、35 行について同じ head に向いた未撤回の must-fix を持つ CHANGES_REQUESTED レビューの漏れが無いことを確認した。35 行とも `base.sha` が `head.sha` の ancestor であり、merge 直前の base tip との merge-base と一致することを確かめた。#117 だけ期間外 merge のため別途 merge commit `e16c0959` で確認した。`mise run verify-static` exit 0（shellcheck 136 files / 0 findings）、`mise run pr-size` exit 0（`+288 / -0`）。
5. 改善案: 評価セット抽出の正規経路に、対象版の全レビュー、must-fix が差分内因か外部証拠待ちかの分類、依存更新だけの PR の除外、重複レビューの正規化を入れる。
