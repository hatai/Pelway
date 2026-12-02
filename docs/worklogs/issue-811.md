# Issue #811 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 利用の上限で失敗した委託を手で予約して再委託し、自動で再開される実行と重複する
  確かめ方: `scripts/tests/review-delegation-docs.test.sh`（wording pin）と、PR 本文に引用する手順 8 の文
- 失敗の筋: 自動で再開された古い head の実行を待ち、今の head のレビューがいつまでも始まらない
  確かめ方: `scripts/tests/review-delegation-docs.test.sh`（wording pin）と、PR 本文に引用する手順 8 の文
- 失敗の筋: 利用の上限による failed を 2 回連続の failed に数え、再開できる委託で停止する
  確かめ方: `scripts/tests/review-delegation-docs.test.sh`（wording pin）と、手順 9 の `failed` の扱いとの照合

## 失敗の筋（最終）

- 失敗の筋: 利用の上限で失敗した委託を手で予約して再委託し、自動で再開される実行と重複する
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 8 に「自動で再開される」「手で予約しない」があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: 自動で再開された古い head の実行を待ち、今の head のレビューがいつまでも始まらない
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 8 に Guard と再委託の時機があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: 利用の上限による failed を 2 回連続の failed に数え、再開できる委託で停止する
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 8・手順 9・「止まる条件」の表で同じ除外になっていることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: 手順 8 だけに説明を足し、手順 9 の「それ以外は 1 回だけ再委託する」と食い違う
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 9 に「利用の上限による failed は手順 8 の扱いに従う」があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる

実装前の筋のうち外したものはない。実装中に「手順 9 との食い違い」の筋を足した。

## 実装者メモ（round 1）

対象 head: f2f8c49be3a10562606455a909e347b7167ae5c1

1. 詰まった箇所: 手順 8・9: 手順 8 への追加だけでは「止まる条件」の 2 回連続 failed の例外列挙と食い違うため、同じ除外を止まる条件にも足し、手順 9 は手順 8 への参照に留めた。
2. 曖昧だった文: 「`implement-issue` の手順 8 に、利用の上限による failed の扱い（自動の再開、Guard、手で予約しない、委託し直す時機、2 回連続の数え方）が書いてある」（Issue #811「受け入れ条件」）
3. 仮定と解釈: 「手順 8 に書く」を本文の記述の置き場と解釈し、手順 9 では扱いを複写せず参照だけにした。選ばなかった解釈: 手順 9 にも同じ説明を全文で書く。
4. 足りなかった情報・検証手段: 利用の上限の failed を実際に起こす検証手段はなく、確認は wording pin と引用による意味の照合まで。`delegate_task` の limit-resume の確認は #734 の記録を根拠にする。初回の `mise run verify` は sandbox の `/tmp` が nobody 所有で `verify-run.test.sh` に落ちたため、自分が所有する一時ディレクトリを `TMPDIR` にしてやり直した。
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に「別の手順で扱う失敗は、再委託・停止条件との関係を受け入れ条件に書く」を足す。

使ったスキル: implement-issue, writing-for-agents, write-pull-request

## 失敗の筋の見直し（round 2）

- 失敗の筋: Guard の適用範囲を再委託に限ったまま「Guard が head のずれを止める」と書き、初回委託の自動再開がずれた head を古い委託記録の `run=` でレビューする
  確かめ方: `.agents/skills/implement-issue/SKILL.md` と `.agents/skills/command-team/SKILL.md` で初回を含む委託に Guard を付けることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で文言の存在を確かめる
- 失敗の筋: PR 本文のリスク欄が diff と食い違い、レビュー担当が変更面を誤解する
  確かめ方: PR 本文のリスク欄が `scripts/tests/review-delegation-docs.test.sh` の変更を隠さずに書かれていることをレビュー担当が読む

## 失敗の筋（round 2 の最終）

- 失敗の筋: 利用の上限で失敗した委託を手で予約して再委託し、自動で再開される実行と重複する
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 8 に「自動で再開される」「手で予約しない」があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: 自動で再開された古い head の実行を待ち、今の head のレビューがいつまでも始まらない
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 8 に Guard と再委託の時機があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: 利用の上限による failed を 2 回連続の failed に数え、再開できる委託で停止する
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 8・手順 9・「止まる条件」の表で同じ除外になっていることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: 手順 8 だけに説明を足し、手順 9 の「それ以外は 1 回だけ再委託する」と食い違う
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 9 に「利用の上限による failed は手順 8 の扱いに従う」があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: Guard の適用範囲を再委託に限ったまま「Guard が head のずれを止める」と書き、初回委託の自動再開がずれた head を古い委託記録の `run=` でレビューする
  確かめ方: `.agents/skills/implement-issue/SKILL.md` と `.agents/skills/command-team/SKILL.md` で初回を含む委託に Guard を付けることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で文言の存在を確かめる
- 失敗の筋: PR 本文のリスク欄が diff と食い違い、レビュー担当が変更面を誤解する
  確かめ方: PR 本文のリスク欄が `scripts/tests/review-delegation-docs.test.sh` の変更を隠さずに書かれていることをレビュー担当が読む

round 1 の最終版にある筋は、この round の差分でも残す。消した筋はない。

## 実装者メモ（round 2）

対象 head: 04726015d32085a4cb44e3d8251a7a25e552afbc

1. 詰まった箇所: 手順 8: Guard が付く委託の範囲を再委託に限ったまま、手順 8 の追加文では Guard が一般に効くように書いていた
2. 曖昧だった文: 「再委託（同じ PR の 2 回目以降の委託）と、委託を後から出す遅延実行タスクでは、task の 2 行の後に `Guard:` の行（実行時点の head と成果の有無を確かめ、外れていれば何もせず終了する定型文）を足す。」（.agents/skills/implement-issue/SKILL.md「8. レビューを委託する」）
3. 仮定と解釈: 文を再委託に限定するだけでは、Guard なしの自動再開がずれた head に投稿したあと、その投稿が Guard の (b) に残り、新しい委託も止まると解釈した。そのため初回を含む委託に Guard を付ける。選ばなかった解釈: 手順変更を避け、追加文を Guard のある再委託に限定するだけにする
4. 足りなかった情報・検証手段: limit-resume した初回委託が head 移動後にどの SHA をレビューするかは T3 の実挙動を確かめる手段がなく、ずれた head を見ない構造にして確認不要にした
5. 改善案: `.agents/skills/write-issue/SKILL.md`の「受け入れ条件の書き方」に「手順の対象範囲（初回か再委託か）を受け入れ条件に書く」を足す

使ったスキル: implement-issue, writing-for-agents, write-pull-request

## 実装者メモ（round 3）

対象 head: 68580f90675a63c4ba8d51f6931fb0bfcc31035f

1. 詰まった箇所: 手順 8: `task` の例が最初の 2 行だけなのに「次の 2 行にする」と読め、Guard の行をどう足すか分かりにくかった。検証では `conductor-rebuild.test.sh` が一時 worktree の掃除の影響で一度だけ落ち、単体と再実行では通った。
2. 曖昧だった文: 「`delegate_task` で、ラウンドごとに新規に委託する（同じ委託への追記送信はしない）。task は次の 2 行にする（1 行目が skill 指示、2 行目が割り当ての行）:」（.agents/skills/implement-issue/SKILL.md「8. レビューを委託する」）
3. 仮定と解釈: `task` の例は Guard を足す前の雛形と解釈し、例と呼び出し側の両方にその旨を書いた。選ばなかった解釈: Guard を含む 3 行以上の完全な例に差し替える（head・成果の条件は委託ごとに変わるため固定例にできない）。
4. 足りなかった情報・検証手段: 利用の上限かどうかの確かめ方は文言に無く、`t3_thread_read`（`view: activity`）の error で確かめる手順を足した。verify の失敗は単体実行と再実行で再現しないことまでの確認で、恒久な flake の原因切り分けはしていない。
5. 改善案: `.agents/skills/write-issue/SKILL.md`の「受け入れ条件の書き方」に「例が雛形の一部だけを示すときは、残りをどこで足すかを受け入れ条件に書く」を足す。

使ったスキル: implement-issue, writing-for-agents, write-pull-request

## 実装者メモ（round 4）

対象 head: fe3e7fed0feb213d4fbd48f93e0e4ee1495567eb

1. 詰まった箇所: 手順 9「Approve のとき」: 直す対象が PR 本文だけの [文書のずれ] で、本文の編集では head が動かず、同じ head への再委託は Guard (b) で止まる。
2. 曖昧だった文: 「有効な Approve のレビュー（複数の担当ならその全員）の nit に、行頭が `[文書のずれ]` のものが残っていれば、`pr ready` の前に直す。手順 5（実装者メモ）と手順 6（verify・コミット・push）をやり直し、ラウンドサマリーをコメントしてから、手順 8 でレビューを再委託し、この「Approve のとき」をやり直す。」（.agents/skills/implement-issue/SKILL.md「9. レビュー結果を処理する」）
3. 仮定と解釈: PR 本文だけの修正でも手順 5・6 をやり直す明文どおりメモだけのコミットで head を進め、pr-size はその push 後に測って本文へ書くと解釈した。選ばなかった解釈: 本文だけを編集して同じ head に再委託する（Guard (b) で委託が止まり、レビューが進まない）。
4. 足りなかった情報・検証手段: 本文だけの [文書のずれ] のときにメモだけのコミットで head を進める例は手順書に無く、Guard (b) の文言から必要と判断した。pr-size は `mise run pr-size` で確かめる。
5. 改善案: `.agents/skills/implement-issue/SKILL.md`の「9. レビュー結果を処理する」に「PR 本文だけを直す round でもメモだけのコミットで head を進め、pr-size はその head で測って本文を更新する」を足す。

使ったスキル: implement-issue, writing-for-agents, write-pull-request
