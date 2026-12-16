# Issue #1221 の作業ログ

## 失敗の筋

- 失敗の筋: `.github/workflows/` の runs-on に Checklane のラベルが 1 つでも残り、その job が「Set up runner」で落ちる。
  確かめ方: `git grep -n 'runs-on: checklane' -- .github/workflows` が何も出さない。
- 失敗の筋: runs-on 以外の行（ジョブ名・必須チェック名・needs・steps）が変わり、必須チェックが外れる。
  確かめ方: `git diff -U0` の変更行が runs-on の 18 行と `scripts/tests/verify-trigger.test.sh` の 1 行だけである。
- 失敗の筋: `scripts/tests/verify-trigger.test.sh` が script-test の runs-on を Checklane のラベルに固定していて、PR の verify が落ちる。
  確かめ方: `bash scripts/tests/verify-trigger.test.sh` が FAIL を出さずに exit 0。
- 失敗の筋: 戻すときにどの行がどのラベルだったか分からなくなる。
  確かめ方: PR 本文に変更前のラベル（2 vCPU 16 行・4 vCPU 2 行）の行番号つきの一覧がある。

## 経緯

- Checklane のクレジット切れ（2026-12-16 12:32 JST ごろから）への一時対応。hatai の指示（2026-12-16 13:11 JST・13:12 JST）。
- リポジトリ変数での切り替えはできない（runs-on が文字列で直接書かれている）。
- `.github/jactionlint.yaml` の self-hosted-runner のラベル一覧は、戻すときに要るので残した。
- `uses:` は変えていないので `actions.lock` の再生成は要らない。

## 失敗の筋の見直し（round 2）

- 失敗の筋: Ubuntu 24.04 の GitHub-hosted runner では AppArmor が非特権 user namespace を制限し、入れ子の bwrap が作れない。
  確かめ方: `bash scripts/tests/verify-trigger.test.sh` が script-test の 3 ジョブに `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0` の step があることを確かめる。
- 失敗の筋: runner の HOME に `.ssh` や git identity が無く、agent-sandbox の試験が sandbox の検査ではなくホスト環境の差で落ちる。
  確かめ方: `scripts/tests/agent-sandbox.test.sh` が `.ssh` を一時 fixture として用意し、git identity は一時リポジトリの local config にだけ入れる。
- 失敗の筋: CI の `CARGO_TARGET_DIR` が probe の sandbox の外を指し、cargo probe が read-only で落ちる。
  確かめ方: 外側を指す `CARGO_TARGET_DIR` では `cargorc=101`、probe 内へ隔離すると `cargorc=0` になることを入れ子の sandbox で確かめる。
- 失敗の筋: 深い JSON の扱いが Python の `json.loads` の実装・再帰制限に依存し、「入れ子が深すぎます」が出ない。
  確かめ方: `scripts/red-check HEAD --keep scripts/tests/review-context-scan.test.sh -- bash scripts/tests/review-context-scan.test.sh` が `malformed_deep_json_boundary` で落ち、新しい実装では Python 3.11/3.12/3.13 で `bash scripts/tests/review-context-scan.test.sh` が通る。
- 失敗の筋: 送信 deadline の試験が 2 回目の fnox にも 25 秒を使い、共有 deadline を越えた待ちと正しい 40 秒の終了を 5 秒の余裕だけで見分けている。
  確かめ方: `cargo nextest run -p pelway-agent-watch --test once send_deadline_covers_secrets_and_curl --locked --profile ci` が約 40 秒で通り、共有 deadline を外した形では 50 秒を超える入力になっている。


## 失敗の筋（round 2 の最終）

- 失敗の筋: script-test ジョブ以外にも user namespace を許す step が広がり、CI のカーネル攻撃面が必要以上に広がる。
  確かめ方: `scripts/tests/verify-trigger.test.sh` が script-test の 3 ジョブの step 名・順序・run を固定し、ほかの実行キーを許さない。
- 失敗の筋: `.ssh` の一時 fixture が既存のディレクトリや中身を消す。
  確かめ方: `scripts/tests/agent-sandbox.test.sh` は `.ssh` が無いときだけ作り、作ったときだけ `rmdir` する。中身があるときは消えない。
- 失敗の筋: JSON の深さの前検査が、文字列の中の括弧を入れ子と数えて正常なセッションを測定不能にする。
  確かめ方: `json_nesting_too_deep` は引用符とエスケープを追跡する。`bash scripts/tests/review-context-scan.test.sh` が通る。
- 失敗の筋: 送信 deadline の試験が緩くなり、共有 deadline を外しても通る。
  確かめ方: 2 回目の fnox を 60 秒にし、共有 deadline が無い形は 50 秒を超える。`send_deadline_covers_secrets_and_curl` は正しい実装で約 40 秒に収まることを確かめる。

## 実装者メモ（round 2）

対象 head: 8c44e976bc22b60d65cc6999cb6b3a9400bba842

1. 詰まった箇所: 手順 4: agent-sandbox の本体試験は現在の sandbox では host-only で skip になり、CI ログ取得も指示で限られたため、入れ子の sandbox での部分再現に分けた。
2. 曖昧だった文: 「試験の意味（secrets の取得と curl を合わせた締め切りを守ること）を保ったまま安定させる」（T3 Code の修正依頼）
3. 仮定と解釈: Ubuntu 24.04 runner の使い捨て VM でだけ user namespace を許す step は CI の信頼境界を広げないと解釈し、試験 skip より実測を選んだ。本番の 40 秒 deadline は変えず、試験入力で共有 deadline の有無を分離した。Issue 本文の「steps は変えない」条件より、この round の修正依頼にある sysctl step を足す候補を優先した。
4. 足りなかった情報・検証手段: GitHub runner 上の正確な Python ビルドごとの `json.loads` の挙動と、sandbox 外のホストで `scripts/tests/agent-sandbox.test.sh` を通しで動かす手段。この host の `/tmp` は `nobody` 所有で、TMPDIR なしの `mise run verify` は既存の `.agents/skills/verify-pelway/verify-run.test.sh` だけに落ちた。`TMPDIR=/dev/shm/pelway-verify-tmp-issue1221-$$ mise run verify` は exit 0（`script-test: 104 tests ok`、408.66 秒）、`mise run pr-size` は exit 0（`pr-size: +146 / -33`）。push 後の resign は `.github/workflows/verify.yml は .github/workflows/ 配下の変更（現在の App 権限では再現できない）` と出し、実装 commit は署名なしのまま（技術的制約）。
5. 改善案: `docs/dev-environment.md`の「CI（GitHub Actions）」に「script-test ジョブは Ubuntu 24.04 の user namespace 制限を job 内でだけ緩める」を足す

使ったスキル: `.agents/skills/implement-issue`, `mbx`（cargo/nextest の経路確認）

既定からの逸脱: `.agents/skills/implement-issue` 手順 8（レビューの委託）。hatai の T3 Code 修正依頼がこの round ではレビューと QA を開発リードが立てると明示したため、この round では委託しない。
