# 手当て・引き継ぎの前の確認

skill `command-team` の「手当て・引き継ぎの前の確認」で、PR や Issue に手を付けるときと、状態を前提にした指示を送るときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

## 受け入れ条件と到達点を確かめる

PR や Issue に手を付けるときは、最初に対象 Issue の受け入れ条件と到達点の状態（「Draft PR の存在をもって完了とする」「マージまで行う」など、skill `write-issue` の受け入れ条件の書き方）を確認する。適用範囲は次の 4 つに限る。

- (a) PR の Draft 解除と Draft への復帰
- (b) PR への main 取り込み（update-branch）と base の変更
- (c) Issue のクローズと再オープン
- (d) 受け入れ条件に触れる Issue 本文の変更

操作が受け入れ条件や到達点の状態と矛盾する場合（例: 到達点が「Draft PR の存在」なのに Draft を解除する）は実行せず、指揮役（代行の場合は hatai）へ報告して止まる。マージとレビュー投稿はこの確認の対象外（マージは「2. 振り分け」の「マージ」の決まりに、レビューの投稿は「2. 振り分け」の担当の決まりに従う）。

PR がすでにあり、そのブランチが `origin` にある引き継ぎ・再開・手当てのスレッドは、runbook の「4. 仕事の始め方」の「既存の PR ブランチを引き継ぐ」の節の形で立てる。

## 状態を前提にした指示

PR の head・approve・QA の合格のどれかがそろっていることを理由に、次の操作（`pr ready`、レビューや QA の再委託、修正の中継、キュー投入の前の連絡）を求める指示を `t3_thread_send` で送るときは、送る直前に GitHub から値を取り直して指示に書く。前の巡回やスレッドの報告で読んだ値を前提のまま送ると、受け取った側が古い head 向けに動く。受け取った側が指示の前提と今の head のずれにすぐ気づいて止まれるようにするためである。

1. 送る直前に skill `pr-watch` の `pr-digest` を出し、`shas` 行を取り直す。行は PR の head の 40 桁の SHA、`pelway-review` の担当ごとの最新の Approve の commit の SHA、`docs/agents/qa-checklist.md` の「合格として数えるもの」の条件を満たす最新の QA の合格の `sha:` を 1 行で出す（読み方は skill `pr-watch` の「digest の行の読み方」）。
2. 取り直した値が指示の前提（approve か QA がその head にそろっていること）と合わなければ、指示を送らず、その PR は巡回で扱い直す（レビューや QA の再委託を要する状態なら、それぞれの手順で委託し直す）。
3. 合うときは、取り直した `shas` 行の値を `前提: head=<SHA> approve:<担当>=<SHA> … qa=<SHA>` の行として指示の本文に書き写す。あわせて、指示の本文に「`前提:` の行の head が、受け取った時点の PR の `headRefOid`（`scripts/agent-gh dev pr view <M> --json headRefOid --jq .headRefOid`）と違えば、この指示を実行せず、今の値（head・approve・QA の sha）を返して止まること」の一文を入れる。受け取った側の止まり方はこの一文で伝える（skill `implement-issue` は変えない）。

この `前提:` の行と一文は、「決まり」の「スレッドに送る指示は、Issue 番号か PR 番号と skill 名だけにする」の例外である。レビュー・QA の委託の `Guard:` の行は、この `前提:` の行とは別のものである（定義は skill `coordinate-review` の「委託・遅延実行タスクの陳腐化ガード」）。
