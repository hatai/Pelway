# Issue #1233 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: hard rule の適用範囲を狭めるつもりが、fleet の実装・レビュー・QA が使う bot 名義の守りまで弱め、素の `gh` への黙ったフォールバックを許す文面になる
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、範囲限定と黙ったフォールバック禁止の両方の文言を確認する
- 失敗の筋: `docs/dev-environment.md` に tier ごとの参加方法だけを足し、Issue #1231・#1232 の未マージの実装をすでに使える経路として書いて、文書とコードが食い違う
  確かめ方: 同じテストで「導入予定」と現行経路の区別を確認し、PR 本文で両 PR との追随が必要な旨を明記する
- 失敗の筋: `AGENTS.md`・`agent-team.md`・各 skill・`invariants.md` のどれかだけを直し、ほかには「agent-gh 以外を一切認めない」意味に読める記述が残る
  確かめ方: `rg -n '素の `gh`|素の `git push`|人間の `gh` ログイン|scripts/agent-gh <dev\\|review>' AGENTS.md docs/superpowers/specs/agent-team.md docs/agents .agents/skills` のヒットを 1 件ずつ読み、適用範囲が書かれていることを確認する
- 失敗の筋: 外部サンドボックスや人間の共同開発者の参加を開く文面にした結果、その PR を実装担当が引き継ぐ運用と読め、fleet 外の作成者の PR のレビュー・QA の担い手が曖昧になる
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、fleet 外の PR は指揮役がレビューへ回し、レビューと QA が fleet の bot 名義であることの文言を確認する

## 失敗の筋（最終）

- 失敗の筋: hard rule の適用範囲を狭めるつもりが、fleet の実装・レビュー・QA が使う bot 名義の守りまで弱め、素の `gh` への黙ったフォールバックを許す文面になる
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、範囲限定と黙ったフォールバック禁止の両方の文言を確認する
- 失敗の筋: `docs/dev-environment.md` に tier ごとの参加方法だけを足し、Issue #1231・#1232 の未マージの実装をすでに使える経路として書いて、文書とコードが食い違う
  確かめ方: 同じテストで「導入中」と現行経路の区別を確認し、PR 本文で両 PR との追随が必要な旨を明記する
- 失敗の筋: `AGENTS.md`・`agent-team.md`・各 skill・`invariants.md` のどれかだけを直し、ほかには「agent-gh 以外を一切認めない」意味に読める記述が残る
  確かめ方: `rg -n '素の `gh`|素の `git push`|人間の `gh` ログイン|scripts/agent-gh <dev\|review>' AGENTS.md docs/superpowers/specs/agent-team.md docs/agents .agents/skills` のヒットを 1 件ずつ読み、適用範囲が書かれていることを確認する
- 失敗の筋: 外部サンドボックスや人間の共同開発者の参加を開く文面にした結果、その PR を実装担当が引き継ぐ運用と読め、fleet 外の作成者の PR のレビュー・QA の担い手が曖昧になる
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、fleet 外の PR は指揮役がレビューへ回し、レビューと QA が fleet の bot 名義であることの文言を確認する
- 失敗の筋: fleet 外の作成者の PR を指揮役のレビュースレッドに加えたまま、通知の検証がすべての PR の作成者を `app/pelway-dev` と仮定し、外部 PR のレビュー報告を不正とみなす
  確かめ方: 同じテストで `docs/agents/notify-payloads.md` が実装担当の完了報告と fleet 外 PR のレビュー報告を分けていることを確認する

外した筋: なし（実装前の 4 件はすべて最終差分に関係するため残し、通知の検証の筋を実装中に足した）

## 実装者メモ（round 1）

対象 head: 0e59c1fc4be32ad9a7a2e5b061b64ab3ca98ceec

1. 詰まった箇所: 手順 6: sandbox の `/tmp` の所有者が `nobody` で、`dir_chain_safe` が許す自分または root の所有ではないため `.agents/skills/verify-pelway/verify-run.test.sh` が `make_run_dir` で失敗した。`TMPDIR=/dev/shm/p1233-tmp` では同じテストが通ることを確認した。
2. 曖昧だった文: 「agent-gh（ボット名義）が必須なのは、エージェントチームのロール名義が要る操作だけ：dev 名義の実装 push・PR 作成、review 名義のレビュー、qa 名義の QA コメント。」（Issue #1233「新しい線引き」）
3. 仮定と解釈: この文は名義が要る操作の境界であり、fleet の役割として動くエージェントが読み取りなどでは素の `gh` を使ってよい意味ではないと解釈した。fleet 内では従来どおり GitHub 操作を `agent-gh` に通し、fleet 外の参加経路だけを開く解釈を選び、役割内でも bot 名義が要らない操作は素の `gh` に開く解釈は選ばなかった。
4. 足りなかった情報・検証手段: Issue #1231・#1232 が未マージのため、注入トークンの項目名と preflight の項目名は確定していない。また `scripts/agent-gh dev api --paginate repos/hatai/Pelway/rulesets` では `agent-signed-commits` が見つからず、文書では署名 ruleset を現行の有効状態ではなく必要な安全網として書いた。
5. 改善案: `docs/agents/agent-rulesets.md`の「境界と残る制限」に「collaborator tier を開く前に `agent-signed-commits` ruleset が active であることを確認する」

使ったスキル: implement-issue、write-pull-request、`.agents/skills/diagnosing-bugs`（verify-run.test.sh の環境依存の失敗の切り分け）

## 失敗の筋の見直し（round 2）

変化あり（理由: round 1 のレビューで、fleet 外の PR の認可条件が「fleet の bot ではない」だけでは不十分なこと、`agent/` で始まるブランチ名の扱いが review-pr の名義照合と衝突することが示された）。追加した筋は「失敗の筋（round 2 の最終）」に残す。

## 失敗の筋（round 2 の最終）

- 失敗の筋: fleet 外の PR を自動化に載せる条件を「作成者が `app/pelway-dev` ではない」だけにし、任意の fork PR が fleet のレビュー・QA と `automerge` の経路に入る
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、`isCrossRepository`・main の `[external_participants]`・条件を外れたときのエスカレーション・`automerge` の承認要否を hatai が決める文言を確認する
- 失敗の筋: fleet 外の作成者に `agent/` で始まるブランチを許し、review-pr の名義照合と衝突して毎ラウンド must-fix になるか、名義の守りを外す方向に誘導する
  確かめ方: 同じテストで、fleet 外の作成者が `agent/` 以外のブランチを使い、`agent/` の fleet 外 PR を名義の食い違いとして人間に確かめる文言を確認する
- 失敗の筋: fleet 外の PR の例外を足すときに通知の作成者照合自体を外し、指揮役自身の PR と外部投入のレビュー報告まで未照合になる
  確かめ方: 同じテストで、作成者が `app/pelway-dev` であることを確かめ、例外が fleet 外の作成者の PR のレビュー報告だけに限られる文言を確認する

外した筋: なし（round 2 で足した 3 件はどれも最終差分に関係する）

## 実装者メモ（round 2）

対象 head: 7bef686b16b9c34051ff14652820178dca5ae457

1. 詰まった箇所: 手順 6: `mise run verify` で `scripts/tests/conductor-rebuild.test.sh` の `existing agent-team.toml untouched` が失敗した。fixture の worktree は HEAD から作るのに期待値が汚れた作業ツリーの `agent-team.toml` を読んでおり、`agent-team.toml` を変える round ではコミット前の verify が必ず失敗する状態だった。期待値を `git show HEAD:agent-team.toml` に直した。codex のレビューは修正着手時点では未提出だった。
2. 曖昧だった文: 「作成者が hatai の決めた一覧（`agent-team.toml` など）に載る collaborator かプラットフォーム連携の名義であること」（round 1 のレビュー must-fix）
3. 仮定と解釈: 一覧は main の承認済みの版の `agent-team.toml` の `[external_participants]` に置き、`collaborators` と `platform_identities` は空配列から始める解釈を選んだ。これは新しい名義を許可しない既定拒否で、具体名義の追加は hatai の決定に残す。`automerge` 前の hatai 承認の要否は決めず、hatai の決定を確認できないときは人間に確かめる手順にした。review-pr の `agent/` と作成者の照合は緩めなかった。一覧の形は `scripts/agent-team-config` の検証に足し、local で上書きできないことを試験で固定した。
4. 足りなかった情報・検証手段: 外部 sandbox のプラットフォーム連携が使う具体的な `author.login` は Issue とレビューに無い。また codex の round 1 レビューは修正着手時点で未提出だった。
5. 改善案: main の承認済みの版の `[external_participants]` を読み出す helper を `scripts/agent-team-config` に足し、指揮役が TOML を直接読まないようにする。

使ったスキル: implement-issue、receiving-code-review、write-pull-request、`.agents/skills/diagnosing-bugs`（conductor-rebuild の dirty tree 依存の切り分け）

## 失敗の筋の見直し（round 3）

変化あり（理由: round 2 のレビューで、認可の確認がレビュー投入時だけで QA・マージまで効かないこと、hatai の承認要否の出典と現 head への結び付けがないこと、関連 Issue・Draft 解除から QA への経路・ラウンドの数え方が未規定なことが示された）。追加した筋は「失敗の筋（round 3 の最終）」に残す。

## 失敗の筋（round 3 の最終）

- 失敗の筋: 認可された fleet 外の作成者のレビューが済んだあとに main の `[external_participants]` から外されても、レビュー投入時だけの照合では QA と `automerge` が進む
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、QA の委託前と `automerge` の付与・付け直しの前に最新の承認済み main で確かめ直す文言を確認する
- 失敗の筋: fleet 外の作成者が書ける PR 本文やコメントを hatai の決定と読み違え、または hatai の承認が古い head に向いたまま `automerge` に進む
  確かめ方: 同じテストで、決定として数える出典を main の `docs/agents/decisions.md` と hatai 作・未編集の所定の PR コメントに限り、`required=yes` では現 head の `commit_id` に向いた hatai の `APPROVED` を要する文言を確認する
- 失敗の筋: fleet 外の PR に関連 Issue が無く、review-pr と QA が使う受け入れ条件の判定基準が無いまま自動化に載る
  確かめ方: 同じテストで、`closingIssuesReferences` の Issue に `## 受け入れ条件` があることを認可条件に含める文言を確認する
- 失敗の筋: 同じ head の複数レビューやコンフリクトの解消を含まない main の取り込みでラウンドが膨らみ、round 4 の停止や admin マージ条件に早く達する
  確かめ方: 同じテストで、有効な `pelway-review[bot]` の投稿と `pelway-dev[bot]` のサマリーで数え、同じ head の複数レビューを 1 ラウンドにまとめ、main の取り込みだけでは増やさない文言を確認する
- 失敗の筋: fleet 外の Draft PR が Approve されても、指揮役が Draft を外せず、Draft 解除と必須チェックの完了から QA への経路が無い
  確かめ方: 同じテストで、`ready_for_review` の通知・同じ head の verify の `workflow_run` 成功の通知または次の巡回で必須チェックを確かめて QA に進む文言を確認する
- 失敗の筋: sandbox tier に未提供の注入トークンを使える経路として書き、外部 sandbox が存在しない認証経路を前提にする
  確かめ方: 同じテストで、sandbox tier がプラットフォーム連携だけで、注入トークンは Issue #1231 で追加予定・未提供と書かれていることを確認する
- 失敗の筋: local の `[external_participants]` に重複した login を書いたとき、将来の合成の回帰で共有の認可一覧に混入しても警告と終了コードだけの検査では見落とす
  確かめ方: `bash scripts/tests/agent-team-config.test.sh` で、local の重複 login を含む一覧が無視され検証が通ること（合成に混入すれば重複として失敗すること）を確認する

外した筋: なし（round 3 のレビューで示された筋はどれも最終差分に関係する）

## 実装者メモ（round 3）

対象 head: 646ffd8f88b097a6f09fa0b5ba26e9a72c2ef593

1. 詰まった箇所: 手順 4: 文書と wording pin を同じ round で直したため、更新済みテストを `scripts/red-check HEAD --keep scripts/tests/agent-gh-scope-docs.test.sh -- bash scripts/tests/agent-gh-scope-docs.test.sh` で前の実装に当て、認可の再確認・関連 Issue・Draft 解除から QA への経路などの pin が round 2 の head では落ちることを確認した。`agent-team-config` の local 重複 fixture は、現行の合成が当該キーを既に無視するため red にはならず、将来の合成回帰を止める regression test として足した。
2. 曖昧だった文: 「hatai 本人の決定を確かめる出典を指定し、「要」の場合は同じ head への hatai の承認を確認してからキューに入れると明記してください。要否の決定そのものは hatai に残してください。」（round 2 の Codex レビュー must-fix）
3. 仮定と解釈: 決定の出典は main の承認済みの版の `docs/agents/decisions.md` と、対象 PR の hatai 作・未編集で本文先頭が `external-pr-automerge-approval` marker のコメントに限る解釈を選んだ。両方が食い違う・複数ある・読めないときは決定を確認できないとして進まない。関連 Issue は `closingIssuesReferences` に載るものに限定し、少なくとも 1 つに `## 受け入れ条件` があることを要ると解釈した。Draft 解除は指揮役が代行せず、作成者の操作と通知に結び付ける解釈を選んだ。
4. 足りなかった情報・検証手段: `[external_participants]` は空で、実際の fleet 外 PR・`ready_for_review` 通知・hatai の `external-pr-automerge-approval` 決定を使う実行例が無い。notification payload の `head_sha` と workflow の trigger はコードで確認したが、実イベントの端到端は未検証。
5. 改善案: `docs/agents/command-team-details.md`の「fleet 外の作成者の PR」に「認可条件と hatai の承認要否を機械的に読み出す helper を `scripts/agent-team-config` か専用 script に足し、指揮役が TOML・コメント・レビューを手で組み合わせないようにする」

使ったスキル: implement-issue、receiving-code-review、write-pull-request

## 失敗の筋の見直し（round 4）

変化あり（理由: round 3 のレビューで、QA 待ち条件の照合が通知経路ごとに欠けること、関連 Issue のリポジトリと一意性が未確定なこと、修正 push 後の再レビュー経路が無いこと、認可済みの作成者自身によるマージ・ラベル操作を fleet 手順が止めないこと、`ready-for-agent` の付与者を確かめないと名義追加の根拠を偽装できること、対象語 grep が長いコマンド内のヒットを落とすことが示された）。追加した筋は「失敗の筋（round 4 の最終）」に残す。

## 失敗の筋（round 4 の最終）

- 失敗の筋: fleet 外の PR の QA 入口が verdict・Draft 解除・verify 成功・巡回でばらばらで、`needs-human` や現 head への必須レビューがそろわない PR を QA に送る
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、各入口が「マージの条件」の現 head の QA 待ち判定に合流し、必須チェックを確かめ直す文言を確認する
- 失敗の筋: `closingIssuesReferences` のリポジトリを見ずに Issue 番号だけを使い、他リポジトリの参照や複数候補から誤った受け入れ条件をレビュー・QA の基準にする
  確かめ方: 同じテストで、認可・レビュー・QA が hatai/Pelway のちょうど 1 件の同じ対象 Issue を使う文言を確認する
- 失敗の筋: 認可済みの作成者が Request changes 後に修正を push しても、通知が digest 止まりで再レビューに進まず、古い Approve のまま QA・マージへ進む
  確かめ方: 同じテストで、`synchronize` 通知から現 head・認可・既存委託・非マージ差分を確かめて再レビューへ進む手順の文言を確認する
- 失敗の筋: 書き込み権限を持つ認可済みの作成者が自分でマージするかラベルを操作し、fleet のレビュー・QA・承認のゲートを通らずに main へ入れる
  確かめ方: 同じテストで、この残るリスクと、名義追加の決定に GitHub 側の強制か hatai の受け入れを含める文言を確認する
- 失敗の筋: 書き込み権限を持つ参加者が自分で付けたラベルや編集・削除後の証拠を hatai の決定に見せかけ、認可一覧を広げる PR を通す
  確かめ方: 同じテストで、決定コメントの作成者と未編集、ラベル付与の actor と後続の取り消しが無いことを指揮役とレビュー担当が確かめる文言を確認する
- 失敗の筋: 停止条件の grep をバッククォートまで含む完全一致にし、長いコマンドの一部に出る対象語を見落とす
  確かめ方: PR 本文に、バッククォートを外した `grep -RInF` のコマンドとヒットごとの範囲確認を記載する

外した筋: なし（round 4 のレビューで示された筋はどれも最終差分に関係する）

## 実装者メモ（round 4）

対象 head: 7309680b241b94d777c8445948c85f4d5473b447

1. 詰まった箇所: docs/agents/grokbot-runbook.md: verdict・Draft 解除・verify 成功・巡回の 4 入口に個別の QA 条件が残り、共通の現 head 判定へ合流させる構成に直すまで文言が循環した。`scripts/red-check 58a5e1f34c1d083dc5472c243b8f909be36492b9 --keep scripts/tests/agent-gh-scope-docs.test.sh -- bash scripts/tests/agent-gh-scope-docs.test.sh` は終了コード 1 で、round 3 の head では今回の pin が落ちることを確認した。手順 6 の 1 回目の `mise run verify` では `scripts/tests/conductor-rebuild.test.sh` の成功経路の 9 件が落ちたが、同じ試験の単独実行は通り、変更を加えずにやり直した 2 回目の `mise run verify` は終了コード 0 だった。
2. 曖昧だった文: 「修正 push の通知か、fleet 外 PR を明示して追跡する巡回から、現在の head・認可・既存の委託を確かめて再レビューへ進める手順を定めてください。」（round 3 の Codex レビュー must-fix）
3. 仮定と解釈: 対象 Issue は `closingIssuesReferences` のうち hatai/Pelway のものがちょうど 1 件に限定し、認可・レビュー・QA で同一と解釈した。名義追加の根拠は Issue か PR の hatai 作・未編集コメント、または後続の取り消しが無い hatai のラベル付与に限り、決定には自己マージの残るリスクへの GitHub 側の強制か受け入れを要すると解釈した。マージコミットだけの head 更新や、後退・別系統への書き換えで非マージ差分が 0 件に見える場合は、競合解消や書き換えの有無を git だけでは確実に区別できないとして人間へ回し、非マージ差分がある場合だけを再レビューに回す解釈を選んだ。grep の対象に残る計画・作業ログは現在の運用ルールではない歴史的資料と解釈し、ヒットごとにその範囲を記録する。
4. 足りなかった情報・検証手段: `[external_participants]` が空のため実際の fleet 外 PR で通知から再レビュー・QA までを端から端では確かめられない。GitHub 側でマージできる人とラベルを付けられる人を絞る設定の有無、プラットフォーム連携 App の権限もこの環境からは確かめていない。
5. 改善案: `docs/agents/command-team-details.md`の「fleet 外の作成者の PR」に「認可条件・通知の head・最終レビュー head・非マージ差分・名義追加の根拠を 1 回で読み出す helper を足し、指揮役が複数の API 応答を手で組み合わせないようにする」

使ったスキル: implement-issue、receiving-code-review、write-pull-request、`.agents/skills/diagnosing-bugs`（conductor-rebuild の verify 内だけの失敗の切り分け）

## 失敗の筋の見直し（round 5）

変化あり（理由: round 4 のレビューで、Issue 本文やラベルの timeline だけでは名義追加と残るリスクへの hatai の決定内容を固定できないこと、削除だけの取消しまで追加時の決定に阻まれること、同じ head のまま対象 Issue や受け入れ条件が変わるとレビュー・QA・キュー投入の基準がずれること、`synchronize`・`ready_for_review` から人間の判断待ちを見ずに再レビューへ進むことが示された）。追加した筋は「失敗の筋（round 5 の最終）」に残す。

## 失敗の筋（round 5 の最終）

- 失敗の筋: 名義追加の根拠を Issue 本文やラベルの timeline に置き、本文の編集や actor の偽装で、追加する login・一覧・残るリスクへの判断を hatai の決定に見せかける
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、本文先頭の `external-participants-add` marker を持つ hatai 作・未編集コメントだけを決定内容に使い、PR の追加・置換分との一致と削除だけの取消しの例外を確認する文言を確かめる
- 失敗の筋: login を `collaborators` から `platform_identities` へ移す変更を新しい login の追加と見なさず、人間の共同開発者とプラットフォーム連携の名義の区別を hatai の決定なしに変える。同じ login を両方の一覧に残し、どちらの名義として扱うかも曖昧にする
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、base と head で所属する一覧が変わる login に決定コメントを要し、同じ login を両方の一覧に入れない文言を確かめる。`bash scripts/tests/agent-team-config.test.sh` で、両方の一覧に同じ login がある設定が検証で失敗することを確かめる
- 失敗の筋: 同じ head のまま `closingIssuesReferences` や Issue の受け入れ条件が変わり、レビュー・QA・`automerge` が別々の基準を現 head の判定として使う
  確かめ方: 同じテストで、external-pr-scope が対象 head・対象 Issue・受け入れ条件の写しを結び付け、レビューと QA の `Scope:` と現行記録の一致を確かめる文言を確認する
- 失敗の筋: external-pr-scope の読み取り先やプレースホルダを Issue・PR で取り違え、正しい記録があってもレビューが常に invalid になる、または別のコメントを現行記録にする
  確かめ方: 同じテストで、review-pr が対象 PR のコメントを読み、無効時は投稿せず `error: external-pr-scope invalid` で返す文言を確認する
- 失敗の筋: `synchronize` や `ready_for_review` の通知だけを見て、PR・Issue の `needs-human` や記録済みの人間の判断待ちが残るまま新しいレビューを立てる
  確かめ方: 同じテストで、新しいレビューの前にラベル・patrol-state・巡回記録を確かめ、判断待ちが解消していなければ立てない文言を確認する
- 失敗の筋: 巡回が `agent/` のブランチだけを見て、認可候補の fleet 外 PR の変化を通知の代わりの出力に載せない
  確かめ方: `bash scripts/tests/conductor-watch.test.sh` で、本体リポジトリかつ hatai/Pelway の関連 Issue がちょうど 1 件の fleet 外 PR を出し、fork と関連 Issue の無い PR を出さないことを確かめる
- 失敗の筋: QA では external-pr-scope 無効を fail と扱い、正しい記録を残す前の不合格が現 head の判定として残る
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、無効時は pass / fail を投稿せず判定不能として委託元へ報告する文言を確認する

外した筋: なし（round 4 のレビューで示された筋はどれも最終差分に関係する）

## 実装者メモ（round 5）

対象 head: 6c8e3e93b07cb6f49de45895f5daa9c029f1e312

1. 詰まった箇所: 手順 4 と手順 6: `scripts/red-check HEAD --keep scripts/tests/agent-gh-scope-docs.test.sh -- bash scripts/tests/agent-gh-scope-docs.test.sh` は終了コード 1 で、round 4 の head では決定コメント・取消し・external-pr-scope・人間の判断待ちの pin が落ちることを確認した。`scripts/red-check HEAD --keep scripts/tests/conductor-watch.test.sh -- bash scripts/tests/conductor-watch.test.sh` も終了コード 1 で、fleet 外候補 PR の巡回出力の 3 件が落ちることを確認した。11:41 JST の決定が届く前に、前の決定どおり must-fix を除く通常コミット `fdd9562483e8e947a385bc6601fb882a7dcd3c1a`・`2eeb3dc022af0443a6246eb16a4ecfbb7ac05bb1` を push 済みだったため、force push と履歴の書き換えを避け、`a15ddbf53d979b4d01ef7d54da207e57bf860e64` の tree を通常コミット `e1425b303788fbce6e8adb4cd7f51cbe91b6d29e` で復元した。自動再署名で `6c8e3e93b07cb6f49de45895f5daa9c029f1e312` に付け替わった。
2. 曖昧だった文: 「a15ddbf5 にすでに取り込まれている round 4 の認可まわりの must-fix 5 件の修正は、そのまま #1240 に含めて進める」（hatai の決定、2026-12-17 11:41 JST）
3. 仮定と解釈: `a15ddbf5` には must-fix 5 件と `[文書のずれ]` nit 3 件への対応が一緒に入っていたため、最終 tree はその全体を復元する解釈を選んだ。nit のうち巡回検知は、通知経路だけを明記する形ではなく、本体リポジトリかつ hatai/Pelway の関連 Issue がちょうど 1 件の fleet 外 PR を巡回出力に載せ、その対象の取り方を文書化する形にした。取消しは、login を削るだけで新しい login を足さず残る login の所属一覧も変えない変更に限り、追加時の決定コメントを要しないと解釈した。
4. 足りなかった情報・検証手段: `[external_participants]` は空のままで、実際の fleet 外 PR、external-pr-scope の実コメント、`ready_for_review` や `synchronize` の実通知を使う端到端の確認はできていない。`a15ddbf5` は最初の再署名失敗で未署名のまま履歴に残り、通常の fast-forward だけでは既存コミットへ署名を付け直せない。GitHub 側で自己マージやラベル操作をどこまで強制できるかも、この環境からは確かめていない。
5. 改善案: `docs/agents/command-team-details.md`の「fleet 外の作成者の PR」に「external-pr-scope の投稿・読み出し・現行記録の照合を行う helper を足し、指揮役・レビュー担当・QA がコメントと Issue 本文を手で組み合わせないようにする」

使ったスキル: implement-issue、receiving-code-review、write-pull-request

## 失敗の筋の見直し（round 6）

変化あり（理由: round 5 のレビューで、`external-participants-add` の決定コメントが対象 PR にも時点にも結び付かず、取り消し後に古い marker を別 PR で使い回せること、Dependabot・Renovate の依存更新 PR が fleet 外の作成者の定義に入り「Dependabot の PR の扱い」と食い違うことが示された）。追加した筋は「失敗の筋（round 6 の最終）」に残す。

## 失敗の筋（round 6 の最終）

- 失敗の筋: hatai が名義を外した後でも、閉じた Issue を開き直して残った古い `external-participants-add` marker を根拠に、別 PR で同じ login を新しい決定なしに認可一覧へ戻す
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、決定コメントを対象 PR のコメントだけから読み、対象 Issue のコメントやほかの PR のコメントを使わない文言を確かめる
- 失敗の筋: Dependabot・Renovate の依存更新 PR を fleet 外の作成者の PR とみなし、外部参加者の認可条件・external-pr-scope・QA 条件に回して「Dependabot の PR の扱い」の通常の PR として扱う決まりと食い違わせる
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、依存更新 bot を fleet 外の作成者の定義から外す文言を確かめる。`bash scripts/tests/conductor-watch.test.sh` で、Dependabot・Renovate の PR を fleet 外候補として出力しないことを確かめる

外した筋: なし（round 5 のレビューで示された 2 件はどちらも最終差分に関係する）

## 実装者メモ（round 6）

対象 head: 86278f79faa1cea9dddaa83a7f49c522946f8b51

1. 詰まった箇所: 手順 4: `bash scripts/red-check HEAD --keep scripts/tests/agent-gh-scope-docs.test.sh -- bash scripts/tests/agent-gh-scope-docs.test.sh` は終了コード 1（14 件の pin 不足）、`bash scripts/red-check HEAD --keep scripts/tests/conductor-watch.test.sh -- bash scripts/tests/conductor-watch.test.sh` も終了コード 1（依存更新 bot の 1 件）で、round 5 の head では今回の試験が落ちることを確認した。手順 6 の 1 回目の `mise run verify` は `TMPDIR` 未指定で `/tmp` の親がほかの利用者から書けるため `verify-run.test.sh` の 6 件が落ちた。`TMPDIR=/dev/shm` では同じ試験の単独実行と 2 回目の `mise run verify`（424.85s）が終了コード 0 だった。
2. 曖昧だった文: 「直し方: 決定コメントを対象 PR に結び付けてください。」（round 5 の Claude レビュー must-fix）
3. 仮定と解釈: marker に `pr=<PR 番号>` を足すより、数えるコメントを対象 PR のものに限る形を選んだ。Issue の古い marker は根拠に使えず、決定はその PR を対象にしたものと読める解釈を選んだ。依存更新 bot は GitHub の表示で `dependabot[bot]`・`app/dependabot`・`renovate[bot]`・`app/renovate` の両系統がありうると仮定し、4 つとも fleet 外の作成者と巡回候補から外した。
4. 足りなかった情報・検証手段: `[external_participants]` は空で、実際の fleet 外 PR に対する `external-participants-add` の端到端は確かめていない。依存更新 bot の `gh pr view --json author` の表示は、マージ済み PR #1168（`app/dependabot`）と #1254（`app/renovate`）で確かめたが、open PR や `[bot]` 形の実例では確かめていない。
5. 改善案: `docs/agents/command-team-details.md`の「fleet 外の作成者の PR」に「`external-participants-add` の対象 PR への結び付けと login・list・残るリスクへの選択を機械的に検査する helper を足し、指揮役とレビュー担当が API 応答を手で組み合わせないようにする」

使ったスキル: implement-issue、receiving-code-review、write-pull-request

## 失敗の筋の見直し（round 7）

変化あり（理由: round 6 のレビューで、対象 PR に限定しても、その PR に残る取消し前の決定が、main での取り消し後の再追加・置換の根拠に使えることが示された）。追加した筋は「失敗の筋（round 7 の最終）」に残す。

## 失敗の筋（round 7 の最終）

- 失敗の筋: 同じ login を追加する未マージ PR に取消し前の `external-participants-add` の決定が残り、main でその login を外した後でも、hatai の新しい決定なしに再追加・置換の審査を通す
  確かめ方: `bash scripts/tests/agent-gh-scope-docs.test.sh` で、追加・置換に使う決定コメントをその login を main で最後に取り消した時点より後に作られたものに限り、時点を確かめられなければ根拠にしない文言を確かめる

外した筋: なし（round 6 のレビューで示された筋は最終差分に関係する）

## 実装者メモ（round 7）

対象 head: 3ff0dfead88ad7fb598d186f3f6e275d0b9ca2c0

1. 詰まった箇所: scripts/tests/agent-gh-scope-docs.test.sh: red-check は終了コード 1（11 件の pin 不足）で round 6 の head では落ちることを確認した。手順 6 の前に、コメントを集める jq が `{id,body}` だけで時点比較に使う `created_at` を返さないことに気づき、`{id,body,created_at}` に直した。1 回目の `mise run verify` は編集中の tree で始めたため最終確認に使わず、最終 tree では `TMPDIR=/dev/shm mise run verify` が 445.20s で終了コード 0 だった。最終 tree の見込み行数が上限に近かったため、説明文の条件を落とさずに行の折り返しを減らし、重なる wording pin はより長い連続文の pin にまとめた。
2. 曖昧だった文: 「対象 PR の照合に加え、その login の最新の取消しより後の決定であることを追加・置換時に確認し、時点を確認できなければ止めてください。」（round 6 の Codex レビュー must-fix）
3. 仮定と解釈: 最新の取り消しは、現在の main の first-parent 履歴で login が `collaborators`・`platform_identities` のどちらかに入った状態からどちらにも入らない状態へ変わった最初のコミットと仮定した。取り消しが有効になった時点はコミット時刻ではなく、そのコミットに GitHub 上でちょうど 1 件結び付く merged PR の `merged_at` と解釈し、複数・0 件・判別不能は根拠にしない fail-closed を選んだ。PR の base の履歴や commit の author/committer date を使う解釈は選ばなかった。
4. 足りなかった情報・検証手段: `[external_participants]` は空で、実際に名義を取り消して再追加する PR は無い。この変更は運用手順の文書であり実行系の helper は無いため、時点比較の端到端は未検証で、wording pin・`agent-team-config validate`・verify での確認にとどまる。
5. 改善案: `docs/agents/command-team-details.md`の「fleet 外の作成者の PR」に「`external-participants-add` の決定コメントの `created_at` と最新の取り消しの `merged_at` を機械的に比較する helper を足し、指揮役とレビュー担当が first-parent 履歴と PR 関連付けを手で組み合わせないようにする」

使ったスキル: implement-issue、receiving-code-review、write-pull-request
