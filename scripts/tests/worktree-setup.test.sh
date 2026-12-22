#!/usr/bin/env bash
# scripts/worktree-setup のテスト。worktree 作成時に本体の checkout から
# agent-team.policy.toml（基点が古くて無いときの補填）と agent-team.toml（追跡しない
# マシン設定の持ち越し）を写すことを、一時の git リポジトリで確かめる。併せて、T3 の
# runOnWorktreeCreate（t3.json）・.worktreeinclude・gitignore・hk のコミット防止・
# テンプレートの検証可能性を確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
has() { grep -qF -- "$2" "$1"; }
run_setup() { bash "$REPO/scripts/worktree-setup" "$@" >"$ROOT/out" 2>"$ROOT/err"; }

# 一時の git リポジトリ: 初回コミットには agent-team.policy.toml を置かず、2 回目で追加する
git -C "$ROOT" init -q main
git -C "$ROOT/main" config user.name test
git -C "$ROOT/main" config user.email test@example.invalid
cd "$ROOT/main" || exit 1
git commit -qm init --allow-empty && old="$(git rev-parse HEAD)"
echo '[agents.x]' > agent-team.policy.toml
echo 'use = []' > unrelated.txt
git add agent-team.policy.toml unrelated.txt && git commit -qm add-policy
echo '[agents.x]' > agent-team.toml
echo 'token=sekret' > fnox.local.toml
git worktree add -q "$ROOT/wt" "$old" --detach

# 1. 古い版からの worktree に agent-team.policy.toml と agent-team.toml が写され、内容が一致する
run_setup --from "$ROOT/main" --dest "$ROOT/wt"; rc=$?
check "1: setup exits 0" [ "$rc" -eq 0 ]
check "1: copies agent-team.policy.toml" [ -f "$ROOT/wt/agent-team.policy.toml" ]
check "1: copied policy content is identical" cmp -s "$ROOT/main/agent-team.policy.toml" "$ROOT/wt/agent-team.policy.toml"
check "1: copies agent-team.toml" [ -f "$ROOT/wt/agent-team.toml" ]
check "1: config content is identical" cmp -s "$ROOT/main/agent-team.toml" "$ROOT/wt/agent-team.toml"
check "1: does not copy unrelated tracked files" [ ! -e "$ROOT/wt/unrelated.txt" ]
check "1: does not copy other local files" [ ! -e "$ROOT/wt/fnox.local.toml" ]
check "1: stderr has no secret value" bash -c '! grep -q sekret "$1/err" && ! grep -q sekret "$1/out"' _ "$ROOT"

# 2. 既にあるものは上書きしない
echo 'mine' > "$ROOT/wt/agent-team.policy.toml"
echo 'myconfig' > "$ROOT/wt/agent-team.toml"
run_setup --from "$ROOT/main" --dest "$ROOT/wt"; rc=$?
check "2: exits 0 with files present" [ "$rc" -eq 0 ]
check "2: existing policy is untouched" [ "$(cat "$ROOT/wt/agent-team.policy.toml")" = "mine" ]
check "2: existing config is untouched" [ "$(cat "$ROOT/wt/agent-team.toml")" = "myconfig" ]

# 3. 本体に agent-team.toml が無ければ成功のまま何も写さない
git worktree add -q "$ROOT/wt2" "$old" --detach
mv "$ROOT/main/agent-team.toml" "$ROOT/main/cfg.bak"
run_setup --from "$ROOT/main" --dest "$ROOT/wt2"; rc=$?
check "3: missing config still succeeds" [ "$rc" -eq 0 ]
check "3: policy still copied" [ -f "$ROOT/wt2/agent-team.policy.toml" ]
check "3: no config file appears" [ ! -e "$ROOT/wt2/agent-team.toml" ]
mv "$ROOT/main/cfg.bak" "$ROOT/main/agent-team.toml"

# 4. 本体にも agent-team.policy.toml が無いときは非 0 で、理由が出て worktree に何も置かない
git worktree add -q "$ROOT/wt3" "$old" --detach
mv "$ROOT/main/agent-team.policy.toml" "$ROOT/main/policy.bak"
run_setup --from "$ROOT/main" --dest "$ROOT/wt3"; rc=$?
check "4: missing main policy fails" [ "$rc" -ne 0 ]
check "4: names the missing policy" has "$ROOT/err" "agent-team.policy.toml"
check "4: nothing written" bash -c 'test -z "$(ls -A "$1" | grep -v "^\.git$")"' _ "$ROOT/wt3"
mv "$ROOT/main/policy.bak" "$ROOT/main/agent-team.policy.toml"

# 5. 本体側が symlink・ディレクトリのときは写さない（policy は失敗、config はスキップ）
git worktree add -q "$ROOT/wt4" "$old" --detach
mv "$ROOT/main/agent-team.policy.toml" "$ROOT/main/policy.bak"
ln -s /etc/hostname "$ROOT/main/agent-team.policy.toml"
run_setup --from "$ROOT/main" --dest "$ROOT/wt4"; rc=$?
check "5a: symlink main policy fails" [ "$rc" -ne 0 ]
check "5a: reason on stderr" has "$ROOT/err" "agent-team.policy.toml"
check "5a: symlink not copied" [ ! -e "$ROOT/wt4/agent-team.policy.toml" ]
rm "$ROOT/main/agent-team.policy.toml"; mkdir "$ROOT/main/agent-team.policy.toml"
run_setup --from "$ROOT/main" --dest "$ROOT/wt4"; rc=$?
check "5b: directory main policy fails" [ "$rc" -ne 0 ]
check "5b: directory not copied" [ ! -e "$ROOT/wt4/agent-team.policy.toml" ]
rmdir "$ROOT/main/agent-team.policy.toml"; mv "$ROOT/main/policy.bak" "$ROOT/main/agent-team.policy.toml"

git worktree add -q "$ROOT/wt5" "$old" --detach
mv "$ROOT/main/agent-team.toml" "$ROOT/main/cfg.bak"
ln -s /etc/hostname "$ROOT/main/agent-team.toml"
run_setup --from "$ROOT/main" --dest "$ROOT/wt5"; rc=$?
check "5c: symlink config is skipped, not fatal" [ "$rc" -eq 0 ]
check "5c: required policy still copied" [ -f "$ROOT/wt5/agent-team.policy.toml" ]
check "5c: symlink config not copied" [ ! -e "$ROOT/wt5/agent-team.toml" ]
rm "$ROOT/main/agent-team.toml"; mv "$ROOT/main/cfg.bak" "$ROOT/main/agent-team.toml"

# 5c. 本体に通常ファイルの agent-team.toml があるのに worktree 側へ配置できないときは非 0
git worktree add -q "$ROOT/wt5c" "$old" --detach
cp "$ROOT/main/agent-team.policy.toml" "$ROOT/wt5c/"
chmod a-w "$ROOT/wt5c"
run_setup --from "$ROOT/main" --dest "$ROOT/wt5c"; rc=$?
chmod u+w "$ROOT/wt5c"
check "5c: config write failure: exits non-zero" [ "$rc" -ne 0 ]
check "5c: config write failure: names agent-team.toml" has "$ROOT/err" "agent-team.toml"
check "5c: no partial config left" [ ! -e "$ROOT/wt5c/agent-team.toml" ]
check "5c: no leftover temp" bash -c '! ls "$1"/agent-team.toml.worktree-setup.*.tmp >/dev/null 2>&1' _ "$ROOT/wt5c"

# 5d. 公開が失敗したあとも一時物は残らない（O_TMPFILE）
git worktree add -q "$ROOT/wt5d" "$old" --detach
echo 'already' > "$ROOT/wt5d/agent-team.toml"
exec {wt5dfd}<"$ROOT/wt5d" {main5dfd}<"$ROOT/main"
python3 -I "$REPO/scripts/worktree-setup-copy" \
  "$wt5dfd" "$main5dfd" agent-team.toml 2>/dev/null; rc=$?
exec {wt5dfd}<&- {main5dfd}<&-
check "5d: publish failure exits 8" [ "$rc" -eq 8 ]
check "5d: no leftover temp on publish failure" bash -c '! ls "$1"/agent-team.toml.worktree-setup.*.tmp >/dev/null 2>&1' _ "$ROOT/wt5d"
check "5d: existing file untouched" [ "$(cat "$ROOT/wt5d/agent-team.toml")" = "already" ]

# 6. --dest / --from の環境変数既定値
git worktree add -q "$ROOT/wt6" "$old" --detach
( cd "$ROOT/wt6" && T3CODE_PROJECT_ROOT="$ROOT/main" T3CODE_WORKTREE_PATH="$ROOT/wt6" run_setup ); rc=$?
check "6: env defaults work" [ "$rc" -eq 0 ]
check "6: file copied via env defaults" [ -f "$ROOT/wt6/agent-team.policy.toml" ]

# 6b. PATH の python3 が使えない環境でも動く
git worktree add -q "$ROOT/wt6b" "$old" --detach
mkdir -p "$ROOT/bin" "$ROOT/no-home"
cat > "$ROOT/bin/python3" <<'EOF'
#!/usr/bin/env bash
exit 42
EOF
chmod +x "$ROOT/bin/python3"
( PATH="$ROOT/bin:$PATH" HOME="$ROOT/no-home" run_setup --from "$ROOT/main" --dest "$ROOT/wt6b" ); rc=$?
check "6b: setup does not use PATH python3" [ "$rc" -eq 0 ]
check "6b: file copied without PATH python3" [ -f "$ROOT/wt6b/agent-team.policy.toml" ]

# 7. worktree の外側には書かない
run_setup --from "$ROOT/main" --dest "$ROOT/no-such-dir"; rc=$?
check "7: missing dest fails" [ "$rc" -ne 0 ]
hash_before="$(cd "$ROOT/main" && find . -type f ! -path './.git/*' | sort | xargs sha256sum | sha256sum)"
git worktree add -q "$ROOT/wt7" "$old" --detach
run_setup --from "$ROOT/main" --dest "$ROOT/wt7"
hash_after="$(cd "$ROOT/main" && find . -type f ! -path './.git/*' | sort | xargs sha256sum | sha256sum)"
check "7: main checkout is never modified" [ "$hash_before" = "$hash_after" ]

# 7b. --dest は --from と同じ repo の worktree の最上位でなければならない
mkdir -p "$ROOT/outside"
run_setup --from "$ROOT/main" --dest "$ROOT/outside"; rc=$?
check "7b: non-repo dest is refused" [ "$rc" -ne 0 ]
check "7b: nothing written outside" bash -c '[ ! -e "$1/outside/agent-team.policy.toml" ] && [ ! -e "$1/outside/agent-team.toml" ]' _ "$ROOT"
mkdir -p "$ROOT/wt/sub"
run_setup --from "$ROOT/main" --dest "$ROOT/wt/sub"; rc=$?
check "7b: worktree subdir dest is refused" [ "$rc" -ne 0 ]
check "7b: nothing written to subdir" [ ! -e "$ROOT/wt/sub/agent-team.policy.toml" ]
git -C "$ROOT" init -q other
git -C "$ROOT/other" config user.name test && git -C "$ROOT/other" config user.email test@example.invalid
git -C "$ROOT/other" commit -qm init --allow-empty
run_setup --from "$ROOT/main" --dest "$ROOT/other"; rc=$?
check "7b: different repo's checkout is refused" [ "$rc" -ne 0 ]
check "7b: nothing written to other repo" [ ! -e "$ROOT/other/agent-team.policy.toml" ]

# 7c. 逆向き拒否
run_setup --from "$ROOT/wt" --dest "$ROOT/wt2"; rc=$?
check "7c: linked worktree as --from is refused" [ "$rc" -ne 0 ]

# 7d. 未登録ディレクトリ拒否
git -C "$ROOT/main" worktree add -q "$ROOT/real-wt7d" "$old" --detach
mkdir -p "$ROOT/ghost-wt"
cp "$ROOT/real-wt7d/.git" "$ROOT/ghost-wt/.git"
run_setup --from "$ROOT/main" --dest "$ROOT/ghost-wt"; rc=$?
check "7d: unregistered dir with valid metadata: exits non-zero" [ "$rc" -ne 0 ]
check "7d: no copy into unregistered dir" [ ! -f "$ROOT/ghost-wt/agent-team.policy.toml" ]
git -C "$ROOT/main" worktree remove --force "$ROOT/real-wt7d"
run_setup --from "$ROOT/main" --dest "$ROOT/main"; rc=$?
check "7c: main checkout as --dest is refused" [ "$rc" -ne 0 ]
check "7c: main checkout was not written" bash -c '[ "$(cat "$1/main/agent-team.toml")" = "[agents.x]" ]' _ "$ROOT"

# 8. t3.json の確認
python3 -I - "$REPO/t3.json" <<'PY' >"$ROOT/t3-check" 2>&1 || echo FAIL >"$ROOT/t3-check"
import json, sys
d = json.load(open(sys.argv[1]))
acts = [a for a in d.get("scripts", []) if a.get("runOnWorktreeCreate")]
assert len(acts) == 1, f"runOnWorktreeCreate scripts: {len(acts)}"
a = acts[0]
cmd = a.get("command", "")
assert "T3CODE_PROJECT_ROOT" in cmd, f"command is not anchored at the main checkout: {cmd}"
assert "scripts/worktree-setup" in cmd, cmd
assert a.get("async") is False, a
print("ok")
PY
check "8: t3.json has exactly one runOnWorktreeCreate script calling the main checkout's worktree-setup with async=false" \
  has "$ROOT/t3-check" "ok"
check "8: the script path exists" [ -x "$REPO/scripts/worktree-setup" ]
git worktree add -q "$ROOT/wt8" "$old" --detach
mkdir -p "$ROOT/main/scripts" && cp "$REPO/scripts/worktree-setup" "$REPO/scripts/worktree-setup-copy" "$ROOT/main/scripts/"
cmd="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["scripts"][0]["command"])' "$REPO/t3.json")"
( cd "$ROOT/wt8" && T3CODE_PROJECT_ROOT="$ROOT/main" T3CODE_WORKTREE_PATH="$ROOT/wt8" bash -c "$cmd" ) >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "8b: the stored command runs the setup (cwd=worktree)" [ "$rc" -eq 0 ]
check "8b: file copied via the stored command" [ -f "$ROOT/wt8/agent-team.policy.toml" ]

# 9. .worktreeinclude: agent-team.toml を持ち越し、追跡ファイルの agent-team.policy.toml は書かない
check "9: .worktreeinclude lists agent-team.toml" \
  bash -c "grep -qx 'agent-team.toml' '$REPO/.worktreeinclude'"
check "9: .worktreeinclude does not list agent-team.policy.toml" \
  bash -c "! grep -qx 'agent-team.policy.toml' '$REPO/.worktreeinclude'"

# 10. agent-team.toml は gitignore 済み・未追跡で、hk の pre-commit が実際に止める
check "10: .gitignore covers agent-team.toml" \
  bash -c "grep -qx 'agent-team.toml' '$REPO/.gitignore'"
check "10: repo does not track agent-team.toml" \
  bash -c "! git -C '$REPO' ls-files --error-unmatch agent-team.toml >/dev/null 2>&1"
check "10: hk is on PATH" command -v hk
git -C "$ROOT" init -q hkrepo
git -C "$ROOT/hkrepo" config user.name test && git -C "$ROOT/hkrepo" config user.email test@example.invalid
cp "$REPO/hk.pkl" "$ROOT/hkrepo/hk.pkl"
echo x > "$ROOT/hkrepo/unrelated.txt"
git -C "$ROOT/hkrepo" add hk.pkl unrelated.txt
( CDPATH='' cd "$ROOT/hkrepo" && hk run pre-commit --step no_agent_team_toml ) >"$ROOT/hk-ok" 2>&1; rc=$?
check "10: hk pre-commit passes with no agent-team.toml staged" [ "$rc" -eq 0 ]
echo 'local' > "$ROOT/hkrepo/agent-team.toml"
git -C "$ROOT/hkrepo" add -f agent-team.toml
( CDPATH='' cd "$ROOT/hkrepo" && hk run pre-commit --step no_agent_team_toml ) >"$ROOT/hk-out" 2>&1; rc=$?
check "10: hk pre-commit blocks agent-team.toml" [ "$rc" -ne 0 ]
check "10: hk block names the rule" has "$ROOT/hk-out" "agent-team.toml"
git -C "$ROOT/hkrepo" rm -f --cached agent-team.toml >/dev/null
echo 'local' > "$ROOT/hkrepo/agent-team.local.toml"
git -C "$ROOT/hkrepo" add -f agent-team.local.toml
( CDPATH='' cd "$ROOT/hkrepo" && hk run pre-commit --step no_agent_team_toml ) >"$ROOT/hk-out2" 2>&1; rc=$?
check "10: hk pre-commit also blocks legacy agent-team.local.toml" [ "$rc" -ne 0 ]

# 11. テンプレート agent-team.toml.example が存在し、共有ポリシーと検証を通る
check "11: example file exists" [ -f "$REPO/agent-team.toml.example" ]
bash "$REPO/scripts/agent-team-config" validate "$REPO/agent-team.policy.toml" "$REPO/agent-team.toml.example" >"$ROOT/ex-out" 2>"$ROOT/ex-err"; rc=$?
check "11: example validates with shared policy" [ "$rc" -eq 0 ]

# 12. テンプレートを加工した設定も共有ポリシーと検証を通る
mkdir -p "$ROOT/ex"
cp "$REPO/agent-team.policy.toml" "$ROOT/ex/agent-team.policy.toml"
cp "$REPO/agent-team.toml.example" "$ROOT/ex/agent-team.toml"
sed -i 's/models = \["swe-2-1-medium"\]/models = ["example-model-override"]/' "$ROOT/ex/agent-team.toml"
sed -i 's/devin = 6/devin = 2/' "$ROOT/ex/agent-team.toml"
bash "$REPO/scripts/agent-team-config" validate "$ROOT/ex/agent-team.policy.toml" "$ROOT/ex/agent-team.toml" >"$ROOT/ex-out" 2>"$ROOT/ex-err"; rc=$?
check "12: example + real edits validate" [ "$rc" -eq 0 ]

# 13. 共有ポリシーとマシン設定の節が文書にある（存在確認）
check "13: agent-team.md has the policy/config section" \
  bash -c "grep -q '共有ポリシーとマシン設定' '$REPO/docs/superpowers/specs/agent-team.md' && grep -q 'agent-team.policy.toml' '$REPO/docs/superpowers/specs/agent-team.md'"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
