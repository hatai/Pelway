# Issue #703 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 許可した読み取り操作の引数形を厳密に解釈せず、有効な `issue view`・`pr view`・`pr diff`・`pr checks`・`api` を拒否する、または余分な引数を許して書き込み系の gh 操作へ拡張される
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_*`・`qa_rejects_*`）
- 失敗の筋: `qa api` に `-X POST`・`--input`・`-F`・`-f` などを通し、GET 以外の要求やローカルファイルの送信ができる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_write_method`・`qa_rejects_api_input`・`qa_rejects_api_field`）
- 失敗の筋: `qa api` の endpoint 許可リストの外（別リポジトリ、Git データ、Actions secrets など）を GET で読める
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_unlisted_path`）
- 失敗の筋: qa の読み取りで dev または review の秘密を読み、QA 用の資格情報と投稿名義の分離が崩れる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_pr_view`・`qa_read_api_comments` の fnox 呼び出しと token generate の App ID の確認）
- 失敗の筋: 分担経路の文書が投稿主体だけを決め、委託スレッドの識別情報・head SHA・run URL の記録を要求しないため、後から判定根拠を監査できない
  確かめ方: `docs/agents/qa-checklist.md` の該当節を読む手作業の確認。PR 本文に引用する
- 失敗の筋: `pelway-qa` の GitHub App 権限では PR のチェック状態を読めず、実装したコマンドがテストでは通るが実測で 403 になる
  確かめ方: 実装後に `scripts/agent-gh qa pr checks 650` または `scripts/agent-gh qa api repos/hatai/Pelway/commits/<sha>/check-runs --paginate` を実行し、終了コードをこのファイルに記録する

## round 1

### 実測（QA 用の資格情報）

`PELWAY_AGENT_FNOX_CONFIG=$HOME/.config/pelway-agent-qa/fnox.toml` を付けて実行した。秘密の値は出力していない。

| コマンド | 終了コード | 確認した効果 |
|---|---:|---|
| `scripts/agent-gh qa issue view 703 --json body --jq .body` | 0 | Issue #703 の本文を返した |
| `scripts/agent-gh qa pr view 650 --json headRefOid --jq .headRefOid` | 0 | `ea628d234061786e98e2749a9dea96d07348412e` を返した |
| `scripts/agent-gh qa pr diff 650 --name-only` | 0 | 変更ファイル一覧を返した（2 行） |
| `scripts/agent-gh qa pr checks 650 --required` | 0 | `mise run verify`・`pr-size` の pass と run URL を返した |
| `scripts/agent-gh qa api repos/hatai/Pelway/issues/650/comments --paginate` | 0 | コメント JSON を返した（104370 bytes）。先頭要素に `user.login`・`user.type`・`created_at`・`updated_at` があることを `.[0] | {login:.user.login,type:.user.type,created_at,updated_at}` で確かめた（終了コード 0） |
| `scripts/agent-gh qa api 'repos/hatai/Pelway/contents/docs/agents/qa-checklist.md?ref=ea628d234061786e98e2749a9dea96d07348412e' --jq .content` | 0 | 対象 SHA のファイル内容（base64）を返した（4967 bytes） |
| `scripts/agent-gh qa api repos/hatai/Pelway/commits/ea628d234061786e98e2749a9dea96d07348412e/check-runs --paginate` | 0 | check-runs JSON を返した（51339 bytes） |
| `scripts/agent-gh qa api 'repos/hatai/Pelway/compare/main...ea628d234061786e98e2749a9dea96d07348412e' --jq '.files[].filename'` | 0 | compare API を読めた（PR #650 は merge 済みで、この head に対する出力は空） |

詰まった箇所: compare endpoint の `main...<sha>` に含まれる `...` を、最初はパストラバーサル拒否の `..` 検査が一括で拒否していた。endpoint 許可リストが先に形を限定するため、compare を許しつつ contents のパスだけを検査する形に直した。


## 失敗の筋（最終）

- 失敗の筋: 許可した読み取り操作の引数形を厳密に解釈せず、有効な `issue view`・`pr view`・`pr diff`・`pr checks`・`api` を拒否する、または余分な引数を許して書き込み系の gh 操作へ拡張される
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_*`・`qa_rejects_*`）
- 失敗の筋: `qa api` に `-X POST`・`--input`・`-F`・`-f` などを通し、GET 以外の要求やローカルファイルの送信ができる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_rejects_api_write_method`・`qa_rejects_api_input`・`qa_rejects_api_field`・`qa_rejects_api_raw_field`）
- 失敗の筋: `qa api` の endpoint 許可リストの外（別リポジトリ、Git データ、Actions secrets、`..` を含む contents path）を GET で読める。一方で compare endpoint の `main...<sha>` に必要な `...` まで拒否し、正規の読み取りを使えなくする
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`qa_read_api_compare`・`qa_rejects_api_unlisted_path`・`qa_rejects_api_traversal`・`qa_rejects_api_contents_traversal`・`qa_rejects_api_contents_encoded_traversal`・`qa_rejects_api_contents_reflike_traversal`）
- 失敗の筋: qa の読み取りで dev または review の秘密を読み、QA 用の資格情報と投稿名義の分離が崩れる
  確かめ方: `bash scripts/tests/agent-gh.test.sh`（`expect_qa_only_secrets` を使う `qa_read_*`）
- 失敗の筋: 分担経路の文書が投稿主体だけを決め、委託スレッドの識別情報・head SHA・run URL の記録を要求しないため、後から判定根拠を監査できない
  確かめ方: `docs/agents/qa-checklist.md` の「分担経路（当面の正規手順）」と「コメントの形」を読む手作業の確認。PR 本文に引用する
- 失敗の筋: `pelway-qa` の GitHub App 権限では PR のチェック状態を読めず、実装したコマンドがテストでは通るが実測で 403 になる
  確かめ方: round 1 の実測（`scripts/agent-gh qa pr checks 650 --required` と `scripts/agent-gh qa api repos/hatai/Pelway/commits/<sha>/check-runs --paginate` が終了コード 0）

## 実装者メモ（round 1）

対象 head: f5fbbea0a2605afd08e619ba0134306089e1e4ec

1. 詰まった箇所: `scripts/agent-gh`: compare endpoint の `main...<sha>` が `..` 拒否に巻き込まれ、contents の `%` エンコードと `ref=` に見える path を別途拒否する必要があった。検証では `/tmp` のディスク不足と sandbox 内の `/home`・`/tmp` の所有者が `nobody` に見える問題で `mise run verify` が失敗し、CI と同じ cargo 設定と `/dev/shm` の TMPDIR で再実行した
2. 曖昧だった文: 「QA 用の資格情報だけで必須チェックの状態を読める」（Issue #703「受け入れ条件」）
3. 仮定と解釈: 「状態を読める」は `pr checks` の表出力で足り、run URL と head の対応が必要なときだけ check-runs API を使うと解釈した。GitHub App の権限変更は対象外とした
4. 足りなかった情報・検証手段: `pelway-qa` App が check-runs を読めるかは権限表だけでは確かめられず、実測が必要だった
5. 改善案: `docs/dev-environment.md` の「QA 担当の GitHub App（pelway-qa）」に、読み取り操作追加時の実測コマンド一覧を足す

使ったスキル: `.agents/skills/implement-issue`・`.agents/skills/write-pull-request`・`.agents/skills/pr-watch`・`.agents/skills/write-issue`
