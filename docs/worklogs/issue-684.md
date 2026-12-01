# Issue #684 実装者メモ

## 失敗の筋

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

### 失敗の筋（追加）

- 失敗の筋: GraphQL の文字列検査をすり抜けて mutation を送る。確かめ方: mutation・subscription・createCommitOnBranch を含む query は拒否、読み取り query（`query { viewer { login } }`）は通ることを `bash scripts/tests/agent-gh.test.sh` で確かめる。この検査は事故防止の近似であり、攻撃者への境界ではない（docs/agents/agent-rulesets.md に明記）。

### 検証

- `bash scripts/tests/agent-gh.test.sh` — ok（merge 後の最終版）
- `bash scripts/tests/agent-ruleset.test.sh` — ok
- `mise run deny-check` は初回 RUSTSEC-2026-0620（curve25519-dalek 5.0.0）で失敗したが、これは依存の時間経過によるものでブランチの変更と無関係。origin/main はすでに 5.1.0 に更新済みで、merge によって解消した。
