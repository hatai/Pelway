# ツールとコマンドが拒否されたとき

skill `review-pr` の「決まり」の補足。コマンドが拒否されたとき、または `notebook_edit` や Devin CLI の MCP の扱いを確かめるときに読む。`設定の不備` で止める条件は `SKILL.md` の「決まり」が正本である。

- Claude のレビュー担当では、変数の代入・`$(...)`・`$?`・`for`/`while` のループ・`<(...)` を含むコマンドは実行前に確かめられないため承認要求になり、フックが自動で拒否する。この拒否は sandbox の遮断ではないので、単純なコマンドに分けて送り直し、`verdict: failed` にしない。
- Devin CLI の運用前確認（`permissions.deny` の `mcp__*` と Deny の実測記録）はホスト側で `docs/dev-environment.md` の「レビュー担当の Devin CLI（devin_review）」で管理する。`notebook_edit` を呼ぶとレビューが確認待ちで止まる。承認はせず、ファイルは書き換わらないが、そのレビューはやり直す。
- レビュースレッドの sandbox はネットワークを GitHub だけに絞り、`.git` を読み取り専用にしているため、`git fetch` は通らない。CI のログの取得（`scripts/agent-gh review run view` の `--log`・`--log-failed`）も、ログの取得先への接続が遮断されるため通らない。
- raw 形式で受け取るため、main の版の手順書を `--jq .content`（base64）で読まない。復号のために git・`scripts/agent-gh review` 以外のコマンドを実行しない。
- `full-access` では `notebook_edit` の確認を T3 が自動で承認するため使わない。Devin の sandbox は起動ラッパーが掛ける。
