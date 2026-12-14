#!/usr/bin/env bash
# scripts/agent-gh-resign のテスト。実際の git リポジトリと裸の origin を使い、
# gh だけをモックに差し替えて、createCommitOnBranch に渡す差分と ref の付け替えを確かめる。
# モックの gh は GitHub 側の動作（既存ファイルの mode 維持、expectedHeadOid の照合、
# ブランチ ref の移動、署名付きコミットオブジェクトの生成）を裸リポジトリで真似る。
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/agent-gh-resign"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

BIN="$ROOT/bin"
REMOTE_DIR="$ROOT/remote.git"
OTHER_DIR="$ROOT/other.git"
REPO="$ROOT/repo"
mkdir -p "$BIN" "$REPO"

# 偽の gh。
#   repo view                → リポジトリ名を返す
#   api graphql --input -    → createCommitOnBranch を真似る（expectedHeadOid を照合し、
#                              既存ファイルは mode を保ち、新規は 100644 で tree を作り、
#                              gpgsig 入りのコミットを作って ref を進める）
#   api repos/.../git/refs/heads/* (GET/PATCH) → 裸リポジトリの ref を読む/書く
cat >"$BIN/gh" <<'MOCK'
#!/usr/bin/env bash
printf 'ARGS=%s\n' "$*" >>"$CALL_LOG"
# scripts/agent-gh を通す試験（#641）のトークン発行。値は使われない。
if [[ "$1 $2" == "token generate" ]]; then
  printf '{"token":"fake-token","expires_at":"x"}\n'
  exit 0
fi
if [[ "$1 $2" == "repo view" ]]; then
  printf 'hatai/Pelway\n'
  exit 0
fi
[[ "$1" == "api" ]] || exit 9
shift
endpoint="" jqexpr="" method=GET has_input=0
prev=""
for a in "$@"; do
  case "$prev" in
    -X) method="$a" ;;
    --jq) jqexpr="$a" ;;
  esac
  case "$a" in
    repos/*) endpoint="$a" ;;
    graphql) endpoint="graphql" ;;
    --input) has_input=1 ;;
  esac
  prev="$a"
done
input=""
((has_input)) && input="$(cat)"
if [[ -n "$input" ]]; then
  n=0
  while [[ -e "$CALL_LOG.body.$n" ]]; do n=$((n + 1)); done
  printf '%s' "$input" >"$CALL_LOG.body.$n"
fi
out=""
if [[ "$endpoint" == "graphql" ]]; then
  if [[ "${FAIL_ON:-}" == "graphql" ]]; then
    echo '{"message":"injected failure"}' >&2
    exit 1
  fi
  inp="$(jq -r '.variables.input' <<<"$input")"
  b="$(jq -r '.branch.branchName' <<<"$inp")"
  exp="$(jq -r '.expectedHeadOid' <<<"$inp")"
  cur="$(git -C "$REMOTE_DIR" rev-parse "refs/heads/$b")"
  if [[ "$cur" != "$exp" ]]; then
    printf '{"errors":[{"message":"expectedHeadOid does not match"}]}\n'
    exit 0
  fi
  idx="$(mktemp)"
  GIT_INDEX_FILE="$idx" git -C "$REMOTE_DIR" read-tree "$exp^{tree}"
  while IFS= read -r a; do
    p="$(jq -r .path <<<"$a")"
    blob="$(jq -r .contents <<<"$a" | base64 -d | git -C "$REMOTE_DIR" hash-object -w --stdin)"
    mode="$(GIT_INDEX_FILE="$idx" git -C "$REMOTE_DIR" ls-files -s -- "$p" | awk '{print $1}')"
    GIT_INDEX_FILE="$idx" git -C "$REMOTE_DIR" update-index --add --cacheinfo "${mode:-100644},$blob,$p"
  done < <(jq -c '.fileChanges.additions[]?' <<<"$inp")
  while IFS= read -r p; do
    GIT_INDEX_FILE="$idx" git -C "$REMOTE_DIR" update-index --force-remove -- "$p"
  done < <(jq -r '.fileChanges.deletions[]?.path' <<<"$inp")
  if [[ "${CORRUPT_TREE:-}" == 1 ]]; then
    blob="$(printf 'corrupt tree fixture\n' | git -C "$REMOTE_DIR" hash-object -w --stdin)"
    GIT_INDEX_FILE="$idx" git -C "$REMOTE_DIR" update-index --add --cacheinfo "100644,$blob,corrupt-tree-fixture.txt"
  fi
  tree="$(GIT_INDEX_FILE="$idx" git -C "$REMOTE_DIR" write-tree)"
  rm -f "$idx"
  {
    printf 'tree %s\nparent %s\n' "$tree" "$exp"
    printf 'author pelway-dev[bot] <354990214+pelway-dev[bot]@users.noreply.github.com> %s +0000\n' "$(date +%s)"
    printf 'committer GitHub <noreply@github.com> %s +0000\n' "$(date +%s)"
    printf 'gpgsig fake-github-signature\n\n%s\n\n%s\n'  "$(jq -r .message.headline <<<"$inp")" "$(jq -r .message.body <<<"$inp")"
  } >"$REMOTE_DIR/.new-commit"
  sha="$(git -C "$REMOTE_DIR" hash-object -t commit -w --stdin <"$REMOTE_DIR/.new-commit")"
  git -C "$REMOTE_DIR" update-ref "refs/heads/$b" "$sha"
  if [[ "${CORRUPT_BEFORE_MOVE:-}" == 1 && -n "${CONCURRENT_BRANCH:-}" && ! -e "$REMOTE_DIR/.concurrent-push-done" ]]; then
    cur="$(git -C "$REMOTE_DIR" rev-parse "refs/heads/$CONCURRENT_BRANCH")"
    tree="$(git -C "$REMOTE_DIR" rev-parse "$cur^{tree}")"
    concurrent="$(printf 'concurrent push\n' | GIT_AUTHOR_NAME='Concurrent Test' GIT_AUTHOR_EMAIL='concurrent@example.invalid' GIT_COMMITTER_NAME='Concurrent Test' GIT_COMMITTER_EMAIL='concurrent@example.invalid' git -C "$REMOTE_DIR" commit-tree "$tree" -p "$cur")"
    git -C "$REMOTE_DIR" update-ref "refs/heads/$CONCURRENT_BRANCH" "$concurrent"
    : >"$REMOTE_DIR/.concurrent-push-done"
  fi
  out="$(printf '{"data":{"createCommitOnBranch":{"commit":{"oid":"%s"}}}}' "$sha")"
else
  case "$method:$endpoint" in
    GET:repos/*/git/refs/heads/*)
      ref="${endpoint#*git/refs/}"
      out="$(printf '{"ref":"refs/%s","object":{"sha":"%s"}}' "$ref" "$(git -C "$REMOTE_DIR" rev-parse "refs/$ref")")"
      ;;
    POST:repos/*/git/refs)
      ref="$(jq -r .ref <<<"$input")"
      sha="$(jq -r .sha <<<"$input")"
      git -C "$REMOTE_DIR" update-ref "$ref" "$sha"
      out='{}'
      ;;
    PATCH:repos/*/git/refs/heads/*)
      ref="${endpoint#*git/refs/}"
      if [[ "${FAIL_ON:-}" == "refs" ]]; then
        echo '{"message":"injected failure"}' >&2
        exit 1
      fi
      prev_sha="$(git -C "$REMOTE_DIR" rev-parse "refs/$ref")"
      git -C "$REMOTE_DIR" update-ref "refs/$ref" "$(jq -r .sha <<<"$input")"
      if [[ "${CORRUPT_AFTER_PATCH:-}" == 1 ]]; then
        git -C "$REMOTE_DIR" update-ref "refs/$ref" "$prev_sha"
      fi
      out='{}'
      ;;
    DELETE:repos/*/git/refs/heads/*)
      ref="${endpoint#*git/refs/}"
      git -C "$REMOTE_DIR" update-ref -d "$ref"
      out='{}'
      ;;
    *)
      echo "mock gh: unexpected endpoint $method $endpoint" >&2
      exit 9
      ;;
  esac
fi
if [[ -n "$jqexpr" ]]; then
  jq -r "$jqexpr" <<<"$out"
else
  printf '%s\n' "$out"
fi
MOCK
chmod +x "$BIN/gh"

# 偽の fnox（scripts/agent-gh を通す試験用）: `fnox -c <config> get NAME` に固定の値を返す。
cat >"$BIN/fnox" <<'MOCK'
#!/usr/bin/env bash
[[ "$1" == "-c" && "$3" == "get" ]] || exit 9
case "$4" in
  PELWAY_DEV_GIT_EMAIL) printf '9+pelway-dev[bot]@users.noreply.github.com\n' ;;
  *) printf 'fake-%s\n' "$4" ;;
esac
MOCK
chmod +x "$BIN/fnox"

# 本物の git でリポジトリを用意する。origin = 裸リポジトリ（ローカルパス）。
git init -q --bare "$REMOTE_DIR"
git -C "$REMOTE_DIR" symbolic-ref HEAD refs/heads/main
git init -q --bare "$OTHER_DIR"
git -C "$OTHER_DIR" symbolic-ref HEAD refs/heads/main
git init -q "$REPO"
git -C "$REPO" config user.name "pelway-dev[bot]"
git -C "$REPO" config user.email "9+pelway-dev[bot]@users.noreply.github.com"
# 環境の署名設定（commit.gpgsign 等）が混入しないよう、テスト用リポジトリでは署名を切る
git -C "$REPO" config commit.gpgsign false
git -C "$REPO" remote add origin "$REMOTE_DIR"
git -C "$REPO" remote add other "$OTHER_DIR"
echo base >"$REPO/exec.sh"
chmod +x "$REPO/exec.sh"
git -C "$REPO" add exec.sh
git -C "$REPO" commit -qm "chore: base"
git -C "$REPO" push -q origin HEAD:main

export PATH="$BIN:$PATH"
export GH_TOKEN=fake-token
export PELWAY_AGENT_PUSH_EMAIL='9+pelway-dev[bot]@users.noreply.github.com'
export REMOTE_DIR OTHER_DIR
export CALL_LOG="$ROOT/calls.log"

# run_resign <name> [<remote> <branch>]: CALL_LOG を空にして agent-gh-resign を実行。RC に終了コード。
run_resign() {
  local name="$1"
  shift
  : >"$CALL_LOG"
  rm -f "$CALL_LOG".body.*
  if [[ "$#" == 0 ]]; then
    set -- origin agent/test-branch "${RESIGN_BASE:-0000000000000000000000000000000000000000}"
  fi
  (cd "$REPO" && GH_TOKEN=fake-token bash "$SCRIPT" "$@" >"$ROOT/$name.out" 2>"$ROOT/$name.err")
  RC=$?
}

# mutation_bodies: fileChanges を含む graphql リクエスト本文だけを順に出す
mutation_bodies() {
  for f in "$CALL_LOG".body.*; do
    [[ -e "$f" ]] || continue
    jq -e '.variables.input.fileChanges' "$f" >/dev/null 2>&1 && cat "$f"
  done
}

# ブランチに 2 コミット積んで push する（署名なし）。
git -C "$REPO" switch -qc agent/test-branch; echo one >"$REPO/one.txt"; git -C "$REPO" add one.txt; git -C "$REPO" commit -qm "feat: first"
echo "# probe change" >>"$REPO/exec.sh"; echo two >"$REPO/two.txt"; git -C "$REPO" add exec.sh two.txt; git -C "$REPO" commit -qm "feat: second"
git -C "$REPO" push -qu origin HEAD
unsigned_tip="$(git -C "$REPO" rev-parse HEAD)"; first_sha="$(git -C "$REPO" rev-parse HEAD~1)"
# --- 1. push 後の署名なし 2 コミットが mutation で積み直され、ref が付け替わる ---
run_resign resign_two_commits; [[ "$RC" == 0 ]] || failures+=("resign_two_commits: exit $RC, want 0 ($(cat "$ROOT/resign_two_commits.err"))")

mutations=$(grep -c 'api graphql' "$CALL_LOG" || true); [[ "$mutations" == 2 ]] || failures+=("resign_two_commits: $mutations mutations, want 2")
signed_tip="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; [[ "$signed_tip" != "$unsigned_tip" ]] || failures+=("resign_two_commits: remote tip unchanged")
git -C "$REMOTE_DIR" cat-file -p "$signed_tip" | grep -q '^gpgsig ' || failures+=("resign_two_commits: signed tip lacks gpgsig")

# tree・message・author が元コミットと一致する
[[ "$(git -C "$REMOTE_DIR" rev-parse "$signed_tip^{tree}")" == "$(git -C "$REPO" rev-parse "$unsigned_tip^{tree}")" ]] || failures+=("resign_two_commits: tree differs")
[[ "$(git -C "$REMOTE_DIR" log -1 --format=%s "$signed_tip")" == "feat: second" ]] || failures+=("resign_two_commits: message differs")
[[ "$(git -C "$REMOTE_DIR" log -1 --format=%an "$signed_tip")" == "pelway-dev[bot]" ]] || failures+=("resign_two_commits: author differs")

# 既存の実行ファイルは内容を変えても mode が 100755 のまま（createCommitOnBranch の実測と同じ）
[[ "$(git -C "$REMOTE_DIR" ls-tree "$signed_tip" exec.sh | awk '{print $1}')" == "100755" ]] || failures+=("resign_two_commits: exec.sh mode not preserved")

# 2 個目の mutation の expectedHeadOid が 1 個目の生成 SHA（= 署名付き parent）に繋がる
second_exp="$(mutation_bodies | jq -r '.variables.input.expectedHeadOid' | sed -n 2p)"; signed_parent="$(git -C "$REMOTE_DIR" rev-parse "$signed_tip^")"
[[ "$second_exp" == "$signed_parent" && "$signed_parent" != "$first_sha" ]] || failures+=("resign_two_commits: second mutation not chained to first signed commit")

# ローカルのブランチと追跡 ref が署名付き SHA を指す
[[ "$(git -C "$REPO" rev-parse HEAD)" == "$signed_tip" ]] || failures+=("resign_two_commits: local branch not moved to signed tip"); [[ "$(git -C "$REPO" rev-parse refs/remotes/origin/agent/test-branch)" == "$signed_tip" ]] || failures+=("resign_two_commits: tracking ref not updated")
# --- 2. 先頭がすでに署名付きなら API を呼ばず終了する ---
run_resign resign_idempotent; [[ "$RC" == 0 ]] || failures+=("resign_idempotent: exit $RC, want 0")
[[ ! -s "$CALL_LOG" ]] || failures+=("resign_idempotent: api was called: $(cat "$CALL_LOG")")
# --- 3. 積み増した署名なしコミットだけを署名する（parent は直前の署名付き tip） ---
echo three >"$REPO/three.txt"; git -C "$REPO" add three.txt; git -C "$REPO" commit -qm "feat: third"
RESIGN_BASE="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; git -C "$REPO" push -q origin HEAD
run_resign resign_incremental
[[ "$RC" == 0 ]] || failures+=("resign_incremental: exit $RC, want 0")
mutations=$(grep -c 'api graphql' "$CALL_LOG" || true); [[ "$mutations" == 1 ]] || failures+=("resign_incremental: $mutations mutations, want 1")
inc_exp="$(mutation_bodies | jq -r '.variables.input.expectedHeadOid')"; [[ "$inc_exp" == "$signed_tip" ]] || failures+=("resign_incremental: expectedHeadOid should be previous signed tip")
# --- 4. 表現できないコミット（新規の実行ファイル）は署名せず警告で終わる ---
echo '#!/bin/sh' >"$REPO/newtool.sh"; chmod +x "$REPO/newtool.sh"; git -C "$REPO" add newtool.sh; git -C "$REPO" commit -qm "feat: new tool"
RESIGN_BASE="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; git -C "$REPO" push -q origin HEAD
tip_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; run_resign resign_unrepresentable
[[ "$RC" == 0 ]] || failures+=("resign_unrepresentable: exit $RC, want 0")
grep -q 'newtool.sh' "$ROOT/resign_unrepresentable.err" || failures+=("resign_unrepresentable: no warning about newtool.sh")
[[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)" == "$tip_before" ]] || failures+=("resign_unrepresentable: remote ref moved")

# 以前の表現不能コミットは対象に入れず、今回 push した通常コミットだけを署名する
echo four >"$REPO/four.txt"; git -C "$REPO" add four.txt; git -C "$REPO" commit -qm "feat: fourth"
RESIGN_BASE="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; git -C "$REPO" push -q origin HEAD
run_resign resign_current_commit_after_unrepresentable
mutations=$(grep -c 'api graphql' "$CALL_LOG" || true); [[ "$mutations" == 1 ]] || failures+=("resign_current_commit_after_unrepresentable: $mutations mutations, want 1")
# --- 4b. API で表現できないコミットを種類ごとに拒否する（#685） ---
# 直前の通常コミットは署名済みに付け替わっている。ここから作る表現不能コミットは、
# 毎回「今回 push した 1 件だけ」が対象になるよう、push のたびに直前のリモート SHA を渡す。
check_unrepresentable() {
  local name="$1" needle="$2"
  RESIGN_BASE="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"
  git -C "$REPO" push -q origin HEAD
  local tip_before; tip_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"
  run_resign "resign_unrep_$name"
  [[ "$RC" == 0 ]] || failures+=("resign_unrep_$name: exit $RC, want 0")
  local ref_writes; ref_writes=$(grep -Ec 'api -X (POST|PATCH)' "$CALL_LOG" || true)
  [[ "$ref_writes" == 0 ]] || failures+=("resign_unrep_$name: $ref_writes ref writes, want 0")
  grep -q -- "$needle" "$ROOT/resign_unrep_$name.err" || failures+=("resign_unrep_$name: no warning containing $needle")
  [[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)" == "$tip_before" ]] || failures+=("resign_unrep_$name: remote ref moved")
}
unrep_clean_base="$(git -C "$REPO" rev-parse HEAD)"

git -C "$REPO" commit --allow-empty -qm "chore: empty"
check_unrepresentable empty "空コミット"

chmod -x "$REPO/exec.sh"; git -C "$REPO" add exec.sh; git -C "$REPO" commit -qm "chore: mode change"
check_unrepresentable mode_change "mode/type"

ln -s one.txt "$REPO/link.txt"; git -C "$REPO" add link.txt; git -C "$REPO" commit -qm "chore: symlink"
check_unrepresentable symlink "120000"

submodule_sha="$(git -C "$REPO" rev-parse HEAD)"
git -C "$REPO" update-index --add --cacheinfo "160000,$submodule_sha,submod"; git -C "$REPO" commit -qm "chore: submodule"
check_unrepresentable submodule "160000"

git -C "$REPO" switch -qc agent/merge-side; echo side >"$REPO/side.txt"; git -C "$REPO" add side.txt; git -C "$REPO" commit -qm "feat: side"
git -C "$REPO" switch -q agent/test-branch; echo mainline >"$REPO/mainline.txt"; git -C "$REPO" add mainline.txt; git -C "$REPO" commit -qm "feat: mainline"
git -C "$REPO" merge -q --no-ff --no-edit agent/merge-side
check_unrepresentable merge "マージ"
# --- 5. mutation 失敗時は元ブランチを最初から動かさず非 0 で終わる ---
git -C "$REPO" reset -q --hard "$unrep_clean_base" 2>/dev/null # 表現不能なコミットを捨てる
git -C "$REPO" push -qf origin HEAD
echo five >"$REPO/five.txt"; git -C "$REPO" add five.txt; git -C "$REPO" commit -qm "feat: fifth"
RESIGN_BASE="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; git -C "$REPO" push -q origin HEAD
restore_sha="$(git -C "$REPO" rev-parse HEAD)" # push 直後の（署名なしの）先頭
FAIL_ON=graphql run_resign resign_mutation_failure; [[ "$RC" != 0 ]] || failures+=("resign_mutation_failure: exit 0, want non-zero")
# 失敗時に元ブランチへの PATCH は 1 回も走らない（一時ブランチの DELETE だけが走る）
patches=$(grep -c -- '-X PATCH' "$CALL_LOG" || true); [[ "$patches" == 0 ]] || failures+=("resign_mutation_failure: $patches PATCHes, want 0")
deletes=$(grep -c -- '-X DELETE' "$CALL_LOG" || true); [[ "$deletes" == 1 ]] || failures+=("resign_mutation_failure: $deletes DELETEs, want 1")
[[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)" == "$restore_sha" ]] || failures+=("resign_mutation_failure: original remote ref moved")
# --- 6. 失敗のあと再実行すると残りを署名して追いつく ---
run_resign resign_retry
[[ "$RC" == 0 ]] || failures+=("resign_retry: exit $RC, want 0 ($(cat "$ROOT/resign_retry.err"))")
git -C "$REMOTE_DIR" cat-file -p "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)" | grep -q '^gpgsig ' || failures+=("resign_retry: tip still unsigned")
[[ "$(git -C "$REPO" rev-parse HEAD)" == "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)" ]] || failures+=("resign_retry: local not aligned")
# --- 7. 単一引数上限（128KiB）を超える大きいファイルを含むコミットも署名できる ---
head -c 200000 /dev/zero | tr '\0' 'a' >"$REPO/big.txt"
git -C "$REPO" add big.txt; git -C "$REPO" commit -qm "feat: big file"
RESIGN_BASE="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; git -C "$REPO" push -q origin HEAD
run_resign resign_big_file; [[ "$RC" == 0 ]] || failures+=("resign_big_file: exit $RC, want 0 ($(head -c 200 "$ROOT/resign_big_file.err"))")
git -C "$REMOTE_DIR" cat-file -p "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)" | grep -q '^gpgsig ' || failures+=("resign_big_file: tip unsigned")
[[ "$(git -C "$REMOTE_DIR" show refs/heads/agent/test-branch:big.txt | wc -c)" == 200000 ]] || failures+=("resign_big_file: big.txt content differs")
# --- 8. リポジトリ外では何もせず終了コード 0 ---
(cd "$ROOT" && GH_TOKEN=fake-token bash "$SCRIPT" >/dev/null 2>&1); [[ "$?" == 0 ]] || failures+=("outside_repo: non-zero exit outside repo")
# --- 9. upstream の無いローカルブランチから HEAD:<dst> で push すると、dst の署名を付け直す（#641） ---
# scripts/agent-gh dev git push を通す。トークンと名義は偽の fnox・gh から取る。
# この試験は署名の付け替えに絞るため、verify の門（#807）は外す。門の既定の動きは agent-gh-verify-gate.test.sh で確かめる。
AGENT_GH="$(dirname "$SCRIPT")/agent-gh"
git -C "$REPO" switch -qc agent/x-r8 origin/main; git -C "$REPO" branch -q --unset-upstream 2>/dev/null || true
echo r8 >"$REPO/r8.txt"; git -C "$REPO" add r8.txt; git -C "$REPO" commit -qm "feat: r8"
 : >"$CALL_LOG"; (cd "$REPO" && PELWAY_AGENT_FNOX_CONFIG="$ROOT/fnox.toml" PELWAY_AGENT_SKIP_VERIFY_GATE=1 bash "$AGENT_GH" dev git push -q origin HEAD:agent/x  >"$ROOT/push_head_dst.out" 2>"$ROOT/push_head_dst.err"); RC=$?
[[ "$RC" == 0 ]] || failures+=("push_head_dst: exit $RC, want 0 ($(cat "$ROOT/push_head_dst.err"))")
x_tip="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/x)"; git -C "$REMOTE_DIR" cat-file -p "$x_tip" | grep -q '^gpgsig ' || failures+=("push_head_dst: origin agent/x tip unsigned")
[[ "$(git -C "$REPO" rev-parse refs/heads/agent/x-r8)" == "$x_tip" ]] || failures+=("push_head_dst: local agent/x-r8 not moved to signed tip")
[[ "$(git -C "$REPO" rev-parse refs/remotes/origin/agent/x)" == "$x_tip" ]] || failures+=("push_head_dst: refs/remotes/origin/agent/x not moved to signed tip")
# --- 9b. refspec を省いた push でも upstream の更新前 SHA を渡して署名する（#685 round 2） ---
git -C "$REPO" switch -qc agent/upstream-fallback origin/main; echo fallback-base >"$REPO/fallback-base.txt"; git -C "$REPO" add fallback-base.txt; git -C "$REPO" commit -qm "feat: fallback base"; git -C "$REPO" push -qu origin HEAD; git -C "$REPO" branch -q --set-upstream-to=origin/agent/upstream-fallback
echo fallback-new >"$REPO/fallback-new.txt"; git -C "$REPO" add fallback-new.txt; git -C "$REPO" commit -qm "feat: fallback new"; : >"$CALL_LOG"; (cd "$REPO" && PELWAY_AGENT_FNOX_CONFIG="$ROOT/fnox.toml" PELWAY_AGENT_SKIP_VERIFY_GATE=1 bash "$AGENT_GH" dev git push  >"$ROOT/push_upstream_fallback.out" 2>"$ROOT/push_upstream_fallback.err"); RC=$?
[[ "$RC" == 0 ]] || failures+=("push_upstream_fallback: exit $RC, want 0 ($(cat "$ROOT/push_upstream_fallback.err"))"); fallback_tip="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/upstream-fallback)"; git -C "$REMOTE_DIR" cat-file -p "$fallback_tip" | grep -q '^gpgsig ' || failures+=("push_upstream_fallback: remote tip unsigned"); [[ "$(git -C "$REPO" rev-parse HEAD)" == "$fallback_tip" ]] || failures+=("push_upstream_fallback: local branch not moved to signed tip")
mutations=$(grep -c 'api graphql' "$CALL_LOG" || true); [[ "$mutations" == 1 ]] || failures+=("push_upstream_fallback: $mutations mutations, want 1")
# --- 9c. remote だけを指定した push でも upstream の更新前 SHA を渡して署名する（#685 round 4） ---
git -C "$REPO" switch -qc agent/push-origin-only origin/main; echo origin-base >"$REPO/origin-base.txt"; git -C "$REPO" add origin-base.txt; git -C "$REPO" commit -qm "feat: origin base"; git -C "$REPO" push -qu origin HEAD; git -C "$REPO" branch -q --set-upstream-to=origin/agent/push-origin-only
echo origin-new >"$REPO/origin-new.txt"; git -C "$REPO" add origin-new.txt; git -C "$REPO" commit -qm "feat: origin new"; : >"$CALL_LOG"; (cd "$REPO" && PELWAY_AGENT_FNOX_CONFIG="$ROOT/fnox.toml" PELWAY_AGENT_SKIP_VERIFY_GATE=1 bash "$AGENT_GH" dev git push origin  >"$ROOT/push_origin_only.out" 2>"$ROOT/push_origin_only.err"); RC=$?
[[ "$RC" == 0 ]] || failures+=("push_origin_only: exit $RC, want 0 ($(cat "$ROOT/push_origin_only.err"))"); origin_tip="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/push-origin-only)"; git -C "$REMOTE_DIR" cat-file -p "$origin_tip" | grep -q '^gpgsig ' || failures+=("push_origin_only: remote tip unsigned"); mutations=$(grep -c 'api graphql' "$CALL_LOG" || true); [[ "$mutations" == 1 ]] || failures+=("push_origin_only: $mutations mutations, want 1")
# --- 9e. 明示・省略の両経路で、pre-push の送信 SHA を第 4 引数に渡す ---
SPY_SCRIPTS="$ROOT/scripts-spy"; cp -a "$(dirname "$AGENT_GH")" "$SPY_SCRIPTS"
SPY_LOG="$ROOT/resign-args.log"; export SPY_LOG
cat >"$SPY_SCRIPTS/agent-gh-resign" <<'SPY'
#!/usr/bin/env bash
printf '%s ' "$@" >>"$SPY_LOG"; printf '\n' >>"$SPY_LOG"
SPY
run_spy_push() { local name="$1"; shift; : >"$SPY_LOG"; (cd "$REPO" && PELWAY_AGENT_FNOX_CONFIG="$ROOT/fnox.toml" PELWAY_AGENT_SKIP_VERIFY_GATE=1 bash "$SPY_SCRIPTS/agent-gh" dev git push "$@" >"$ROOT/$name.out" 2>"$ROOT/$name.err"); RC=$?; }
spy_args_ok() { local name="$1" want_branch="$2" want_sent="$3" r br base sent; read -r r br base sent <"$SPY_LOG"; [[ "$r" == origin && "$br" == "$want_branch" && "$sent" == "$want_sent" ]] || failures+=("$name: args '$r $br $base $sent', want sent $want_sent"); }

git -C "$REPO" switch -qc agent/spy-explicit origin/main; echo spy-explicit >"$REPO/spy-explicit.txt"; git -C "$REPO" add spy-explicit.txt; git -C "$REPO" commit -qm "feat: spy explicit"; explicit_sent="$(git -C "$REPO" rev-parse HEAD)"; run_spy_push spy_explicit -q origin "HEAD:agent/spy-explicit"; [[ "$RC" == 0 ]] || failures+=("spy_explicit: exit $RC, want 0 ($(cat "$ROOT/spy_explicit.err"))"); spy_args_ok spy_explicit agent/spy-explicit "$explicit_sent"

git -C "$REPO" switch -qc agent/spy-fallback origin/main; echo spy-fallback-base >"$REPO/spy-fallback-base.txt"; git -C "$REPO" add spy-fallback-base.txt; git -C "$REPO" commit -qm "feat: spy fallback base"; git -C "$REPO" push -qu origin HEAD; git -C "$REPO" branch -q --set-upstream-to=origin/agent/spy-fallback; echo spy-fallback-new >"$REPO/spy-fallback-new.txt"; git -C "$REPO" add spy-fallback-new.txt; git -C "$REPO" commit -qm "feat: spy fallback new"; fallback_sent="$(git -C "$REPO" rev-parse HEAD)"; run_spy_push spy_fallback -q
[[ "$RC" == 0 ]] || failures+=("spy_fallback: exit $RC, want 0 ($(cat "$ROOT/spy_fallback.err"))"); spy_args_ok spy_fallback agent/spy-fallback "$fallback_sent"
# --- 9d. fallback の実 push remote が upstream と違うときは upstream 側の API を呼ばない（#685 round 6） ---
push_mismatch_case() {
  local name="$1" branch="$2" configure="$3"
  shift 3
  git -C "$REPO" switch -qc "$branch" origin/main
  echo "$name-base" >"$REPO/$name-base.txt"; git -C "$REPO" add "$name-base.txt"; git -C "$REPO" commit -qm "feat: $name base"
  git -C "$REPO" push -qu origin HEAD
  git -C "$REPO" push -q other "HEAD:refs/heads/$branch"
  git -C "$REPO" branch -q --set-upstream-to="origin/$branch"
  # upstream 側には今回の push と関係ない署名なしコミットを置く。誤って upstream の
  # remote で resign が走れば API を呼ぶ状態にし、fail-closed では API 0 回と区別する。
  echo "$name-stray" >"$REPO/$name-stray.txt"; git -C "$REPO" add "$name-stray.txt"; git -C "$REPO" commit -qm "feat: $name stray"
  stray_sha="$(git -C "$REPO" rev-parse HEAD)"
  git -C "$REPO" push -q --no-verify origin "$stray_sha:refs/heads/$branch"
  git -C "$REPO" update-ref "refs/remotes/origin/$branch" "$stray_sha"
  git -C "$REPO" reset -q --hard HEAD^
  echo "$name-new" >"$REPO/$name-new.txt"; git -C "$REPO" add "$name-new.txt"; git -C "$REPO" commit -qm "feat: $name new"
  case "$configure" in
    pushremote) git -C "$REPO" config "branch.$branch.pushRemote" other ;;
    pushdefault) git -C "$REPO" config remote.pushDefault other ;;
  esac
  local origin_before other_before
  origin_before="$(git -C "$REMOTE_DIR" rev-parse "refs/heads/$branch")"
  other_before="$(git -C "$OTHER_DIR" rev-parse "refs/heads/$branch")"
  : >"$CALL_LOG"
  (cd "$REPO" && PELWAY_AGENT_FNOX_CONFIG="$ROOT/fnox.toml" PELWAY_AGENT_SKIP_VERIFY_GATE=1 bash "$AGENT_GH" dev git push "$@"  >"$ROOT/$name.out" 2>"$ROOT/$name.err")
  RC=$?
  [[ "$RC" == 0 ]] || failures+=("$name: exit $RC, want 0 ($(cat "$ROOT/$name.err"))")
  local api_calls
  api_calls=$(grep -c '^ARGS=api ' "$CALL_LOG" || true)
  [[ "$api_calls" == 0 ]] || failures+=("$name: $api_calls api calls, want 0")
  [[ "$(git -C "$REMOTE_DIR" rev-parse "refs/heads/$branch")" == "$origin_before" ]] || failures+=("$name: upstream origin ref moved")
  [[ "$(git -C "$OTHER_DIR" rev-parse "refs/heads/$branch")" != "$other_before" ]] || failures+=("$name: other remote did not receive the push")
  git -C "$REPO" switch -q --detach origin/main
  git -C "$REPO" branch -qD "$branch" 2>/dev/null || true
}
push_mismatch_case pushreal_branch_pushremote_mismatch agent/pushremote-mismatch pushremote
push_mismatch_case pushreal_pushdefault_mismatch agent/pushdefault-mismatch pushdefault
push_mismatch_case pushreal_repo_only_mismatch agent/repo-only-mismatch none --repo other
push_mismatch_case pushreal_positional_beats_repo agent/positional-beats-repo none --repo origin other
push_mismatch_case pushreal_url_single agent/url-single none "$OTHER_DIR"
# --- 10. 決めた追跡 ref が無いときは、署名なしのまま残ったことを警告して終了コード 0 ---
run_resign resign_no_tracking origin agent/nope; [[ "$RC" == 0 ]] || failures+=("resign_no_tracking: exit $RC, want 0"); err="$(cat "$ROOT/resign_no_tracking.err")"; [[ "$err" == agent-gh-resign:* ]] || failures+=("resign_no_tracking: stderr does not start with agent-gh-resign: ('$err')")
[[ "$err" == *origin* && "$err" == *agent/nope* ]] || failures+=("resign_no_tracking: stderr lacks remote/branch ('$err')"); [[ "$err" == *署名なし* ]] || failures+=("resign_no_tracking: stderr does not say the commits stay unsigned ('$err')"); [[ ! -s "$CALL_LOG" ]] || failures+=("resign_no_tracking: api was called")
# --- 11. push 先が登録済みのリモート名でない（URL など）とき、警告にその値を出さない（#641 round 2） ---
# 資格情報付き URL が標準エラーに残ると、stderr を保存するログに資格情報が残るため。
run_resign resign_url_remote 'https://x-access-token:SECRET-VALUE-123@github.com/hatai/Pelway.git' agent/nope; [[ "$RC" == 0 ]] || failures+=("resign_url_remote: exit $RC, want 0"); err="$(cat "$ROOT/resign_url_remote.err")"; [[ "$err" == agent-gh-resign:* ]] || failures+=("resign_url_remote: stderr does not start with agent-gh-resign: ('$err')")
[[ "$err" == *agent/nope* && "$err" == *署名なし* ]] || failures+=("resign_url_remote: stderr lacks branch/unsigned ('$err')"); [[ "$err" != *SECRET-VALUE-123* && "$err" != *'x-access-token'* ]] || failures+=("resign_url_remote: credential-like value leaked ('$err')"); [[ ! -s "$CALL_LOG" ]] || failures+=("resign_url_remote: api was called")
# --- 12. workflow 変更を含むコミットは API を呼ばず署名なしのままにする（#685） ---
git -C "$REPO" switch -q agent/test-branch; mkdir -p "$REPO/.github/workflows"; printf '%s\n' 'name: x' 'on: [push]' 'jobs: {}' >"$REPO/.github/workflows/x.yml"; git -C "$REPO" add .github/workflows/x.yml
git -C "$REPO" commit -qm "ci: workflow"; workflow_base="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"; git -C "$REPO" push -q origin HEAD; run_resign resign_workflow_guard origin agent/test-branch "$workflow_base"
[[ "$RC" == 0 ]] || failures+=("resign_workflow_guard: exit $RC, want 0"); mutations=$(grep -c 'api graphql' "$CALL_LOG" || true); [[ "$mutations" == 0 ]] || failures+=("resign_workflow_guard: $mutations mutations, want 0"); ref_writes=$(grep -Ec 'api -X (POST|PATCH)' "$CALL_LOG" || true)
[[ "$ref_writes" == 0 ]] || failures+=("resign_workflow_guard: $ref_writes ref writes, want 0"); grep -q '.github/workflows/' "$ROOT/resign_workflow_guard.err" || failures+=("resign_workflow_guard: no workflow warning"); [[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)" == "$(git -C "$REPO" rev-parse HEAD)" ]] || failures+=("resign_workflow_guard: original remote tip moved")
# --- 13. 付け替え後検証の食い違いは conductor-watch のキューに残す（#685） ---
echo alert >"$REPO/alert.txt"; git -C "$REPO" add alert.txt; git -C "$REPO" commit -qm "feat: alert"
alert_base="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/test-branch)"
git -C "$REPO" push -q origin HEAD
export PELWAY_BOARD_QUEUE_DIR="$ROOT/board-queue"
printf '#!/bin/sh\nwhile read -r old new ref; do if [ "$ref" = "refs/heads/agent/test-branch" ]; then git -C "%s" update-ref "$ref" "$old"; fi; done\n' "$REMOTE_DIR" >"$REMOTE_DIR/hooks/post-receive"
chmod +x "$REMOTE_DIR/hooks/post-receive"
run_resign resign_postverify_alert origin agent/test-branch "$alert_base"
rm -f "$REMOTE_DIR/hooks/post-receive"
[[ "$RC" != 0 ]] || failures+=("resign_postverify_alert: exit 0, want non-zero")
alert_file="$(find "$ROOT/board-queue" -maxdepth 1 -name 'resign-alert-*.json' -print -quit 2>/dev/null)"
[[ -n "$alert_file" ]] || failures+=("resign_postverify_alert: no queue alert")
if [[ -n "$alert_file" ]]; then
  [[ "$(jq -r .kind "$alert_file")" == "resign-alert" ]] || failures+=("resign_postverify_alert: bad kind")
  [[ "$(jq -r .branch "$alert_file")" == "agent/test-branch" ]] || failures+=("resign_postverify_alert: bad branch")
  [[ "$(jq -r .reason "$alert_file")" == "head-mismatch" ]] || failures+=("resign_postverify_alert: bad reason")
fi
unset PELWAY_BOARD_QUEUE_DIR
# --- 13b. アラートの一時ファイルは symlink/FIFO をたどらず開かない ---
alert_guard() {
  local kind="$1" br="agent/alert-guard-$1" base qdir tmpfile victim="$ROOT/alert-victim-$1"
  git -C "$REPO" switch -qc "$br" origin/main; echo base >"$REPO/guard-base.txt"; git -C "$REPO" add guard-base.txt; git -C "$REPO" commit -qm "feat: guard base $kind"; git -C "$REPO" push -q origin HEAD
  echo guard >"$REPO/guard.txt"; git -C "$REPO" add guard.txt; git -C "$REPO" commit -qm "feat: guard $kind"; base="$(git -C "$REMOTE_DIR" rev-parse "refs/heads/$br")"; git -C "$REPO" push -q origin HEAD
  qdir="$ROOT/board-queue-guard-$kind"; mkdir -p "$qdir"; export PELWAY_BOARD_QUEUE_DIR="$qdir" PELWAY_RESIGN_ALERT_TEST_TOKEN="fixed-$kind"; echo "victim-$kind" >"$victim"
  tmpfile="$qdir/.resign-alert-fixed-$kind.json.tmp"; if [[ "$kind" == symlink ]]; then ln -s "$victim" "$tmpfile"; else mkfifo "$tmpfile"; fi
  printf '#!/bin/sh\nwhile read -r old new ref; do [ "$ref" = "refs/heads/%s" ] && git -C "%s" update-ref "$ref" "$old"; done\n' "$br" "$REMOTE_DIR" >"$REMOTE_DIR/hooks/post-receive"
  chmod +x "$REMOTE_DIR/hooks/post-receive"; : >"$CALL_LOG"
  (cd "$REPO" && GH_TOKEN=fake-token timeout 10 bash "$SCRIPT" origin "$br" "$base" >"$ROOT/alert_guard_$kind.out" 2>"$ROOT/alert_guard_$kind.err"); RC=$?
  rm -f "$REMOTE_DIR/hooks/post-receive"; unset PELWAY_BOARD_QUEUE_DIR PELWAY_RESIGN_ALERT_TEST_TOKEN
  [[ "$RC" != 0 && "$RC" != 124 ]] || failures+=("alert_guard_$kind: rc $RC, want refusal without timeout")
  [[ "$(cat "$victim")" == "victim-$kind" ]] || failures+=("alert_guard_$kind: victim overwritten")
  [[ -z "$(find "$qdir" -maxdepth 1 -name 'resign-alert-*.json' -print -quit)" ]] || failures+=("alert_guard_$kind: alert written despite preplaced $kind")
  grep -qF '通知を書けませんでした' "$ROOT/alert_guard_$kind.err" || failures+=("alert_guard_$kind: no write refusal warning")
}
alert_guard symlink
alert_guard fifo
# --- 13c. test token に区切りを越える値を置いても queue の外へ出ない ---
parent="$ROOT/alert-traversal"; qdir="$parent/q"; mkdir -p "$qdir/.resign-alert-x" "$qdir/resign-alert-x"; echo victim >"$parent/evil.json"
export PELWAY_RESIGN_ALERT_TEST_TOKEN='x/../../evil'; timeout 5 python3 -I "$(dirname "$SCRIPT")/agent-gh-write-alert.py" "$qdir" hatai/Pelway agent/test-branch head-mismatch expected actual >/dev/null 2>&1; RC=$?; unset PELWAY_RESIGN_ALERT_TEST_TOKEN
[[ "$RC" != 0 && "$RC" != 124 ]] || failures+=("alert_token_traversal: rc $RC, want refusal without timeout")
[[ "$(cat "$parent/evil.json")" == victim ]] || failures+=("alert_token_traversal: queue outside file overwritten")
[[ -z "$(find "$qdir" -maxdepth 1 -type f -print -quit)" ]] || failures+=("alert_token_traversal: queue file written")
# --- 14. 以前からリモートにあった人間の署名なしコミットは今回 push の対象に入れない（#685） ---
git -C "$REPO" switch -qc agent/human-mixed origin/main; echo human >"$REPO/human.txt"; git -C "$REPO" add human.txt; git -C "$REPO" -c user.name=hatai -c user.email=hatai@example.invalid commit -qm "fix: human commit"; human_sha="$(git -C "$REPO" rev-parse HEAD)"; git -C "$REPO" push -q origin HEAD
echo bot >"$REPO/bot.txt"; git -C "$REPO" add bot.txt; git -C "$REPO" commit -qm "fix: bot commit"
git -C "$REPO" push -q origin HEAD
run_resign resign_current_push_only origin agent/human-mixed "$human_sha"
[[ "$RC" == 0 ]] || failures+=("resign_current_push_only: exit $RC, want 0 ($(cat "$ROOT/resign_current_push_only.err"))")
mutations=$(grep -c 'api graphql' "$CALL_LOG" || true); [[ "$mutations" == 1 ]] || failures+=("resign_current_push_only: $mutations mutations, want 1")
if [[ "$mutations" -ge 1 ]]; then
  first_msg="$(mutation_bodies | jq -r '.variables.input.message.headline' | sed -n 1p)"; [[ "$first_msg" == "fix: bot commit" ]] || failures+=("resign_current_push_only: first mutation is '$first_msg', want bot commit")
fi
# --- 15. 今回 push の範囲に人間のコミットが混ざるときは ref API を呼ばない（#685） ---
git -C "$REPO" switch -qc agent/human-in-push origin/main; echo human2 >"$REPO/human2.txt"; git -C "$REPO" add human2.txt; git -C "$REPO" -c user.name=hatai -c user.email=hatai@example.invalid commit -qm "fix: human in push"
echo bot2 >"$REPO/bot2.txt"; git -C "$REPO" add bot2.txt; git -C "$REPO" commit -qm "fix: bot in push"; git -C "$REPO" push -q origin HEAD; run_resign resign_human_in_push origin agent/human-in-push 0000000000000000000000000000000000000000; [[ "$RC" == 0 ]] || failures+=("resign_human_in_push: exit $RC, want 0")
api_calls=$(grep -c '^ARGS=api ' "$CALL_LOG" || true); [[ "$api_calls" == 0 ]] || failures+=("resign_human_in_push: $api_calls api calls, want 0"); grep -q '対象 App' "$ROOT/resign_human_in_push.err" || failures+=("resign_human_in_push: no non-App warning")
# --- 16. bot 名でも author/committer の email が対象 App と違えば署名しない（#685 round 2） ---
git -C "$REPO" switch -qc agent/bot-email-mismatch origin/main; echo bad-author >"$REPO/bad-author.txt"; git -C "$REPO" add bad-author.txt
GIT_AUTHOR_NAME='pelway-dev[bot]' GIT_AUTHOR_EMAIL='bad-author@example.invalid'  GIT_COMMITTER_NAME='pelway-dev[bot]' GIT_COMMITTER_EMAIL='9+pelway-dev[bot]@users.noreply.github.com' \
  git -C "$REPO" commit -qm "fix: bad author email"
echo bad-committer >"$REPO/bad-committer.txt"; git -C "$REPO" add bad-committer.txt
GIT_AUTHOR_NAME='pelway-dev[bot]' GIT_AUTHOR_EMAIL='9+pelway-dev[bot]@users.noreply.github.com'  GIT_COMMITTER_NAME='pelway-dev[bot]' GIT_COMMITTER_EMAIL='bad-committer@example.invalid' \
  git -C "$REPO" commit -qm "fix: bad committer email"
git -C "$REPO" push -q origin HEAD; run_resign resign_bot_email_mismatch origin agent/bot-email-mismatch 0000000000000000000000000000000000000000; [[ "$RC" == 0 ]] || failures+=("resign_bot_email_mismatch: exit $RC, want 0")
api_calls=$(grep -c '^ARGS=api ' "$CALL_LOG" || true); [[ "$api_calls" == 0 ]] || failures+=("resign_bot_email_mismatch: $api_calls api calls, want 0")
grep -q 'bad-author@example.invalid' "$ROOT/resign_bot_email_mismatch.err" || failures+=("resign_bot_email_mismatch: no author email warning")
grep -q 'bad-committer@example.invalid' "$ROOT/resign_bot_email_mismatch.err" || failures+=("resign_bot_email_mismatch: no committer email warning")
# --- 17. 作り直した tree が元と違うときは元ブランチへ PATCH せず終了コード 4（#685 round 3） ---
git -C "$REPO" switch -qc agent/tree-mismatch origin/main; echo tree >"$REPO/tree.txt"; git -C "$REPO" add tree.txt; git -C "$REPO" commit -qm "feat: tree"; git -C "$REPO" push -q origin HEAD; tree_tip_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/tree-mismatch)"
CORRUPT_TREE=1 run_resign resign_tree_mismatch origin agent/tree-mismatch 0000000000000000000000000000000000000000; [[ "$RC" == 4 ]] || failures+=("resign_tree_mismatch: exit $RC, want 4"); patches=$(grep -c -- '-X PATCH' "$CALL_LOG" || true); [[ "$patches" == 0 ]] || failures+=("resign_tree_mismatch: $patches PATCHes, want 0")
deletes=$(grep -c -- '-X DELETE' "$CALL_LOG" || true); [[ "$deletes" == 1 ]] || failures+=("resign_tree_mismatch: $deletes DELETEs, want 1"); [[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/tree-mismatch)" == "$tree_tip_before" ]] || failures+=("resign_tree_mismatch: remote ref moved"); grep -q 'tree が元の先頭と一致しません' "$ROOT/resign_tree_mismatch.err" || failures+=("resign_tree_mismatch: no tree mismatch warning")
# --- 18. 署名済みと署名なしが混ざる範囲は API を呼ばない（#685 round 3） ---
git -C "$REPO" switch -qc agent/mixed-signatures origin/main; echo mixed-first >"$REPO/mixed-first.txt"; git -C "$REPO" add mixed-first.txt; git -C "$REPO" commit -qm "feat: mixed first"; git -C "$REPO" push -q origin HEAD; run_resign resign_mixed_setup origin agent/mixed-signatures 0000000000000000000000000000000000000000
[[ "$RC" == 0 ]] || failures+=("resign_mixed_setup: exit $RC, want 0 ($(cat "$ROOT/resign_mixed_setup.err"))"); echo mixed-second >"$REPO/mixed-second.txt"; git -C "$REPO" add mixed-second.txt; git -C "$REPO" commit -qm "feat: mixed second"; git -C "$REPO" push -q origin HEAD; mixed_tip_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/mixed-signatures)"
main_base="$(git -C "$REPO" rev-parse origin/main)"; run_resign resign_mixed_signatures origin agent/mixed-signatures "$main_base"; [[ "$RC" == 0 ]] || failures+=("resign_mixed_signatures: exit $RC, want 0"); api_calls=$(grep -c '^ARGS=api ' "$CALL_LOG" || true)
[[ "$api_calls" == 0 ]] || failures+=("resign_mixed_signatures: $api_calls api calls, want 0"); grep -q '署名済みと署名なしのコミットが混在' "$ROOT/resign_mixed_signatures.err" || failures+=("resign_mixed_signatures: no mixed warning"); [[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/mixed-signatures)" == "$mixed_tip_before" ]] || failures+=("resign_mixed_signatures: remote ref moved")
# --- 19. 先頭コミットが base に直結しない push では API を呼ばない（#685 round 3） ---
git -C "$REPO" switch -qc agent/nonff-base origin/main; echo nonff >"$REPO/nonff.txt"; git -C "$REPO" add nonff.txt; git -C "$REPO" commit -qm "feat: nonff original"; git -C "$REPO" push -q origin HEAD; nonff_base="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/nonff-base)"
git -C "$REPO" commit --amend -qm "feat: nonff amended"; git -C "$REPO" push -qf origin HEAD; nonff_tip_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/nonff-base)"; run_resign resign_nonff_base origin agent/nonff-base "$nonff_base"
[[ "$RC" == 0 ]] || failures+=("resign_nonff_base: exit $RC, want 0"); api_calls=$(grep -c '^ARGS=api ' "$CALL_LOG" || true); [[ "$api_calls" == 0 ]] || failures+=("resign_nonff_base: $api_calls api calls, want 0"); grep -q '直接つながっていない' "$ROOT/resign_nonff_base.err" || failures+=("resign_nonff_base: no non-fast-forward warning")
[[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/nonff-base)" == "$nonff_tip_before" ]] || failures+=("resign_nonff_base: remote ref moved")
# --- 20. refs/replace の見せ替えを無視して元の内容を再現する ---
git -C "$REPO" switch -qc agent/replace-fixture origin/main; echo original >"$REPO/replace.txt"; git -C "$REPO" add replace.txt; git -C "$REPO" commit -qm "feat: replace original"; orig_commit="$(git -C "$REPO" rev-parse HEAD)"; echo replaced >"$REPO/replace.txt"; git -C "$REPO" add replace.txt; git -C "$REPO" commit -qm "feat: replacement view"
repl_commit="$(git -C "$REPO" rev-parse HEAD)"; git -C "$REPO" replace "$orig_commit" "$repl_commit"; git -C "$REPO" update-ref refs/heads/agent/replace-fixture "$orig_commit"; git -C "$REPO" push -q origin HEAD
run_resign resign_replace_fixture origin agent/replace-fixture 0000000000000000000000000000000000000000; [[ "$RC" == 0 ]] || failures+=("resign_replace_fixture: exit $RC, want 0"); [[ "$(git -C "$REMOTE_DIR" show refs/heads/agent/replace-fixture:replace.txt 2>/dev/null)" == original ]] || failures+=("resign_replace_fixture: replaced content was signed"); git -C "$REPO" replace -d "$orig_commit" 2>/dev/null || true
git -C "$REPO" reset -q --hard
# --- 21a. 再署名開始前に追跡 ref が進んだときは、送った先頭を終点に固定して中止する ---
git -C "$REPO" switch -qc agent/track-race origin/main; echo track-race >"$REPO/track-race.txt"; git -C "$REPO" add track-race.txt; git -C "$REPO" commit -qm "feat: track race sent"; git -C "$REPO" push -qu origin HEAD; sent_sha="$(git -C "$REPO" rev-parse HEAD)"; echo track-race-2 >"$REPO/track-race-2.txt"; git -C "$REPO" add track-race-2.txt; git -C "$REPO" commit -qm "feat: track race later"; git -C "$REPO" push -q origin HEAD; git -C "$REPO" update-ref refs/remotes/origin/agent/track-race HEAD; track_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/track-race)"
run_resign resign_track_race origin agent/track-race 0000000000000000000000000000000000000000 "$sent_sha"; [[ "$RC" == 0 ]] || failures+=("resign_track_race: exit $RC, want 0"); [[ ! -s "$CALL_LOG" ]] || failures+=("resign_track_race: api was called"); [[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/track-race)" == "$track_before" ]] || failures+=("resign_track_race: remote ref moved"); grep -q '今回送ったコミットと一致しない' "$ROOT/resign_track_race.err" || failures+=("resign_track_race: no fixed-tip warning")
# --- 21b. fetch URL と push URL が別リポジトリの remote では一時 ref を作らない ---
git -C "$REPO" switch -qc agent/pushurl-mismatch origin/main; pushurl_base="$(git -C "$REPO" rev-parse HEAD)"; echo pushurl-mismatch >"$REPO/pushurl-mismatch.txt"; git -C "$REPO" add pushurl-mismatch.txt; git -C "$REPO" commit -qm "feat: pushurl mismatch"; git -C "$REPO" push -qu origin HEAD; git -C "$REPO" push -q other "HEAD:refs/heads/agent/pushurl-mismatch"; git -C "$REPO" update-ref refs/remotes/origin/agent/pushurl-mismatch HEAD; pushurl_origin_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/pushurl-mismatch)"; pushurl_other_before="$(git -C "$OTHER_DIR" rev-parse refs/heads/agent/pushurl-mismatch)"
pushurl_tmp_before="$(git -C "$REMOTE_DIR" for-each-ref --format='%(refname)' 'refs/heads/agent-gh-resign-*')"; git -C "$REPO" config remote.origin.pushurl "$OTHER_DIR"; run_resign resign_pushurl_mismatch origin agent/pushurl-mismatch "$pushurl_base"; [[ "$RC" == 0 ]] || failures+=("resign_pushurl_mismatch: exit $RC, want 0"); [[ ! -s "$CALL_LOG" ]] || failures+=("resign_pushurl_mismatch: api was called"); [[ "$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/pushurl-mismatch)" == "$pushurl_origin_before" ]] || failures+=("resign_pushurl_mismatch: origin branch moved")
[[ "$(git -C "$OTHER_DIR" rev-parse refs/heads/agent/pushurl-mismatch)" == "$pushurl_other_before" ]] || failures+=("resign_pushurl_mismatch: other branch moved"); [[ "$(git -C "$REMOTE_DIR" for-each-ref --format='%(refname)' 'refs/heads/agent-gh-resign-*')" == "$pushurl_tmp_before" ]] || failures+=("resign_pushurl_mismatch: temp ref created in origin"); [[ -z "$(git -C "$OTHER_DIR" for-each-ref --format='%(refname)' 'refs/heads/agent-gh-resign-*')" ]] || failures+=("resign_pushurl_mismatch: temp ref created in other"); grep -q 'fetch URL と push URL' "$ROOT/resign_pushurl_mismatch.err" || failures+=("resign_pushurl_mismatch: no repository mismatch warning"); git -C "$REPO" config --unset remote.origin.pushurl
# --- 21. 付け替え直前の並行 push は lease で拒否し、元ブランチを上書きしない ---
git -C "$REPO" switch -qc agent/lease-race origin/main; echo lease >"$REPO/lease.txt"; git -C "$REPO" add lease.txt; git -C "$REPO" commit -qm "feat: lease"; git -C "$REPO" push -q origin HEAD; git -C "$REPO" update-ref refs/remotes/origin/agent/lease-race HEAD
lease_before="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/lease-race)"; CORRUPT_BEFORE_MOVE=1 CONCURRENT_BRANCH=agent/lease-race run_resign resign_lease_race origin agent/lease-race 0000000000000000000000000000000000000000; [[ "$RC" != 0 ]] || failures+=("resign_lease_race: exit 0, want non-zero"); lease_after="$(git -C "$REMOTE_DIR" rev-parse refs/heads/agent/lease-race)"
[[ "$lease_after" != "$lease_before" ]] || failures+=("resign_lease_race: concurrent fixture did not move remote"); [[ "$(git -C "$REMOTE_DIR" rev-parse "$lease_after^")" == "$lease_before" ]] || failures+=("resign_lease_race: original branch was overwritten"); deletes=$(grep -c -- '-X DELETE' "$CALL_LOG" || true); [[ "$deletes" == 1 ]] || failures+=("resign_lease_race: $deletes DELETEs, want 1")
rm -f "$REMOTE_DIR/.concurrent-push-done"

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
