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
