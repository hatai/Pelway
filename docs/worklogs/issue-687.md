# Issue #687 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 指揮役が sandbox 内で `~/.t3/userdata` が空に見えることをホスト側の状態消失と誤認し、未検証の前提で再起動や DB 復旧を選ぶ。
  確かめ方: `docs/agents/grokbot-runbook.md` の「`Failed to connect to MCP server 't3-code'` が出たとき」に、sandbox の tmpfs マスクはホスト状態の証拠にしない旨があることを引用で確認する。
- 失敗の筋: shell mode で `T3_ACP_MCP_*` が外されることを忘れ、sandbox 内の `t3 doctor` や `t3 thread list` の失敗だけでホストの T3 接続障害と断定する。
  確かめ方: 同じ節に、sandbox 内の `t3 doctor`・`t3 thread list` だけで断定しない旨と `T3_ACP_MCP_*` の除去への言及があることを引用で確認する。
- 失敗の筋: `Failed to connect to MCP server 't3-code'` を見た担当が、native MCP 経路やホスト側ログを確かめずにサーバー全面停止として扱う。
  確かめ方: 同じ節に native MCP 経路、ホスト側の Devin CLI ログ、`devin acp` / `t3 acp-mcp-bridge`、T3 サーバーのログを切り分ける手順があることを引用で確認する。

## 失敗の筋（最終）

- 失敗の筋: 指揮役が sandbox 内で `~/.t3/userdata` が空に見えることをホスト側の状態消失と誤認し、未検証の前提で再起動や DB 復旧を選ぶ。
  確かめ方: `docs/agents/grokbot-runbook.md` の「`Failed to connect to MCP server 't3-code'` が出たとき」に「`~/.t3/userdata` を tmpfs で隠し」と「ホスト側の状態消失の証拠にしない」があることを引用で確認し、`bash scripts/tests/t3-tool-args-docs.test.sh` で文言 pin を通す。
- 失敗の筋: shell mode で `T3_ACP_MCP_*` が外されることを忘れ、sandbox 内の `t3 doctor` や `t3 thread list` の失敗だけでホストの T3 接続障害と断定する。
  確かめ方: 同じ節に `T3_ACP_MCP_*` の除去と「`t3 doctor`・`t3 thread list` の失敗だけで…断定しない」旨があることを引用で確認し、同テストで文言 pin を通す。
- 失敗の筋: `Failed to connect to MCP server 't3-code'` を見た担当が、native MCP 経路やホスト側ログを確かめずにサーバー全面停止として扱う。
  確かめ方: 同じ節に native MCP 経路・Devin CLI ログ・`devin acp` / `t3 acp-mcp-bridge`・T3 サーバーのログの切り分けと「再起動や DB 復旧を選ばない」旨があることを引用で確認し、同テストで文言 pin を通す。
- 失敗の筋: wording pin の追加で既存の pin（引数例・title 必須の記述）が後退し、#688 の防衛が効かなくなる。
  確かめ方: `cond_title_required` など既存の条件を残したまま `bash scripts/tests/t3-tool-args-docs.test.sh` が終了コード 0 で通ることを確認する。

## 実装者メモ（round 1）

対象 head: 881a5ef0eeac189a5a69e0d52b67dd1b4fac0b97

1. 詰まった箇所: 手順 6: `mise run verify` が 2 回続けて hk-check で失敗した。原因は自分が worktree 内に残した検証用の一時ファイル（`.verify-tmp/`、`.verify.log`）を hk 自身が lint していたことで、変更内容の失敗ではなかった。ログを worktree の外に出して解消した。
2. 曖昧だった文: 「対象 head: <メモを含むコミットの親、つまりこの round の実装の実体を含む最後のコミットの SHA（手順 6 で実装コミットを push した後、署名付け替え後の SHA を記入する）」（`.agents/skills/implement-issue/SKILL.md`「5. 実装者メモを書く」）
3. 仮定と解釈: docs と文言 pin のみの変更なので、振る舞いの試験は追加せず wording pin の拡張で受け入れ条件を満たすと解釈した。sandbox-shell の実装を読んで tmpfs マスクと `T3_ACP_MCP_*` の除去を事実として確認したうえで、runbook には手順だけを書き、11/29 の個別の経緯は書かない（AGENTS.md「Facts over history」）と解釈した。
4. 足りなかった情報・検証手段: 11/29 当時のホスト側の Devin CLI ログと `devin acp` / `t3 acp-mcp-bridge` の stderr は sandbox から読めず、再発時の実状態は未検証のまま。runbook の手順どおりにホスト側で確かめる手段はこのスレッドには無い。
5. 改善案: `.agents/skills/implement-issue/SKILL.md`の「6. 検査してコミットし、行数を確かめてから push する」に「verify の出力は worktree の外に書く。worktree 内に残すと hk がそのログ自身を lint して verify が失敗する」と足す。

使ったスキル: implement-issue、write-issue、write-pull-request、pr-watch、investigate-bug、ja-text-communication
