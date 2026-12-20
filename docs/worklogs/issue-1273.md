# Issue #1273 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 上限超過の push が承認コメントやラベルによって agent-gh の gate を通る。
  確かめ方: `scripts/tests/agent-gh.test.sh` の `gate_over` / `gate_legacy_approval` が上限超過を止め、対応する `<name>.log.gate` が無いことで GitHub 照会が無いことを `bash scripts/tests/agent-gh.test.sh` で確かめる。
- 失敗の筋: `required-checks` が pr-size の fail を例外承認ありの pass に丸め、レビュー委託を進める。
  確かめ方: `.agents/skills/implement-issue/required-checks.test.sh` の `size_fail` / `legacy_approval_ignored` / `size_fail_no_lookup` を `bash .agents/skills/implement-issue/required-checks.test.sh` で実行する。
- 失敗の筋: hard rule・体制仕様・手順書に例外経路が残り、実装担当・レビュー担当・指揮役が分割ではなく承認待ちに進む。
  確かめ方: `scripts/tests/pr-size-stop-docs.test.sh` の active tree の grep 検査と文言 pin を `bash scripts/tests/pr-size-stop-docs.test.sh` で実行する。
- 失敗の筋: `conductor-merge-queue.sh` が pr-size の失敗を例外付きで許し、必須チェックの失敗した head をマージする。
  確かめ方: `scripts/tests/pr-size-stop-docs.test.sh` で例外分岐の無いことを確認し、`bash scripts/shellcheck.sh` で静的検査を通す。
- 失敗の筋: 例外の削除時に pr-size チェック本体（追加 800 行・削除 2000 行）まで止まる・外れる。
  確かめ方: `bash scripts/tests/pr-size.test.sh` と `mise run pr-size` を実行する。

## 失敗の筋（最終）

- 失敗の筋: 上限超過の push が、旧い承認ラベルや承認コメントの存在によって agent-gh の gate を通る。
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `gate_over` / `gate_legacy_approval` / `gate_push_remote` / `gate_multi_url` / `gate_instead_of`。上限超過が止まることに加え、対応する `<name>.log.gate` が無いことで GitHub 照会が無いことを確かめる。
- 失敗の筋: `required-checks` が pr-size の fail を旧い承認で pass に丸め、必須チェックの失敗した head にレビュー委託を進める。
  確かめ方: `bash .agents/skills/implement-issue/required-checks.test.sh` の `size_fail` / `legacy_approval_ignored` / `size_fail_no_lookup`。出力が `pr-size: fail` で終了コード 1 となり、`pr checks` 以外の GitHub 照会が無いことを確かめる。
- 失敗の筋: hard rule・体制仕様・手順書に例外経路が残り、実装担当・レビュー担当・指揮役が分割ではなく承認待ちに進む。
  確かめ方: `bash scripts/tests/pr-size-stop-docs.test.sh`。active tree（`docs/worklogs` を除く）に旧ラベル・marker・helper 名が無いことと、「例外なし・必ず分割」の文言 pin を確かめる。
- 失敗の筋: `conductor-merge-queue.sh` が pr-size の失敗を例外付きで許し、必須チェックの失敗した head をマージする。
  確かめ方: `bash scripts/tests/pr-size-stop-docs.test.sh` で `pr_size_exception` 分岐が無いことを確認し、`bash scripts/shellcheck.sh` で静的検査を通す。
- 失敗の筋: 例外の削除時に pr-size チェック本体（追加 800 行・削除 2000 行）まで止まる・外れる。
  確かめ方: `bash scripts/tests/pr-size.test.sh` と `mise run pr-size` を実行する。

## 実装者メモ（round 1）

対象 head: 30d971e6266ffc08cbb62a6547a1f1f1e3589141

1. 詰まった箇所: 手順 6: 初回の `mise run verify` は `extern location ... does not exist` / `failed to parse process output` で失敗し、再実行は孤児化した `agent-verify-run` の flock 待ちになった。`verify-run.test.sh` は既定 TMPDIR で失敗し、`TMPDIR=/dev/shm` で通った。main 側の PR #1321（verify の差分化）と decisions.md で衝突し、issue-807 の行は main 側・pr-size の行は自分支側を残して解消した。merge commit を含む push では範囲に main の署名済みコミットと未署名の merge commit が混在するため agent-gh-resign が再署名せず、push は署名なしのまま残った（merge commit は createCommitOnBranch で再現できない technical limitation）
2. 曖昧だった文: 「`mise run verify` が失敗したらコミットしない。直してからやり直す。」（docs/agents/implement-issue-details.md「verify の失敗が自分の変更と無関係に見えるとき」）
3. 仮定と解釈: 範囲の「そのテスト等」は、例外を読む実行経路と active tree の手順書全体を指すと解釈した。受け入れ条件の 3 ファイルだけでなく `required-checks`・push gate・merge queue・役割 skill も対象にし、旧ラベルと marker は否定 fixture としてだけ残す解釈を選んだ
4. 足りなかった情報・検証手段: verify の lock 保持者を示す診断がなく `fuser` と `ps` で孤児を特定した。legacy 名の grep だけでは `scripts/agent-gh` の内部コメントに残った「上限を超えて例外が無ければ止める」を捉えられず、概念語での再検索と pin 追加が要った
5. 改善案: docs/agents/implement-issue-details.md の「verify の失敗が自分の変更と無関係に見えるとき」に「lock 待ちでは `fuser -v <gitdir>/pelway-verify.lock` で保持者を確かめ、sandbox で `/tmp` の一時ディレクトリが作れないときは `TMPDIR=/dev/shm` で切り分ける」を足す

使ったスキル: implement-issue, write-pull-request, `.agents/skills/diagnosing-bugs`

## 実装者メモ（round 2）

対象 head: 1e19127dce55daea6b8cbfca1b72741e1a8e2c12

1. 詰まった箇所: 手順 9: PR #1325（verify の印の廃止）との衝突で、invariants.md が引用する節番号（「8.」か「10.」か）が自動マージ済みの agent-gh.test.sh の実数に依存し、競合ブロックの外を数えてから解消した。round 1 の claude レビューの末尾行は run=1797791358 で委託記録 7892175719 と食い違い、repo にそのコメントは無かった。衝突解消の push 後、pullfrog（fleet のレビューではない自動レビュー）が docs/dev-environment.md に「記録された例外があることを確かめる」の残りを指摘し、active tree の概念語検索でも自分の diff が残した docs とコードの不一致と確認できたため、再レビュー未手配・同 head に有効な承認の無い間に自分の実装の欠陥として直した（dev-environment.md の文言・agent-gh-pr-size-gate の古いコメント・pr-size-stop-docs.test.sh の git grep の fail-open・文言 pin の追加）。round 1 で「head を動かさない」判断の根拠だった codex の Approve は merge で既に失効しており、先送りの理由は無くなっていた
2. 曖昧だった文: 「解消後は Request changes と同じ流れで進める（手順 5・6 のやり直し・本文の sha 更新・ラウンドサマリー・手順 8 の再委託）」（.agents/skills/implement-issue/SKILL.md 手順 9「修正依頼（CONFLICTING の解消など、レビュー結果を介さない修正指示）のとき」）
3. 仮定と解釈: 初回レビュー前の衝突解消も round サマリーに書くと解釈し、同じ head のレビューと同じ round 1 に数えた。decisions.md の issue-807 の行は main 側の削除（#1272 で印の仕組み自体が廃止）に従い、t629u・issue-806 は例外を残さない自分支側を残す解釈を選んだ
4. 足りなかった情報・検証手段: 外部投入のレビュースレッドで委託記録が hatai 作で投稿される経路と、末尾行の run= がコメント ID と食い違うときの照合の決まりが、実装担当の読む手順書に無かった
5. 改善案: docs/agents/implement-issue-details.md の「修正依頼の round」に「invariants.md や手順書がテストの節番号を引用するときは、自動マージ後のファイルで実数を数えてから解消する」を足す

使ったスキル: implement-issue
