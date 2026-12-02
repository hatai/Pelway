# Issue #406 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: gh の stderr に GitHub トークンやトークン系環境変数の値が混ざると、観測性の追加が `.error` や `watch.log` に秘密を写す
  確かめ方: `scripts/tests/conductor-watch-board-queue.test.sh` の gh-read 試験と item-edit 失敗試験で、トークンらしい文字列が結果 JSON・巡回出力に出ないことを確認する
- 失敗の筋: stderr の 2 行目以降や制御文字まで残すと、必要な診断より多い情報がログに残り、1 行のイベント出力が崩れる
  確かめ方: 同じ試験で、stderr の 2 行目が結果 JSON・巡回出力に出ないことを確認する
- 失敗の筋: `view`・`field-list`・`item-list`・`item-edit` の失敗を同じ理由に潰すと、認証の読み取り失敗と書き込み失敗を区別できない
  確かめ方: 同じ試験で `gh-read-view`・`gh-read-field-list` の理由が分かれることを確認し、item-edit の失敗は従来どおり `item-edit` と記録されることを確認する
- 失敗の筋: エラー記録の追加で正常系の item 解決や `item-edit` の引数を変えると、ボード Status の更新自体が壊れる
  確かめ方: 既存の `scripts/tests/conductor-watch-board-queue.test.sh` の正常系（Issue 番号指定・item id 指定）が通ることを確認する

## 失敗の筋（最終）

- 失敗の筋: gh の stderr に GitHub トークンやトークン系環境変数の値が混ざると、観測性の追加が `.error` や `watch.log` に秘密を写す
  確かめ方: `scripts/tests/conductor-watch-board-queue.test.sh` で、ghp_ / ghs_ / github_pat_ / GH_TOKEN の値が結果 JSON・巡回出力に出ないことを確認する
- 失敗の筋: stderr の 2 行目以降まで残すと、必要な診断より多い情報がログに残り、1 行のイベント出力が崩れる
  確かめ方: 同じ試験で、stderr の 2 行目が結果 JSON・巡回出力に出ないことを確認する
- 失敗の筋: `view`・`field-list`・`item-list`・`item-edit` の失敗を同じ理由に潰すと、認証の読み取り失敗と書き込み失敗を区別できない
  確かめ方: 同じ試験で `gh-read-view`・`gh-read-field-list`・`item-list`・`item-edit` の理由が分かれることを確認する
- 失敗の筋: エラー記録の追加で正常系の item 解決や `item-edit` の引数を変えると、ボード Status の更新自体が壊れる
  確かめ方: 同じ試験の正常系（Issue 番号指定・item id 指定）と `mise run verify` で確認する

## 実装者メモ（round 1）

対象 head: c2e0726ca3016bb307328fd51c0d0021de5eaec2

1. 詰まった箇所: 手順 6: 最初の `mise run verify` はディスク不足、次は新規 RustSec 警告 `RUSTSEC-2026-0620`（`curve25519-dalek v5.0.0`）、lock 更新後は `.agents/skills/verify-pelway/verify-run.test.sh` と `scripts/tests/conductor-rebuild.test.sh` で落ちた。最後の 2 件は、この環境では `/tmp` の所有者が `nobody` になるためで、`bwrap` で `/tmp` を自分所有の一時 tmpfs に見せた名前空間では単体で通った。
2. 曖昧だった文: 「conductor-watch の gh 失敗時に、stderr の 1 行目（秘密を伏せた形）が `.error` と `watch.log` の両方に残る」（Issue #406「受け入れ条件（2026-11-29 追記、hatai の承認のもと Muse が判断）」）
3. 仮定と解釈: 「秘密を伏せた形」は、`GH_TOKEN`・`GITHUB_TOKEN`・`GH_ENTERPRISE_TOKEN`・`GITHUB_ENTERPRISE_TOKEN` の値そのものと、GitHub トークンの形（`gh?_*`・`github_pat_*`）を伏せる意味と解釈した。残す 1 行目は空でない最初の行とし、制御文字は `?`、長さは 240 文字に切り詰めた。`watch.log` は `conductor-watch-ensure.sh` が標準出力・標準エラーを追記するログなので、巡回の `QUEUE ... detail=...` 行に載せれば残ると解釈した。`cargo deny` を通す `curve25519-dalek v5.0.0` → `v5.1.0` の lock 更新は機能差分ではないが、CI も同じ警告で落ちるため補助差分として残す。選ばなかった解釈: lock を戻して CI を赤いまま残す。
4. 足りなかった情報・検証手段: 2026-11-17 当時の `gh` stderr・systemd 実行環境の値は残っていないため直接原因は確定できない（受け入れ条件どおり対象外）。ホストの `/tmp` の所有者を直す手段はエージェント側に無く、検証だけを通常の所有者に見せる `bwrap` の名前空間で切り分けた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「6. 検査してコミットし、行数を確かめてから push する」に、「`verify-run.test.sh` の `make_run_dir` 系と `conductor-rebuild.test.sh` の権限系だけが揃って落ちるときは `/tmp` の所有者を確かめる」を足す。

使ったスキル: implement-issue、write-pull-request、pr-watch

## 失敗の筋の見直し（round 2）

変化なし（理由: この round は巡回出力に対する試験の不足を補い、runbook の記載ずれを直し、範囲外の `Cargo.lock` 差分を外した。`conductor-watch.sh` の観測性の挙動は変えていない）

## 失敗の筋（round 2 の最終）

- 失敗の筋: gh の stderr に GitHub トークンやトークン系環境変数の値が混ざると、観測性の追加が `.error` や `watch.log` に秘密を写す
  確かめ方: `bash scripts/tests/conductor-watch-board-queue.test.sh` で、ghp_ / ghs_ / github_pat_ / GH_TOKEN の値が結果 JSON・巡回出力に出ないことを確認する
- 失敗の筋: stderr の 2 行目以降まで残すと、必要な診断より多い情報がログに残り、1 行のイベント出力が崩れる
  確かめ方: 同じ試験で、stderr の 2 行目が結果 JSON・巡回出力に出ないことを確認する
- 失敗の筋: `view`・`field-list`・`item-list`・`item-edit` の失敗を同じ理由に潰すと、認証の読み取り失敗と書き込み失敗を区別できない
  確かめ方: 同じ試験で `gh-read-view`・`gh-read-field-list`・`item-list`・`item-edit` の理由が分かれることを確認する
- 失敗の筋: エラー記録の追加で正常系の item 解決や `item-edit` の引数を変えると、ボード Status の更新自体が壊れる
  確かめ方: 同じ試験の正常系（Issue 番号指定・item id 指定）と `mise run verify` で確認する

## 実装者メモ（round 2）

対象 head: d0af91986a20d877a8d840bcc83d9f8e830c1c7e

1. 詰まった箇所: 手順 9: Claude の must-fix どおり main を取り込むと、`Cargo.lock` は main が既に `curve25519-dalek v5.1.0` へ更新済みで、こちらの補助更新の理由は消えていた。merge では `tempfile` の `getrandom` 依存解決だけが残ったため、`Cargo.lock` を main の版に戻して PR の差分から外した。
2. 曖昧だった文: 「確かめ方が diff と食い違っている」（PR #933 の Claude レビュー、must-fix 1）
3. 仮定と解釈: 「巡回出力に 2 行目が出ない」は、部分一致する `detail=` 行の確認だけでは足りず、`out.log` 全体に 2 行目の文字列が無いことを確かめる意味と解釈した。選ばなかった解釈: 結果 JSON だけを確かめる既存の試験のまま、失敗の筋の文言を弱める。
4. 足りなかった情報・検証手段: round 2 では verify の前に修正コミットを作ってしまったが、push の前に `bwrap --dev-bind / / --tmpfs /tmp` の名前空間で `mise run verify` を実行し、`verify_rc=0` を確かめた。main 取り込みの merge を含むため `agent-gh-resign` は署名付け替えを行わず、push 後の対象 head は `d0af91986a20d877a8d840bcc83d9f8e830c1c7e` のままだった。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「9. レビュー結果を処理する」に、「main を取り込んだ後は補助差分の理由が main に吸収されていないかを確かめ、吸収されていれば差分から外す」を足す。

使ったスキル: implement-issue、write-pull-request、pr-watch

## 実装者メモ（round 3）

対象 head: 1d62233af9ca2642adbecd3d5ec1e3e48530c40e

1. 詰まった箇所: 手順 9: Claude の approve に残った `[文書のずれ]` は、runbook が `gh invocation failed` / `rc: -1` を起動失敗だけの値と書いていたのに、実装では 60 秒のタイムアウトも同じ値になるというずれだった。runbook 側を実装に合わせた。
2. 曖昧だった文: 「PR 本文だけで直せるものは本文だけで直し、head を変えないでください」（開発リードの直接指示）
3. 仮定と解釈: PR 本文は `gh invocation failed` の条件を書いていないため本文だけでは直せず、ずれのある `docs/agents/grokbot-runbook.md` を直す必要があると解釈した。選ばなかった解釈: 実装側でタイムアウトと起動失敗を分ける（レビュー指摘は文書のずれで、挙動の変更要求ではないため）。
4. 足りなかった情報・検証手段: なし。`bwrap --dev-bind / / --tmpfs /tmp` の名前空間で `mise run verify` を実行し、`verify_rc=0`・`script-test: 73 tests ok` を確かめた。
5. 改善案: `docs/agents/grokbot-runbook.md` の「ボード Status 更新キュー」に、「subprocess の例外をまとめて `None` にしている以上、起動失敗とタイムアウトは区別されない」を足す。

使ったスキル: implement-issue、write-pull-request、pr-watch

## 実装者メモ（round 4）

対象 head: be9ea1f124304d98474dedee30a3bcedefabafbf

1. 詰まった箇所: 手順 6: 最初の verify は通ったが、mise が `mise.lock` に baseline platform の取得情報を自動追記したため、テスト注釈だけのコミットの木と verify の印の木がずれて push が止まった。`MISE_LOCKED=1` を環境変数で渡すやり方では、その値が子プロセスの試験へ漏れて script-test が 4 件落ちた。`mise --locked run verify` では `MISE_LOCKED` が子へ漏れず、`mise.lock` も変わらないことを確かめてやり直した。
2. 曖昧だった文: 「モック gh の注釈が『MOCK_EDIT_FAIL があるとき item-edit は失敗する』のまままで、モックは `MOCK_VIEW_FAIL`・`MOCK_FIELD_FAIL`・`MOCK_ITEM_LIST_FAIL` も受ける」（PR #933 の GLM レビュー、行頭が `[文書のずれ]` の nit）
3. 仮定と解釈: 注釈は失敗旗の一覧として書くべきで、挙動や試験の追加までは求められていないと解釈した。選ばなかった解釈: `gh` を起動できない場合の試験追加や `gh invocation failed` の例外名の区別（同じレビューでは nit で、must-fix ではないため）。
4. 足りなかった情報・検証手段: mise が baseline platform の lock 情報をいつ自動追記するかは不明なまま。今回は `mise --locked run pr-size` で `mise.lock` が変わらないことと、`mise --locked x -- sh -c ...` で `MISE_LOCKED` が子へ漏れないことを確かめてから verify をやり直した。
5. 改善案: `docs/dev-environment.md` に、「mise が baseline platform の取得情報を自動追記して verify の印とコミットの木がずれたときは、環境変数ではなく `mise --locked run verify` でロックの自動追記を止める」を足す。

使ったスキル: implement-issue、write-pull-request、pr-watch
