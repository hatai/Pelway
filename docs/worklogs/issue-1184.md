# Issue #1184 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 許可したい `pullfrog.yml` への workflow_dispatch が、許可リストの既定拒否に落ちて exit 2 になる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `dev_allows_pullfrog_dispatch`（追加する試験）が実装前に失敗すること
- 失敗の筋: endpoint だけを許すと、workflow id 指定・別 workflow・ref なし・ref が main 以外・`--input`・ref の重複指定まで通る
  確かめ方: 同じ試験ファイルに追加する `dev_rejects_workflow_dispatch_*` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: 既存の拒否（Git Data API の書き込み・GraphQL mutation・auth token）を緩めてしまう
  確かめ方: 既存の `dev_rejects_auth_token`、`dev_rejects_api_graphql_mutation`、`dev_rejects_git_*` が変わらず通ること

## 実装者メモ（round 1）

対象 head: b1952c51bea6eb1e401ba8dbef425b39e63d8474

1. 詰まった箇所: 手順 6: sandbox の既定では bun の cache `/home/hatai/.bun/install/cache` が EROFS、`/tmp` は `nobody:nogroup` で verify-pelway の所有者検査に落ちた。`BUN_INSTALL_CACHE_DIR=$PWD/target/bun-cache` と `TMPDIR=/dev/shm` に変えた verify は exit 0 だった
2. 曖昧だった文: 「許可の指定を workflow id にするかファイル名にするか、ref を main に固定するか。実装担当が選び、理由を PR 本文に書く（どちらでも受け入れ条件は同じ）。」（Issue #1184「未決事項」）
3. 仮定と解釈: workflow は `pullfrog.yml`、ref は `main` に固定すると解釈した。workflow id は読み手が対象を確認しにくいため選ばず、`gh workflow run` の許可は `api` の形だけに絞った。`--input` は本文を検査できないため拒否し、inputs/prompt は workflow の入力として制限しない残存リスクとした
4. 足りなかった情報・検証手段: workflow_dispatch に対応する既存の試験は無かった。偽 gh の引数記録で許可時の形を確かめ、fnox/gh 未呼び出しでトークン発行前の拒否を確かめた。pristine `origin/main` でも `mise run client:bootstrap` が同じ EROFS になることを `scripts/red-check` で確かめた
5. 改善案: `docs/dev-environment.md` の「日常のタスク（mise tasks）」に、sandbox で bun cache が EROFS のときは `BUN_INSTALL_CACHE_DIR` を gitignore 済みの `target/bun-cache` に、`/tmp` が nobody 所有のときは `TMPDIR` をユーザー所有の場所に向ける手順を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/diagnosing-bugs`、`ja-text-communication`
