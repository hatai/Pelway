# Issue #684 実装者メモ

## 失敗の筋（実装前）

- 失敗の筋: `gh api` のオプションが endpoint の前に置かれると、検査が endpoint を取り違えて危険な書き込みを通す。
  確かめ方: `bash scripts/tests/agent-gh.test.sh` で Git Data API の POST/PATCH が拒否され、GET と運用で使う POST/PATCH が通ることを確かめる。
- 失敗の筋: 許可リストが狭すぎて、実装担当の既存の読み取り・PR 更新・CI ログ取得を止める。
  確かめ方: `bash scripts/tests/agent-gh.test.sh` で GET、PR の PATCH、Issue コメントの POST、job ログ取得が通ることを確かめる。
- 失敗の筋: ruleset を先に適用すると、署名なしで push して後から `agent-gh-resign` が付け替える現在の流れが止まる。
  確かめ方: `docs/agents/agent-rulesets.md` の適用前提に Issue #685 の修正完了を書いたことを読む。
- 失敗の筋: クライアント許可リストだけを境界と誤解し、ラッパーを迂回する直接 token 利用を防げたと考える。
  確かめ方: `docs/agents/agent-rulesets.md` の「境界と残る制限」に事故防止であることと `createCommitOnBranch` の制限が書かれていることを読む。

## 判断と仮定

- hatai の判断コメントに従い、broker は入れず、ruleset と必須チェックを境界にした。
- ruleset の適用は hatai の作業なので、この PR では定義と手順を作り、GitHub への適用と実地確認は行わない。
- 現在の署名フローと衝突するため、適用前提を Issue #685 の修正完了とした。これは hatai の判断コメントの「付け替え側は #685 で扱う」からの解釈。
- 必須チェックは既存の `mise run verify` と `pr-size` を使う。新しい workflow は `pelway-dev` の権限では push できないため追加しない。
- `createCommitOnBranch` で作った署名付きコミットと正規の再署名コミットは ruleset で区別できない。hatai の判断で残る制限として文書に明記した。

## 詰まった箇所

- `gh api` は endpoint の前後に値を取るオプションを置ける。完全な argv 解析をクライアント側で再現しても攻撃者への境界にはならないため、許可リストは運用で使う形に絞り、解析できない形は通さない方針にした。
- 全ブランチへ `required_status_checks` を付けると、agent ブランチの push 時には PR 向けチェックが走らず運用を止める可能性がある。そのため ruleset には `required_signatures` だけを入れ、必須チェックは既存の main 側保護に残した。

## 曖昧だった指示の引用

- 「ruleset でコミット署名を必須にし、gh 経路（Git Data API）で作った署名なしコミットがブランチに置けない形にする」— 現行フローの最初の push も署名なしなので、適用時期を Issue #685 の修正後と解釈した。
- 「ruleset と必須チェックに置く」— 新しい必須チェックを作る意味か、既存の必須チェックと組み合わせる意味かは明示されない。既存の `mise run verify`・`pr-size` と組み合わせると解釈した。

## 足りなかった情報

- GitHub plan で利用できる ruleset 機能の実際の有効性（適用は hatai が行うため未検証）。
- 適用後の運用で、hatai の手動署名なし push をどう扱うか。

## 改善案

- Issue #685 で、署名付きで push できる流れか、ruleset と両立する付け替え手順を先に設計する。
- ruleset 適用後に、使い捨てブランチで署名なし Git Data API 更新が拒否されることを hatai が確認し、結果を Issue #684 に記録する。

## round 2: main の merge と統合修正

### 統合で分かったこと

- main に merge したとき、初版の「GraphQL 全面拒否」は `pr-digest` と `.agents/skills/implement-issue/required-checks` が `scripts/agent-gh dev api graphql` の読み取り query に依存しているため運用を壊すことが分かった（isRequired は GraphQL でしか取れず、GitHub App トークンでは GET /user が使えないことが多い）。hatai の判断の対象はコミット作成経路なので、拒否対象を GraphQL mutation に限定し、読み取り query は残す形に変え、Issue 本文の受け入れ条件を更新して理由をコメントに記録した。
- `pr-digest --reply` が `POST /repos/hatai/Pelway/pulls/<pr>/comments/<id>/replies` を使うため、許可リストに追加した。レビュー指摘への返信は修正 round の必須経路。
- `agent-gh-resign` は wrapper を通らず plain `gh` を GH_TOKEN 付きで直接呼ぶため、今回の許可リストは署名付け替えフローに影響しないことを確認した。
- ruleset の無効化の戻し手順を `-X PATCH -f enforcement=disabled` から `-X PUT --input`（jq で enforcement を disabled にした JSON）に直した。GitHub REST の repository ruleset 更新は PUT であり PATCH は存在しない。

## 失敗の筋の見直し（round 2）

- 失敗の筋: GraphQL の文字列検査をすり抜けて mutation を送る。確かめ方: mutation・subscription・createCommitOnBranch を含む query は拒否、読み取り query（`query { viewer { login } }`）は通ることを `bash scripts/tests/agent-gh.test.sh` で確かめる。この検査は事故防止の近似であり、攻撃者への境界ではない（docs/agents/agent-rulesets.md に明記）。

### 検証

- `bash scripts/tests/agent-gh.test.sh` — ok（merge 後の最終版）
- `bash scripts/tests/agent-ruleset.test.sh` — ok
- `mise run deny-check` は初回 RUSTSEC-2026-0620（curve25519-dalek 5.0.0）で失敗したが、これは依存の時間経過によるものでブランチの変更と無関係。origin/main はすでに 5.1.0 に更新済みで、merge によって解消した。

## 実装者メモ（round 1）

対象 head: 32c41afe9ab1cb6da0ae740404ad1aa4a9452744

1. 詰まった箇所: 手順 6: 初回 `mise run verify` は RUSTSEC-2026-0620（curve25519-dalek 5.0.0）で deny-check に失敗したが、ブランチの変更とは無関係の時間経過によるもので、origin/main の merge（5.1.0 更新済み）で解消した。GraphQL 全面拒否は pr-digest・required-checks を壊すため、mutation 限定の拒否に変えて Issue 本文を更新し、理由をコメントに記録した（https://github.com/hatai/Pelway/issues/684#issuecomment-7311085186）。
2. 曖昧だった文: 「`graphql` 呼び出しが、fnox から秘密を読む前に終了コード 2 で拒否される」（Issue #684 受け入れ条件）— 全面拒否は自分が本文を書いたときの解釈で、運用経路と矛盾したため mutation 限定に直した。
3. 仮定と解釈: 読み取りの GraphQL query はコミット作成経路ではないため許可してよいと解釈。文字列検査は事故防止の近似で、境界は ruleset に置く方針と両立する。選ばなかった解釈: GraphQL を全面拒否して pr-digest 等を REST に移植する（isRequired は GraphQL でしか取れず不可能）。
4. 足りなかった情報・検証手段: repository ruleset 更新 API に PATCH が無いことは最初の手順稿で誤り、PUT --input に直した。ruleset の実際の適用と確認は hatai の作業のため未検証。agent-gh-resign は merge コミットを表現できず、このブランチの push は署名なしのまま残る（既知の制限どおり）。
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に「既存の運用経路が依存する呼び出しを拒否条件に含めないか、実装前に使用箇所を洗う」を足す。

検証（round 1）: `bash scripts/tests/agent-gh.test.sh` ok、`bash scripts/tests/agent-ruleset.test.sh` ok、`mise run pr-size` +314/-2、`TMPDIR=/dev/shm/pelway-tmp-684 mise run verify` exit 0（Finished in 384.06s、script-test 74 件 ok）。対象 head は push 後も変わらない（merge コミットを含むため resign は表現不能でスキップ）。

使ったスキル: implement-issue、write-issue、write-pull-request、pr-watch、grilling、rust-supply-chain

## round 3: main 取り込みと verify（2026-12-08）

- origin/main を 2 回 merge（コンフリクトなし）。conductor-watch-ensure の stall 試験は #1006 で main 側が修正済み
- serde_json の RUSTSEC-2026-0649/0650 で deny-check が止まったが、main 側で 1.0.157 修正済みのものを取り込み解消
- 検証: `TMPDIR=$(mktemp -d /dev/shm/…) mise run verify` 通過（VERIFY_RC=0。sandbox で /tmp が nobody 所有のため make_run_dir の所有権検査に引っかかり、所有する /dev/shm 配下を使用）。`mise run pr-size` +328/-2
- 既定からの逸脱（hatai/開発リードの直接指示による）: `scripts/agent-gh` を変える PR だがレビューを実装担当から委託する（codex_review・devin_review の 2 本。Claude・GLM は使わない）

## round 4: レビュー must-fix への対応

### 失敗の筋の見直し（round 4）

- 失敗の筋: `-XDELETE`・`-fmessage=x` などの連結ショートハンドが `-*)` に落ちて解析されず、GET 扱いで検査をすり抜ける（devin レビュー指摘。Git Data API 書き込み・ref 削除・PR マージが通る）。確かめ方: `dev_rejects_concat_method_delete`・`dev_rejects_concat_field_commit`・`dev_rejects_concat_method_merge` が終了コード 2 で拒否することを `bash scripts/tests/agent-gh.test.sh` で確かめる。
- 失敗の筋: 解析できない未知の `-` 引数を通すと、値を取るオプションの解釈ずれで検査と実挙動が食い違う。確かめ方: `dev_rejects_unknown_long_flag`・`dev_rejects_hostname`・`dev_rejects_hostname_eq` の拒否を同じテストで確かめる。
- 失敗の筋: 許可リストが運用経路を拒否し起票が止まる（`POST /milestones` と `{owner}/{repo}` プレースホルダ形）。確かめ方: `dev_allows_milestone_post`・`dev_allows_placeholder_issue_post`・`dev_allows_placeholder_comment_post` が exit 0 で通ることを同じテストで確かめる。

## 失敗の筋（round 4 の最終）

- 失敗の筋: 連結ショートハンド・未知の引数による検査すり抜け。確かめ方: 上記 dev_rejects_concat_*・dev_rejects_unknown・dev_rejects_hostname 各テスト。
- 失敗の筋: GraphQL の文字列検査をすり抜けた mutation。確かめ方: dev_rejects_api_graphql_mutation ほか（round 2 から継続）。
- 失敗の筋: Git Data API への書き込みによる署名なし bot コミット。確かめ方: dev_rejects_git_commit_create ほか Git Data 系の拒否テスト（round 1 から継続）。
- 外した筋: なし。
