# Issue #996 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: sandbox がコマンドを実行するとき、新しい worktree の `mise.toml` が mise の信頼対象に入っていないため、git hook の `mise x` や `mise env` のような暗黙に trust しない経路で `not trusted` になり、エージェントが毎回回避策を探す。
  確かめ方: `bash scripts/tests/agent-sandbox-mise-trust.test.sh`。新しい一時 worktree に trust が要る `mise.toml` を置き、空の `MISE_STATE_DIR` で sandbox 内の `mise env --json` が成功することを確かめる。
- 失敗の筋: trust の範囲を worktree 全体のディレクトリに広げると、worktree 内に後から置かれた入れ子の `mise.toml` まで信頼され、受け入れ条件の「Pelway のリポジトリの mise.toml に限る」を外れる。
  確かめ方: 同じテストで、入れ子の `mise.toml` を持つディレクトリでは sandbox 内の `mise env --json` が `not trusted` で失敗することを確かめる。

## 失敗の筋の見直し（round 2）

- 失敗の筋: sandbox の書き込みルートを Pelway の作業ツリーと区別せずに信頼すると、opencode のグローバルプラグインが適用される別リポジトリの T3 worktree の `mise.toml` まで確認なしで読む。
  確かめ方: `bash scripts/tests/agent-sandbox-mise-trust.test.sh`。Pelway の T3 worktree の形をした一時リポジトリでは root の `mise.toml` が通り、別プロジェクト名の worktree では `MISE_TRUSTED_CONFIG_PATHS` に自動追加されないことを確かめる。
- 失敗の筋: `mise.toml` が symlink や通常ファイルでない場合、または root のパスに `MISE_TRUSTED_CONFIG_PATHS` の区切り文字 `:` を含む場合、環境変数の 1 項目が「そのファイルだけ」を意味しなくなる。
  確かめ方: 同じテストで symlink の `mise.toml` と `:` を含む root では自動追加されないことを確かめる。
- 失敗の筋: CI の環境変数があると mise が作業ディレクトリの設定を CI 向けに信頼し、入れ子の設定を拒否する試験が CI では実装の正しさと無関係に失敗する。
  確かめ方: 同じテストが `env -i` で CI 関連の環境変数を除き、`__MISE_REQUIRE_EXPLICIT_TRUST=1` を付けた環境で root と入れ子を区別することを確かめる。

## 失敗の筋の見直し（round 3）

- 失敗の筋: negative test が期待する空文字と、sandbox の起動失敗で `env` の出力が空になる状態を区別できず、自動信頼を外す条件が壊れていてもテストが通る。
  確かめ方: `bash scripts/tests/agent-sandbox-mise-trust.test.sh`。`trusted_env` が sandbox の終了コードを調べ、非 0 のときは保存した stderr を添えた失敗印を返すため、起動失敗では negative test が失敗印を空文字の期待値と比較して失敗することを確かめる。

## 失敗の筋（round 2 の最終）

- 失敗の筋: sandbox がコマンドを実行するとき、新しい Pelway worktree の `mise.toml` が mise の信頼対象に入っていないため、git hook の `mise x` や `mise env` のような暗黙に trust しない経路で `not trusted` になり、エージェントが毎回回避策を探す。
  確かめ方: `bash scripts/tests/agent-sandbox-mise-trust.test.sh`。T3 の Pelway worktree の形をした一時リポジトリで、sandbox 内の `mise env --json` と `mise run probe` が成功することを確かめる。
- 失敗の筋: sandbox の書き込みルートを Pelway の作業ツリーと区別せずに信頼すると、別リポジトリや別 origin の設定まで確認なしで読む。
  確かめ方: 同じテストで、T3 の別プロジェクト名の worktree と Pelway パスでも別 origin のリポジトリでは `MISE_TRUSTED_CONFIG_PATHS` に自動追加されないことを確かめる。
- 失敗の筋: `mise.toml` が symlink や通常ファイルでない場合、または root のパスに `:` を含む場合、環境変数の 1 項目が「そのファイルだけ」を意味しなくなる。
  確かめ方: 同じテストで symlink の `mise.toml` と `:` を含む root では自動追加されないことを確かめる。
- 失敗の筋: trust の範囲を worktree 全体のディレクトリに広げると、worktree 内に後から置かれた入れ子の `mise.toml` まで信頼される。
  確かめ方: 同じテストで、CI 関連の環境変数を除いた環境でも入れ子の `mise.toml` を持つディレクトリでは sandbox 内の `mise env --json` が `not trusted` で失敗することを確かめる。
- 外した筋: 実装前の筋のうち、worktree 一般を無条件に信頼する形。round 2 のレビューで Pelway の識別が要ることが明確になったため、T3 の Pelway worktree のパス・git top-level・origin・通常ファイル・パス区切り文字の検査を通った場合だけに限定した。

## 失敗の筋（round 3 の最終）

- 失敗の筋: sandbox がコマンドを実行するとき、新しい Pelway worktree の `mise.toml` が mise の信頼対象に入っていないため、git hook の `mise x` や `mise env` のような暗黙に trust しない経路で `not trusted` になり、エージェントが毎回回避策を探す。
  確かめ方: `bash scripts/tests/agent-sandbox-mise-trust.test.sh`。T3 の Pelway worktree の形をした一時リポジトリで、sandbox 内の `mise env --json` と `mise run probe` が成功することを確かめる。
- 失敗の筋: sandbox の書き込みルートを Pelway の作業ツリーと区別せずに信頼すると、別リポジトリや別 origin の設定まで確認なしで読む。
  確かめ方: 同じテストで、T3 の別プロジェクト名の worktree と Pelway パスでも別 origin のリポジトリでは `MISE_TRUSTED_CONFIG_PATHS` に自動追加されないことを確かめる。
- 失敗の筋: `mise.toml` が symlink や通常ファイルでない場合、または root のパスに `:` を含む場合、環境変数の 1 項目が「そのファイルだけ」を意味しなくなる。
  確かめ方: 同じテストで symlink の `mise.toml` と `:` を含む root では自動追加されないことを確かめる。
- 失敗の筋: trust の範囲を worktree 全体のディレクトリに広げると、worktree 内に後から置かれた入れ子の `mise.toml` まで信頼される。
  確かめ方: 同じテストで、CI 関連の環境変数を除いた環境でも入れ子の `mise.toml` を持つディレクトリでは sandbox 内の `mise env --json` が `not trusted` で失敗することを確かめる。
- 失敗の筋: negative test が期待する空文字と、sandbox の起動失敗で `env` の出力が空になる状態を区別できず、自動信頼を外す条件が壊れていてもテストが通る。
  確かめ方: 同じテストで、存在しない root に対する `trusted_env` が空文字ではなく stderr を含む失敗印を返すことを確かめる。各 negative test では、起動失敗なら失敗印が空文字の期待値と比較されて失敗する。
- 外した筋: 実装前の筋のうち、worktree 一般を無条件に信頼する形。round 2 のレビューで Pelway の識別が要ることが明確になったため、T3 の Pelway worktree のパス・git top-level・origin・通常ファイル・パス区切り文字の検査を通った場合だけに限定した。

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

## 実装者メモ（round 2）

対象 head: 97a6afaf786d9352ea45476f2f82145a7a4c7833

1. 詰まった箇所: `scripts/tests/agent-sandbox-mise-trust.test.sh`: linked worktree の形を誤って作り、sandbox が `.git` を辿れず `cd: .git` で落ちた。`git init --separate-git-dir` の形に直した
2. 曖昧だった文: 「trust する対象は Pelway のリポジトリの mise.toml に限るなど、範囲が明記される」（Issue #996「受け入れ条件」）
3. 仮定と解釈: Pelway の識別は T3 worktree のパス・git top-level・origin の 3 条件で行い、1 つでも確かめられなければ自動信頼しない。worktree 内の一般ファイルまで広げる解釈は選ばなかった
4. 足りなかった情報・検証手段: CI と `mise run` の暗黙 trust を無効化する環境変数は mise の文書に無く、配布版のソースで `__MISE_REQUIRE_EXPLICIT_TRUST` の条件を読んで確かめた
5. 改善案: `docs/dev-environment.md` の「実装担当の sandbox」に「自動信頼が外れたときは、その worktree で `mise trust` を明示してよい」を足す

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`

## 実装者メモ（round 3）

対象 head: 34b498c22c5bc5e293027977adc91ad1e9740f2b

1. 詰まった箇所: `scripts/tests/agent-sandbox-mise-trust.test.sh`: `trusted_env` をコマンド置換で呼ぶため、helper の中で `failures` に足しても親シェルへ残らず、失敗印に stderr を載せて返す形にした
2. 曖昧だった文: 「挙動を変える 2 round 目以降では、コードを直す前に `## 失敗の筋の見直し（round <R>）` を書く。変化が無いときは `変化なし（理由: <理由>）` と書く。」（`.agents/skills/implement-issue/SKILL.md`「手順 4」）
3. 仮定と解釈: テストの oracle を直す変更も、確かめ方の意味を変えるため失敗の筋の見直しが要ると解釈した。各 negative test に個別の終了コード比較を足すより、helper が起動失敗を空文字以外の印で返す形を選んだ
4. 足りなかった情報・検証手段: 起動失敗を再現する既存 fixture が無く、存在しない root を使う確認を足した。verify の初回はディスク不足で失敗し、`cargo clean` で再生成可能な target を開放して再実行した
5. 改善案: `.agents/skills/implement-issue` の「手順 4」に「空出力を期待する negative test は、対象の起動失敗と空出力を区別する」を足す

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`
## 実装者メモ（round 4）

対象 head: 652e4bf5aa495deeec5ad3389871a79957146bf1

1. 詰まった箇所: approve の `[文書のずれ]` nit を直すと head が動き、既にそろった approve は再レビューが要る。文言の修正だけを行い、同じレビュー round として委託し直す手順にした
2. 曖昧だった文: 「`[文書のずれ]` の nit だけを直す round は、レビューのラウンド数に数えない」（`.agents/skills/implement-issue/SKILL.md`「手順 9」）
3. 仮定と解釈: ラウンドサマリーは直前と同じ `<R>=3` とし、実装者メモの番号は作業の連番として round 4 に分けた。テスト本体を変えない文書修正なので、失敗の筋の見直しは足さなかった
4. 足りなかった情報・検証手段: sandbox の `/tmp` が `nobody` 所有に見えるため `verify-run.test.sh` が環境起因で失敗した。`TMPDIR=/dev/shm` で単独テストと全体 verify（`Finished in 340.71s`）が通ることを確かめた
5. 改善案: `docs/dev-environment.md` の「実装担当の sandbox」に「`/tmp` が `nobody` 所有に見える環境では `TMPDIR=/dev/shm` を付けて verify を実行する」を足す

使ったスキル: `.agents/skills/implement-issue`、`receiving-code-review`、`ja-text-communication`
