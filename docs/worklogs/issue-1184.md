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

## 失敗の筋（最終）

- 失敗の筋: 許可したい `pullfrog.yml` への workflow_dispatch が、許可リストの既定拒否に落ちて exit 2 になる
  確かめ方（round 1 時点の記録）: `bash scripts/tests/agent-gh.test.sh` の `dev_allows_pullfrog_dispatch`、`dev_allows_pullfrog_dispatch_raw_ref`、`dev_allows_pullfrog_dispatch_long_field`、`dev_allows_pullfrog_dispatch_placeholder` が exit 0 で、最初の許可試験では偽 gh に固定の workflow_dispatch endpoint と `ref=main` が渡ることを確かめる。`dev_allows_pullfrog_dispatch_placeholder` は round 2 で拒否試験に置き換わったため、現在の試験ファイルには無い
- 失敗の筋: endpoint だけを許すと、workflow id 指定・別 workflow・ref なし・ref が main 以外・`--input`・ref の重複指定まで通る
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_id`、`dev_rejects_workflow_dispatch_other_workflow`、`dev_rejects_workflow_dispatch_missing_ref`、`dev_rejects_workflow_dispatch_non_main_ref`、`dev_rejects_workflow_dispatch_input_file`、`dev_rejects_workflow_dispatch_duplicate_ref`、`dev_rejects_workflow_dispatch_mixed_duplicate_ref` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: `-f` / `-F` / `--field` / `--raw-field` の形の違いや指定位置によって `ref` の数え漏れが起きる
  確かめ方: 同じ試験の `dev_allows_pullfrog_dispatch_raw_ref`、`dev_allows_pullfrog_dispatch_long_field`、`dev_rejects_workflow_dispatch_mixed_duplicate_ref` が期待どおりの許可・拒否になることを確かめる
- 失敗の筋: 既存の拒否（Git Data API の書き込み・GraphQL mutation・auth token）を緩めてしまう
  確かめ方: 既存の `dev_rejects_auth_token`、`dev_rejects_api_graphql_mutation`、`dev_rejects_git_*` を含む `bash scripts/tests/agent-gh.test.sh` が exit 0 であること

## 失敗の筋の見直し（round 2）

- 失敗の筋: endpoint の `{owner}`・`{repo}` placeholder を入力のまま許すと、検査側だけが固定 repository 名に置き換えて許可し、実行側の gh には元の placeholder 付き引数が渡って実行時のリポジトリ情報で展開されるため、許可条件が実際に固定した endpoint 文字列を確かめたことにならない
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `dev_rejects_workflow_dispatch_placeholder`、`dev_rejects_workflow_dispatch_owner_placeholder`、`dev_rejects_workflow_dispatch_repo_placeholder` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: `ref[]`、`ref[0]`、`ref[branch]` のような構造化キーを許すと、gh が `ref` を配列またはオブジェクトとして組み立て、単一の文字列 `ref=main` だけを前提にした個数と値の検査を迂回する
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_ref_array_after`、`dev_rejects_workflow_dispatch_ref_array_before`、`dev_rejects_workflow_dispatch_ref_array_empty`、`dev_rejects_workflow_dispatch_ref_array_index`、`dev_rejects_workflow_dispatch_ref_object` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: endpoint の query 文字列に `ref` を載せる形を残すと、field 側だけを数える検査の外に `ref` を置ける
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_query` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: `--input` の拒否試験が同時に不正な `ref` を使っていると、`--input` の検査を外しても `ref` の検査で拒否が残り、回帰を検出できない
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_input_file` と `dev_rejects_workflow_dispatch_input_file_eq` が、有効な `-f ref=main` を伴う `--input` だけを拒否することを確かめる


## 実装者メモ（round 2）

対象 head: dbf8508f9a7fdc9883fd5182bae43468af3908bb

1. 詰まった箇所: 手順 4: `--input` の拒否自体は round 1 の実装に既にあったため、有効な `-f ref=main` を足した強化試験は前の実装でも赤にならなかった。placeholder・query・構造化した ref の新しい拒否試験は `scripts/red-check 978dd173a56c8b710996863ef8daefa214b44878 --keep scripts/tests/agent-gh.test.sh -- bash scripts/tests/agent-gh.test.sh` で exit 1 と各 `FAIL dev_rejects_workflow_dispatch_*` を確かめた
2. 曖昧だった文: Codex の must-fix は、endpoint について「固定の endpoint を送るか、placeholder を拒否する」、ref について「本文を固定して構成するか、配列・オブジェクト形式を拒否する」の 2 択だった。どちらを選ぶかは書かれていなかった
3. 仮定と解釈: 検査した文字列を黙って書き換えず、利用者が固定の endpoint と単一の `ref=main` を指定した形だけを通す方が、許可の境界を説明しやすいと解釈した。そのため placeholder・query・構造化した ref は拒否し、gh に渡す引数は利用者の指定のままにした。`inputs[ref]` は workflow input であって top-level の `ref` ではないため、構造化した `ref` としては拒否しない。workflow_dispatch に query は要らないため、query の有無の細かな GitHub 側解釈を調べず、query 付き endpoint は一律に拒否した
4. 足りなかった情報・検証手段: 実際の dispatch は Pullfrog workflow を起動する副作用があるため実行しなかった。gh が構造化キーをどう JSON 化するかも実測せず、レビューが確かめた gh v2.105.0 の挙動を前提に、トークン発行前の拒否を偽 gh で確かめた。`mise run verify` は round 1 と同じ環境条件（`BUN_INSTALL_CACHE_DIR=$PWD/target/bun-cache`、`TMPDIR=/dev/shm`）で exit 0、末尾 `Finished in 458.71s` だった
5. 改善案: `scripts/agent-gh` の api 引数検査について、gh の structured field のキー解釈（`key[]`・`key[name]`）と `--input` で field が query に移る挙動を、`docs/agents/agent-gh-threat-model.md` または検査コード近くの設計メモに集約すると、今後の許可追加で同じ見落としを防ぎやすい

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`、`ja-text-communication`

## 失敗の筋（round 2 の最終）

- 失敗の筋: 許可したい `pullfrog.yml` への workflow_dispatch が、許可リストの既定拒否に落ちて exit 2 になる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `dev_allows_pullfrog_dispatch`、`dev_allows_pullfrog_dispatch_raw_ref`、`dev_allows_pullfrog_dispatch_long_field` が exit 0 で、偽 gh に固定の workflow_dispatch endpoint と `ref=main` が渡ることを確かめる
- 失敗の筋: endpoint だけを許すと、workflow id 指定・別 workflow・ref なし・ref が main 以外・`--input`・ref の重複指定まで通る
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_id`、`dev_rejects_workflow_dispatch_other_workflow`、`dev_rejects_workflow_dispatch_missing_ref`、`dev_rejects_workflow_dispatch_non_main_ref`、`dev_rejects_workflow_dispatch_input_file`、`dev_rejects_workflow_dispatch_input_file_eq`、`dev_rejects_workflow_dispatch_duplicate_ref`、`dev_rejects_workflow_dispatch_mixed_duplicate_ref` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: endpoint の `{owner}`・`{repo}` placeholder や query 文字列を許すと、検査した文字列と送信先の解釈が分かれ、固定の workflow_dispatch endpoint を通したことにならない
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_placeholder`、`dev_rejects_workflow_dispatch_owner_placeholder`、`dev_rejects_workflow_dispatch_repo_placeholder`、`dev_rejects_workflow_dispatch_query` が exit 2 と fnox/gh 未呼び出しを確かめ、許可試験では偽 gh に placeholder と query の無い固定 endpoint が渡ることを確かめる
- 失敗の筋: `ref[]`、`ref[0]`、`ref[branch]` のような構造化キーを許すと、gh が `ref` を配列またはオブジェクトとして組み立て、単一の文字列 `ref=main` だけを前提にした個数と値の検査を迂回する
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_ref_array_after`、`dev_rejects_workflow_dispatch_ref_array_before`、`dev_rejects_workflow_dispatch_ref_array_empty`、`dev_rejects_workflow_dispatch_ref_array_index`、`dev_rejects_workflow_dispatch_ref_object` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: `-f` / `-F` / `--field` / `--raw-field` の形の違いや指定位置によって `ref` の数え漏れが起きる
  確かめ方: 同じ試験の `dev_allows_pullfrog_dispatch_raw_ref`、`dev_allows_pullfrog_dispatch_long_field`、`dev_rejects_workflow_dispatch_mixed_duplicate_ref` が期待どおりの許可・拒否になることを確かめる
- 失敗の筋: 既存の拒否（Git Data API の書き込み・GraphQL mutation・auth token）を緩めてしまう
  確かめ方: 既存の `dev_rejects_auth_token`、`dev_rejects_api_graphql_mutation`、`dev_rejects_git_*` を含む `bash scripts/tests/agent-gh.test.sh` が exit 0 であること

## 失敗の筋の見直し（round 3）

- 失敗の筋: `[ref][]` のような空の先頭要素を持つキーを許すと、gh が top-level の `ref` に空配列を代入し、先に受け入れた文字列の `ref=main` を上書きする
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `dev_rejects_workflow_dispatch_ref_empty_key_after` と `dev_rejects_workflow_dispatch_ref_empty_key_before` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: dispatch で `ref` と単純な `inputs[...]` 以外のフィールドを許すと、gh のキー解釈に照らした分類を今後の構文ごとに追い続ける必要があり、分類漏れが top-level の `ref` の型や値の検査を崩す
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_extra_field`、`dev_rejects_workflow_dispatch_inputs_array`、`dev_rejects_workflow_dispatch_inputs_scalar`、`dev_rejects_workflow_dispatch_inputs_nested_array` が exit 2 と fnox/gh 未呼び出しを確かめる

## 実装者メモ（round 3）

対象 head: 1b08b5593d18a8cdc85a4d637591794e6e2fca5a

1. 詰まった箇所: 手順 4: gh v2.105.0 の `pkg/cmd/api/fields.go` を読み、`[ref][]` と `[ref]=x` のような空の先頭要素を持つキーが top-level の `ref` への代入になることを確かめた。追加した 6 件の拒否試験は `scripts/red-check e1f3be9bea78d32899b06f418ef1aa4028531467 --keep scripts/tests/agent-gh.test.sh -- bash scripts/tests/agent-gh.test.sh` で exit 1 と各 `FAIL dev_rejects_workflow_dispatch_*`・`fnox or gh was called` を確かめた。実装後の単体試験では、help の文言に入れたバッククォートが shell のコマンド置換として解釈されて `help_long`・`help_short` が失敗したため、help ではバッククォートを外した
2. 曖昧だった文: Codex の must-fix は「dispatch に渡せるフィールドの形を絞る」までで、許可する field の集合は指定されていなかった。入力名の文字集合も指定されていなかった
3. 仮定と解釈: 現在の workflow input は `prompt` と `name` だけなので、dispatch で許す field を `ref` と、名前が英数字・`_`・`-` の単純な `inputs[名前]` に限定した。これは gh の structured field の構文より狭いが、top-level の `ref` の型を追いかける分類を増やさないことを優先した。`inputs[ref]` は top-level の `ref` ではないため形状としては許すが、inputs の中身はこれまでどおり検査しない。将来 input を増やすときは、この許可集合を意識して広げる
4. 足りなかった情報・検証手段: 実際の dispatch は Pullfrog workflow を起動する副作用があり、pelway-dev App に Actions: write が無い件は当時は濱田さんの判断待ちだったため実行しなかった。その後 hatai が 2026-12-15 23:24 JST に pelway-dev App へ Actions: write を追加した。実際の起動はマージ後に確認する。拒否時に fnox と gh を呼ばないことは偽 gh で確かめた。`mise run verify` は round 1・round 2 と同じ環境条件（`BUN_INSTALL_CACHE_DIR=$PWD/target/bun-cache`、`TMPDIR=/dev/shm`）で exit 0、末尾 `Finished in 522.81s` だった
5. 改善案: gh の structured field のキー解釈は gh の版で変わりうるため、`scripts/agent-gh` の field 許可を変えるときに読む gh 本体の `fields.go` の版と、許可・拒否の試験データの対応表を `docs/agents/agent-gh-threat-model.md` に残すと、同じ見落としを防ぎやすい

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`、`ja-text-communication`

## 失敗の筋（round 3 の最終）

- 失敗の筋: 許可したい `pullfrog.yml` への workflow_dispatch が、許可リストの既定拒否に落ちて exit 2 になる
  確かめ方: `bash scripts/tests/agent-gh.test.sh` の `dev_allows_pullfrog_dispatch`、`dev_allows_pullfrog_dispatch_raw_ref`、`dev_allows_pullfrog_dispatch_long_field` が exit 0 で、偽 gh に固定の workflow_dispatch endpoint と `ref=main` が渡ることを確かめる
- 失敗の筋: endpoint だけを許すと、workflow id 指定・別 workflow・ref なし・ref が main 以外・`--input`・ref の重複指定まで通る
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_id`、`dev_rejects_workflow_dispatch_other_workflow`、`dev_rejects_workflow_dispatch_missing_ref`、`dev_rejects_workflow_dispatch_non_main_ref`、`dev_rejects_workflow_dispatch_input_file`、`dev_rejects_workflow_dispatch_input_file_eq`、`dev_rejects_workflow_dispatch_duplicate_ref`、`dev_rejects_workflow_dispatch_mixed_duplicate_ref` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: endpoint の `{owner}`・`{repo}` placeholder や query 文字列を許すと、検査した文字列と送信先の解釈が分かれ、固定の workflow_dispatch endpoint を通したことにならない
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_placeholder`、`dev_rejects_workflow_dispatch_owner_placeholder`、`dev_rejects_workflow_dispatch_repo_placeholder`、`dev_rejects_workflow_dispatch_query` が exit 2 と fnox/gh 未呼び出しを確かめ、許可試験では偽 gh に placeholder と query の無い固定 endpoint が渡ることを確かめる
- 失敗の筋: `ref[]`、`ref[0]`、`ref[branch]`、`[ref][]`、`[ref]=x` のような構造化キーを許すと、gh が top-level の `ref` を配列またはオブジェクトとして組み立て、単一の文字列 `ref=main` だけを前提にした個数と値の検査を迂回する
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_ref_array_after`、`dev_rejects_workflow_dispatch_ref_array_before`、`dev_rejects_workflow_dispatch_ref_array_empty`、`dev_rejects_workflow_dispatch_ref_array_index`、`dev_rejects_workflow_dispatch_ref_object`、`dev_rejects_workflow_dispatch_ref_empty_key_after`、`dev_rejects_workflow_dispatch_ref_empty_key_before` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: dispatch で `ref` と単純な `inputs[名前]` 以外のフィールドを許すと、gh のキー解釈に照らした分類を今後の構文ごとに追い続ける必要があり、分類漏れが top-level の `ref` の型や値の検査を崩す
  確かめ方: 同じ試験の `dev_rejects_workflow_dispatch_extra_field`、`dev_rejects_workflow_dispatch_inputs_array`、`dev_rejects_workflow_dispatch_inputs_scalar`、`dev_rejects_workflow_dispatch_inputs_nested_array` が exit 2 と fnox/gh 未呼び出しを確かめる
- 失敗の筋: `-f` / `-F` / `--field` / `--raw-field` の形の違いや指定位置によって `ref` の数え漏れが起きる
  確かめ方: 同じ試験の `dev_allows_pullfrog_dispatch_raw_ref`、`dev_allows_pullfrog_dispatch_long_field`、`dev_rejects_workflow_dispatch_mixed_duplicate_ref` が期待どおりの許可・拒否になることを確かめる
- 失敗の筋: 既存の拒否（Git Data API の書き込み・GraphQL mutation・auth token）を緩めてしまう
  確かめ方: 既存の `dev_rejects_auth_token`、`dev_rejects_api_graphql_mutation`、`dev_rejects_git_*` を含む `bash scripts/tests/agent-gh.test.sh` が exit 0 であること
