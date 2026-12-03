# Issue #996 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: sandbox がコマンドを実行するとき、新しい worktree の `mise.toml` が mise の信頼対象に入っていないため、git hook の `mise x` や `mise env` のような暗黙に trust しない経路で `not trusted` になり、エージェントが毎回回避策を探す。
  確かめ方: `bash scripts/tests/agent-sandbox-mise-trust.test.sh`。新しい一時 worktree に trust が要る `mise.toml` を置き、空の `MISE_STATE_DIR` で sandbox 内の `mise env --json` が成功することを確かめる。
- 失敗の筋: trust の範囲を worktree 全体のディレクトリに広げると、worktree 内に後から置かれた入れ子の `mise.toml` まで信頼され、受け入れ条件の「Pelway のリポジトリの mise.toml に限る」を外れる。
  確かめ方: 同じテストで、入れ子の `mise.toml` を持つディレクトリでは sandbox 内の `mise env --json` が `not trusted` で失敗することを確かめる。

## 失敗の筋（最終）

- 失敗の筋: sandbox がコマンドを実行するとき、新しい worktree の `mise.toml` が mise の信頼対象に入っていないため、git hook の `mise x` や `mise env` のような暗黙に trust しない経路で `not trusted` になり、エージェントが毎回回避策を探す。
  確かめ方: `bash scripts/tests/agent-sandbox-mise-trust.test.sh`。新しい一時 worktree に trust が要る `mise.toml` を置き、空の `MISE_STATE_DIR` で sandbox 内の `mise env --json` が成功することを確かめる。
- 失敗の筋: trust の範囲を worktree 全体のディレクトリに広げると、worktree 内に後から置かれた入れ子の `mise.toml` まで信頼され、受け入れ条件の「Pelway のリポジトリの mise.toml に限る」を外れる。
  確かめ方: 同じテストで、入れ子の `mise.toml` を持つディレクトリでは sandbox 内の `mise env --json` が `not trusted` で失敗することを確かめる。
- 外した筋: ホストの永続的な trust 状態を初期化時に登録する方式。worktree ごとの状態を mise の state に残し続ける必要があり、sandbox の実行経路ではなくホスト側の初期化が欠けると再発するため、実行時に環境変数で解決する方式を選んだ。

## 実装者メモ（round 1）

対象 head: b622522d58ba616378d1045df11fe7dd83a8a4c8

1. 詰まった箇所: `scripts/agent-sandbox/sandbox-shell`: shell・wrap の両方で同じ環境変数を渡す必要があり、ネスト実行では同じパスが重複しうるが、重複は信頼範囲を広げないためそのままにした
2. 曖昧だった文: 「方法は実装時に選ぶ（ラッパーでの環境変数の設定、trust の事前登録、dev-environment への明記など）。」（Issue #996「受け入れ条件」）
3. 仮定と解釈: mise 2026.12.1 は `MISE_TRUSTED_CONFIG_PATHS` のファイルパスをそのファイルだけの信頼として扱うことを実測で確認した。ディレクトリ指定は入れ子まで広がるため選ばなかった
4. 足りなかった情報・検証手段: mise の公式 settings 文書は `trusted_config_paths` を directories とだけ説明し、ファイルパスを書いたときの境界を明記していなかった。一時 fixture で exact file と prefix sibling を確かめた
5. 改善案: `docs/dev-environment.md` の「実装担当の sandbox」に、ファイルパスを選んだ理由（入れ子を信頼しないため）を 1 行足す

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`
