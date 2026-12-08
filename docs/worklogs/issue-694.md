# Issue #694 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: レビュー担当が base64 の本文を取得できても、許されたコマンドだけでは復号できず、main の手順書を読めないまま `verdict: failed` で終わる
  確かめ方: `bash scripts/tests/review-main-docs-read-docs.test.sh` が、raw 形式で読むコマンドと `--jq .content` で読まない規則の存在を確かめる
- 失敗の筋: 手順書を読めなかった失敗の `error:` が一般論だけになり、実装担当がどのパス・どのコマンドで失敗したかを再現できない
  確かめ方: `bash scripts/tests/review-main-docs-read-docs.test.sh` が、読めなかったパスと失敗したコマンドを `error:` に書く規則の存在を確かめる
- 失敗の筋: skill `command-team` の例だけが `base64 -d` のまま残り、skill `review-pr` の新しい規則と食い違う
  確かめ方: `bash scripts/tests/review-main-docs-read-docs.test.sh` が、command-team の contents API の例が raw 形式であることと、base64 復号の例が残っていないことを確かめる

## 失敗の筋（最終）

- 失敗の筋: レビュー担当が base64 の本文を取得できても、許されたコマンドだけでは復号できず、main の手順書を読めないまま `verdict: failed` で終わる
  確かめ方: `bash scripts/tests/review-main-docs-read-docs.test.sh` が、raw 形式で読むコマンドと `--jq .content` で読まない規則の存在を確かめる
- 失敗の筋: 手順書を読めなかった失敗の `error:` が一般論だけになり、実装担当がどのパス・どのコマンドで失敗したかを再現できない
  確かめ方: `bash scripts/tests/review-main-docs-read-docs.test.sh` が、読めなかったパスと失敗したコマンドを `error:` に書く規則の存在を確かめる
- 失敗の筋: skill `command-team` の例だけが `base64 -d` のまま残り、skill `review-pr` の新しい規則と食い違う
  確かめ方: `bash scripts/tests/review-main-docs-read-docs.test.sh` が、command-team の contents API の例が raw 形式であることと、base64 復号の例が残っていないことを確かめる
- 失敗の筋: main の手順書の読み方を直しても、PR の head のファイルを読む例が `base64 -d` のまま残り、実行してよいコマンドの制限との矛盾が残る
  確かめ方: `bash scripts/tests/review-main-docs-read-docs.test.sh` が、review-pr にパイプ付きの base64 復号の実行例が残っていないことを確かめる

実装前の筋はすべて残した。実装中に、review-pr の head のファイルを読む例にも同じ矛盾があることに気づき、4 件目の筋を足した。

## 実装者メモ（round 1）

対象 head: 02107d9a8b5936418089b4f6d3e5bee2d8ed2680

1. 詰まった箇所: 手順 2: 取得コメントの時刻を実測せず 13:20 JST と書き、triage コメントで 13:09 JST へ訂正した。手順 4: 新しいテストで Markdown 断章のバックティックが shellcheck SC2016 にかかり、理由付きの disable コメントを足した。手順 6: `verify.log` を worktree の根に置いた 1 回目は hk がその log 自体の trailing whitespace を検査して失敗し、`.pelway-verify/verify.log` に移した 2 回目は他スレッドの検証と競合した高負荷の中で `scripts/tests/agent-worktree-prune.test.sh` の `sleep 300` が期限切れになる失敗と一時的な disk full による `scripts/tests/conductor-rebuild.test.sh` の失敗が出た。失敗が確定した後の 2 回目は中断し、disk に空きが戻ってからやり直した。3 回目は `scripts/tests/conductor-watch-ensure.test.sh` の `systemd: stall test passes beside managed watch` が落ちた時点で成功しないことが確定したため中断した。このときほかの worktreeで 9 本の `mise run verify` が動き、load average は 184.02, 141.23, 213.09 だった。作業を失わないよう verify 完了前に実装コミット `9138c2851d29cd1232f507effe0f5150ab0dea5b` だけを作り、`mise run pr-size` は `+86 / -2` で通った。push gate の印はまだ無い。その後 `TMPDIR=/dev/shm/pelway-694-tmp mise run verify` が exit=0 で通り、実装コミットは署名付け替えで `02107d9a8b5936418089b4f6d3e5bee2d8ed2680` になった。
2. 曖昧だった文: 「同じスキルに、`--jq .content`（base64）で読まないことが書かれている」（Issue #694「受け入れ条件」）
3. 仮定と解釈: `--jq .content` で読まない範囲を main の手順書だけでなく review-pr が contents API で読むファイル全体と解釈し、headRefOid を読む例も raw 形式に直した。選ばなかった解釈: main の手順書の例だけを直し、headRefOid の base64 復号例は残す。「PR はマージまで行う」の条件は、このスレッドの「マージはしない」という指示とマージ運用に反するため、この round の範囲外とした。
4. 足りなかった情報・検証手段: 実際の委託レビュー環境を再現する検証手段はなく、raw 形式の API が本文を返すことは `scripts/agent-gh dev api -H "Accept: application/vnd.github.raw" "repos/hatai/Pelway/contents/GLOSSARY.md?ref=main"` で確かめるに留めた。`triage` は skill 登録側で名前解決できず、`.agents/skills/triage/SKILL.md` を直接読んで適用した。
5. 改善案: `.agents/skills/write-issue/SKILL.md`の「受け入れ条件の書き方」に「マージを受け入れ条件に含めるときは、実装担当がマージしない運用との関係を書く」を足す。

使ったスキル: implement-issue, triage（`.agents/skills/triage/SKILL.md`）, writing-for-agents, write-pull-request, pr-watch
