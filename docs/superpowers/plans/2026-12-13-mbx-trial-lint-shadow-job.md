# mbx 試行の影ジョブ（lint）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Issue #1155 の試行として、`.github/workflows/verify.yml` に影ジョブ `lint (mbx trial)` を 1 つ追加し、mbx のキャッシュ方式と既存の actions/cache 方式の所要時間を同じ run で比べられるようにする。

**Architecture:** ジョブの内容は既存の `lint` と同じで、キャッシュの段だけを `jdx/mr-boxington-action`（backend は既定の `github`）に置き換える。集約ジョブ `mise run verify` の `needs` には入れないので、結果は必須チェックに影響しない。既存の `lint`、`test`、`coverage`、nightly は変えない。

**Tech Stack:** GitHub Actions、`jdx/mr-boxington-action` v1.10.0（コミット `3f106fb3da31d787c9c05b5b3fdb3f9b4ffca0b6`）、mbx 2.0.1（`mise.toml` が固定）、yq（`scripts/tests/verify-trigger.test.sh`）、jactionlint（`scripts/actions-lock-check.sh`）。

**Spec:** Issue #1155（https://github.com/hatai/Pelway/issues/1155）と、2026-12-13 のセッションで hatai が承認した設計。設計の全文は次の Global Constraints に置く。

## Global Constraints

- 変更は PR #1156 のブランチ `mrboxington-stup` に入れる（hatai の指示により、別 PR にはしない）。実装は一時的な作業ツリー `/home/hatai/repos/hatai/Pelway-worktrees/mbx-trial-1155`（ブランチ `mbx-trial-1155`、`mrboxington-stup` の `8871d1215` から）で行い、`mrboxington-stup` の作業ツリーへ移した。コミットと push は hatai の指示により agent が `scripts/agent-gh dev git` で行う。各 Task は検証で終える。
- ジョブ ID は `lint-mbx-trial`、表示名は `lint (mbx trial)`、`runs-on` は `checklane-2vcpu-ubuntu-2404`、`timeout-minutes` は `30`。
- `needs` は付けない。`if` は `github.event_name != 'pull_request' || github.event.pull_request.draft == false`（既存ジョブと同じ形。`scripts/tests/mise-pin.test.sh` が `needs: [dynamic-ci]` と Dynamic CI 条件付きの `if` を `lint` と `test` にだけ許し、jactionlint はジョブレベルの `github.pull_request` を弾くため）。
- ジョブの `env` は `CARGO_TARGET_DIR: ${{ github.workspace }}/target` の 1 つだけ（`target` ペイロードは `CARGO_TARGET_DIR` で移した先を運ばないため）。
- Action の参照は `jdx/mr-boxington-action@v1.10.0`。`with` は `cache-key-suffix: ${{ github.job }}`、`cache-generation: trial-1155`、`save-on-pull-request: true` の 3 つだけ。`version` は指定しない（mise-action が PATH に出す mbx を使う）。`backend` は既定なので書かない。
- Action のステップ名は `Setup mbx cache (mr-boxington-action)`、`id` は `mbx`、`if` は `steps.docs_only.outputs.skip != 'true'`。
- 検査の中身は `lint` と同じにする。`Detect docs-only changes` と `Verify (mise run verify-lint)` の `run` は `lint` とバイト単位で同一、`Verify` の `env` は `DOCS_ONLY_SKIP` だけ。
- `actions.lock` は生成物と同じ形式で手書きし、hatai が `gh actions-lock` を再実行して差分が無いことを確認する。
- 対象外: `test` ジョブの試行、nightly と coverage、remote backend、既存ジョブの変更。

## Review Focus

- Action が `lint` など本体のジョブに紛れ込む（`save-on-pull-request` が本体に広がる）→ Task 1 の `mbx-action-jobs` が検出する。
- 影ジョブが集約の `needs` に入る → 既存の `verify-aggregate-needs`（`[lint, static, test]` の完全一致）が検出する。
- docs 系だけの PR で多ギガバイトのキャッシュを復元する → Task 1 の `mbx-trial-action-skip` が検出する。
- 影ジョブの検査が `lint` と変わる → Task 1 の `same_as_lint` が検出する。
- 手書きの `actions.lock` のコミット sha や id の誤り → ローカルの検査では検出できない。hatai が `gh actions-lock` で確認する（Task 2 の Step 5）。初回 run でキャッシュ容量が既存エントリを押し出す → 試行中の観測対象（このプランの対象外）。

---

### Task 1: 影ジョブの検査を先に書く

**Files:**
- Modify: `scripts/tests/verify-trigger.test.sh`（`# --- security-scan.yml` の行の前に追加）

**Interfaces:**
- Produces: `same_as_lint <name> <step-name>`（影ジョブのステップの `run` が `lint` の同じステップと一致することを確かめる関数）

- [ ] **Step 1: 検査を書く**

`want` と `want_step_if` を使い、次を追加する。`${{ }}` を含む式は bash の単一引用符で書く。

```bash
# --- verify.yml: Issue #1155 の試行の影ジョブ lint (mbx trial) ---
# 集約の対象外。jdx/mr-boxington-action と、保存を PR に広げる save-on-pull-request はこのジョブにだけ置く。
want mbx-trial-present "$VERIFY" '.jobs["lint-mbx-trial"] | (.name == "lint (mbx trial)" and has("steps"))' 'true'
want mbx-trial-no-needs "$VERIFY" '.jobs["lint-mbx-trial"] | (has("steps") and ((has("needs")) | not))' 'true'
want mbx-trial-if "$VERIFY" '.jobs["lint-mbx-trial"]["if"]' "$DRAFT_IF"
want mbx-trial-runs-on "$VERIFY" '.jobs["lint-mbx-trial"]["runs-on"]' 'checklane-2vcpu-ubuntu-2404'
want mbx-trial-env "$VERIFY" '.jobs["lint-mbx-trial"].env | (.CARGO_TARGET_DIR == "${{ github.workspace }}/target" and ((keys | join(",")) == "CARGO_TARGET_DIR"))' 'true'
# Action を使うジョブ名の一覧。yq 4.54 では `.key as $k | … | select(…) | $k` が選択に関係なく全ジョブ名を返すため、
# ジョブ名と一致した uses を 1 つの文字列にしてから絞る。
MBX_ACTION_JOBS='[.jobs | to_entries[] | .key + "=" + ([.value.steps[]? | (., .parallel[]?) | select((.uses? // "") | downcase | test("mr-boxington-action")) | .uses] | join(","))] | map(select(test("=.+"))) | map(split("=")[0]) | unique | join(",")'
want mbx-action-jobs "$VERIFY" "$MBX_ACTION_JOBS" 'lint-mbx-trial'
want mbx-action-ref "$VERIFY" '.jobs["lint-mbx-trial"].steps[]? | select((.uses? // "") | downcase | test("mr-boxington-action")) | .uses' 'jdx/mr-boxington-action@v1.10.0'
want mbx-action-with "$VERIFY" '.jobs["lint-mbx-trial"].steps[]? | select((.uses? // "") | downcase | test("mr-boxington-action")) | .with | (.["cache-key-suffix"] == "${{ github.job }}" and .["cache-generation"] == "trial-1155" and .["save-on-pull-request"] == true and ((keys | sort | join(",")) == "cache-generation,cache-key-suffix,save-on-pull-request"))' 'true'
want mbx-trial-action-id "$VERIFY" '.jobs["lint-mbx-trial"].steps[] | select(.name == "Setup mbx cache (mr-boxington-action)") | .id' 'mbx'
want mbx-trial-action-no-coe "$VERIFY" '.jobs["lint-mbx-trial"].steps[] | select(.name == "Setup mbx cache (mr-boxington-action)") | (has("continue-on-error") or has("shell") or has("working-directory"))' 'false'
want_step_if mbx-trial-action-skip lint-mbx-trial 'Setup mbx cache (mr-boxington-action)' "$DOCS_SKIP_IF"
want_step_if mbx-trial-report-skip lint-mbx-trial 'Report mbx cache state' "$DOCS_SKIP_IF"
want "mbx-trial-checkout-depth" "$VERIFY" '.jobs["lint-mbx-trial"].steps[0].with["fetch-depth"] // "null"' '0'
want_step_count mbx-trial-docs-only-step lint-mbx-trial docs_only 1
for step in 'Install Linux native dependencies for client builds' 'Fetch dependencies'; do want_step_if "mbx-trial-conditional-${step//[^A-Za-z0-9]/_}" lint-mbx-trial "$step" "$DOCS_SKIP_IF"; done
for step in 'Setup mise (official action)' 'Assert mise version' 'Trust project config'; do want_step_if "mbx-trial-always-${step//[^A-Za-z0-9]/_}" lint-mbx-trial "$step" 'null'; done
want_step_if mbx-trial-always-verify lint-mbx-trial 'Verify (mise run verify-lint)' 'null'
want_step_env_exact mbx-trial-verify-env-exact lint-mbx-trial 'Verify (mise run verify-lint)'
want_step_no_disable_keys mbx-trial-verify-no-disable-keys lint-mbx-trial 'Verify (mise run verify-lint)'
want_step_no_disable_keys mbx-trial-detect-no-disable-keys lint-mbx-trial 'Detect docs-only changes'
# 検査の中身が lint と同じことは、lint の run そのものと比べる（定数を複製しない）。
same_as_lint() { local a b; a="$(JOB=lint STEP="$2" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$VERIFY" 2>/dev/null)"; b="$(JOB=lint-mbx-trial STEP="$2" yq -r '([.jobs[env(JOB)].steps[] | select(.name == env(STEP)) | .run])[0] | @base64' "$VERIFY" 2>/dev/null)"; [[ -n "$b" && "$a" == "$b" ]] || failures+=("$1: run differs from lint's"); }
same_as_lint mbx-trial-verify-run-same-as-lint 'Verify (mise run verify-lint)'; same_as_lint mbx-trial-detect-run-same-as-lint 'Detect docs-only changes'
# 陰性: 本体の lint に Action を足したら、影ジョブだけに置く検査が失敗しなければならない。
vt="$(mktemp -d)"; yq '.jobs.lint.steps += [{"name": "x", "uses": "jdx/mr-boxington-action@v1.10.0"}]' "$VERIFY" >"$vt/other.yml"; got="$(yq -r "$MBX_ACTION_JOBS" "$vt/other.yml")"; [[ -n "$got" && "$got" != "lint-mbx-trial" ]] || failures+=("lint に Action を足しても検出しない（got $(printf '%q' "$got")）"); rm -rf "$vt"
```

- [ ] **Step 2: 失敗を確認する**

Run: `bash scripts/tests/verify-trigger.test.sh`
Expected: 終了コード 1。`mbx-trial-present` など影ジョブの検査が失敗する。陰性の検査は失敗しない（変異後のファイルには `lint` にだけ Action があるため `got` は `lint` で、`lint-mbx-trial` と等しくない）。

### Task 2: 影ジョブと actions.lock を実装する

**Files:**
- Modify: `.github/workflows/verify.yml`（`lint` ジョブの定義の直後、`# テスト。cargo test は ...` のコメントの前に追加）
- Modify: `.github/workflows/actions.lock`

**Interfaces:**
- Consumes: Task 1 の検査
- Produces: ジョブ `lint-mbx-trial`（ステップ `mbx` の出力 `mbx-version`、`cache-hit`、`cache-save-eligible`、`cache-save-reason`、`cache-primary-key` を `Report mbx cache state` が 1 行に出す）

- [ ] **Step 1: ジョブを書く**

`lint` の手順を踏襲する。コメントには、試行であること、`needs` と Dynamic CI 条件を付けない理由、`CARGO_TARGET_DIR` を `target/` に戻す理由、`save-on-pull-request` が Issue #1155 の hatai の承認によること、試行後にこのジョブを置き換えるか取り除くことを書く。ステップは次の順。

1. `Checkout`（`lint` と同じ `with`）
2. `Detect docs-only changes`（`lint` と同じ `env` と `run`、`id: docs_only`）
3. `Install Linux native dependencies for client builds`（`lint` と同じ `if` と `run`）
4. `Setup mise (official action)`、`Assert mise version`、`Trust project config`（`lint` と同じ）
5. `Setup mbx cache (mr-boxington-action)`（Global Constraints の値）
6. `Report mbx cache state`。`env` で `MBX_VERSION: ${{ steps.mbx.outputs.mbx-version }}`、`MBX_CACHE_HIT: ${{ steps.mbx.outputs.cache-hit }}`、`MBX_SAVE: ${{ steps.mbx.outputs.cache-save-eligible }}`、`MBX_SAVE_REASON: ${{ steps.mbx.outputs.cache-save-reason }}`、`MBX_KEY: ${{ steps.mbx.outputs.cache-primary-key }}` を渡し、`run` は `echo "mbx=${MBX_VERSION} cache-hit=${MBX_CACHE_HIT} save=${MBX_SAVE} (${MBX_SAVE_REASON}) key=${MBX_KEY}"`。`if` は `steps.docs_only.outputs.skip != 'true'`。
7. `Fetch dependencies`（`lint` と同じ）
8. `Verify (mise run verify-lint)`（`lint` と同じ `env` と `run`）

- [ ] **Step 2: actions.lock に手書きで追加する**

`workflows` の `.github/workflows/verify.yml` の一覧に `'jdx/mr-boxington-action@v1.10.0'` を `'jdx/mise-action@v5.4.0'` の次に足す。`dependencies` に、`'jdx/mise-action@v5.4.0'` の次の項目として次を足す（辞書順）。

```yaml
    'jdx/mr-boxington-action@v1.10.0':
        ref: 'v1.10.0'
        commit: 'sha1-3f106fb3da31d787c9c05b5b3fdb3f9b4ffca0b6'
        owner_id: 216188
        repo_id: 1345301886
```

- [ ] **Step 3: Task 1 の検査が通ることを確認する**

Run: `bash scripts/tests/verify-trigger.test.sh`
Expected: `verify-trigger: ok`、終了コード 0。

- [ ] **Step 4: workflow の静的検査を実行する**

Run: `mise exec -- jactionlint && bash scripts/actions-lock-check.sh && bash scripts/tests/mise-pin.test.sh && bash scripts/tests/actions-lock-check.test.sh`
Expected: すべて終了コード 0（`mise-pin` は `PASS mise-pin`）。

- [ ] **Step 5: hatai が lock の生成物を確認する**

Run（hatai）: `gh actions-lock && git diff --exit-code .github/workflows/actions.lock`
Expected: 差分なし。

### Task 3: ドキュメントに影ジョブを書く

**Files:**
- Modify: `docs/dev-environment.md`（「CI（GitHub Actions）」のジョブ一覧の表と、その直後の箇条書き）

- [ ] **Step 1: 表に 1 行と箇条書きを 1 つ足す**

表の `lint` の行の次に `| `lint-mbx-trial` | `lint (mbx trial)` | `verify-lint`（試行中の影ジョブ。下記参照） | clippy / 契約型の書き出し |` を置く。箇条書きには、Issue #1155 の試行のための影ジョブで集約ジョブの `needs` には入らないこと、`lint` と同じ検査をキャッシュを `jdx/mr-boxington-action` に替えて実行し同じ run の `lint` と比べること、保存が main への push に加えて same-repository の PR でも行われること（`save-on-pull-request`。hatai の承認による）、`cache-generation` が `trial-1155` で試行のエントリのキーが `Linux-x64-mbx-trial-1155-` で始まること、試行後に `lint` を置き換えるかこのジョブを取り除き試行のキャッシュを消すことを書く。

- [ ] **Step 2: 仕上げの検証**

Run: `mise run shellcheck && mise exec -- typos docs/dev-environment.md .github/workflows/verify.yml scripts/tests/verify-trigger.test.sh && mise exec -- hk check --step typos --step trailing_whitespace --step newlines .github/workflows/verify.yml .github/workflows/actions.lock scripts/tests/verify-trigger.test.sh && git diff --check`
Expected: すべて終了コード 0。

### Task 4: 測定を Issue #1155 に残す（push のあと。hatai が push し、agent が採集する）

**Files:**
- Modify（hatai が投稿）: Issue #1155 のコメント

- [ ] **Step 1: 試行の PR を 3 revision 以上 push する**

1 回目はキャッシュが無いため冷たい状態。2 回目以降がその PR のスコープのエントリを復元する。

- [ ] **Step 2: 各 run の数字を採る**

GitHub API で、同じ run の `lint (fmt / clippy)` と `lint (mbx trial)` について次を採る。Verify ステップの時間、キャッシュの復元と保存の時間とサイズ（`lint` は `Restore build cache` と `Post Restore build cache`、影ジョブは Action の restore と post）、影ジョブの `Report mbx cache state` の行、Verify ステップの `mbx[cache]:` の行、キーが `Linux-x64-mbx-trial-1155-` で始まるキャッシュ エントリのサイズ、リポジトリのキャッシュ使用量の合計。

- [ ] **Step 3: 表で Issue #1155 に記録する**

上の数字と、`test` ジョブを試行の対象外にした理由（verify-test ステップの長さは `script-test` 101 本の時間で決まり、Rust 側の `test` タスクは並走して先に終わるため）、nightly と coverage を対象外にした理由、`save-on-pull-request` を影ジョブに限って有効にした承認の記録を書く。採用するかどうかの判断は hatai が行う。

## 最終レビューでの修正

Task 1〜3 の実装後に別コンテキストのレビューを受け、検査の検出力と文書の正確さを次のように直した。Task 1 のコード例は修正前の形なので、実物は `scripts/tests/verify-trigger.test.sh` を参照する。

- Action を使うジョブを数える式など 3 式は `explode(.) | ` で始める。YAML のアンカー・エイリアス（`uses: *a`）で本体のジョブに Action を隠す変異を検出できるようにするため。
- `lint` との一致は `run` だけでなくステップ全体（正規化した JSON）で比べる。対象は Checkout、Detect、Install、Setup mise、Assert、Trust、Fetch、Verify の 8 ステップ。
- 手順の順序を `mbx-trial-step-order` で固定する。
- Action のステップに `env` を付ける変更を `mbx-trial-action-no-extra` が検出する。
- 陰性の検査を 5 つ（lint への追加、test へのエイリアス経由の追加、Detect の env 変更、手順の削除、Action ステップへの env 付加）に増やす。
- `Report mbx cache state` の環境変数名を `TRIAL_` で始める（mbx は `MBX_*` を設定名として読むため）。
- workflow のコメントを直す。Action の `target` ペイロードは管理対象 target のビューだけを無効にし（`MBX_TARGET_VIEWS=0`）、Linux ではネイティブのリンクキャッシュを有効にする（`MBX_CACHE_LINKS=1`）。
- `docs/dev-environment.md` の、ネイティブ依存を入れるジョブと docs 系だけの PR で cargo を省くジョブの一覧に `lint-mbx-trial` を加え、「ビルドキャッシュ」の冒頭に影ジョブが `actions/cache` を使わない旨を書く。
