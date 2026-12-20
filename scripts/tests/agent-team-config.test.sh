#!/usr/bin/env bash
# agent-team.toml と scripts/agent-team-config のテスト（Issue #713）。
# リポジトリの agent-team.toml が validate を通ること、hatai の枠が `slots` で
# 読めること、登録情報のインスタンス名・モデルが運用中の名前と同じことを確かめる。
# 合成データで、上限が 1 未満・整数でない、優先順位に使える担当に無い担当、
# 実装・レビューの使える担当が 0 種、TOML として読めない、共有部分に無い担当 id の
# 各場合に検証が非 0 で止まることを確かめる。
# このテストが scripts/script-test.sh に収集される（= mise run verify で走る）ことと、
# AGENTS.md の共有層の列挙に agent-team.toml があることも確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

CFG="$REPO/scripts/agent-team-config"

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
eq() { [[ "$1" == "$2" ]]; }
has() { grep -q -- "$2" "$1"; }

# 4 担当の登録情報（有効な合成データの共有部分）
base_toml() {
  cat <<'EOF'
[agents.opencode]
instance = { implement = "example-implement-a", investigate = "example-investigate-a" }
models = ["example-model-a"]
effort = { option = "variant", raise = ["low", "default", "high", "max"] }
assign_label = ""

[agents.devin]
instance = { implement = "example-implement-b", review = "example-review-b" }
models = ["example-model-b"]
effort = { option = "thought_level", raise = ["medium", "high", "max"] }
assign_label = "agent:devin"

[agents.codex]
instance = { review = "example-review-c" }
models = ["example-model-c1", "example-model-c2", "example-model-c3"]
effort = { option = "reasoningEffort", raise = ["low", "medium", "high", "xhigh", "max"] }
assign_label = ""

[agents.claude]
instance = { review = "example-review-d" }
models = ["example-model-d1", "example-model-d2", "example-model-d3"]
effort = { option = "effort", raise = ["low", "medium", "high", "xhigh", "max"] }
assign_label = ""
EOF
}

# write_case <file> — 共有部分 + stdin の開発者の表
write_case() { base_toml > "$1"; cat >> "$1"; }

# v_run <file> — validate を走らせ、標準エラーを $ROOT/err に残す
v_run() { bash "$CFG" validate "$1" 2> "$ROOT/err" > /dev/null; }

# 試験 1: リポジトリの agent-team.toml が validate を通る。
out=""
out="$(bash "$CFG" validate 2>&1)"; rc=$?
check "1: repo agent-team.toml validates (rc=0)" eq "$rc" "0"

# 試験 2: slots hatai が opencode 3 / devin 6 の 2 行を出す。
out="$(bash "$CFG" slots hatai 2>&1)"; rc=$?
check "2: slots hatai exits 0" eq "$rc" "0"
check "2: slots hatai prints opencode 3" eq "$(printf '%s\n' "$out" | grep -cx 'opencode 3')" "1"
check "2: slots hatai prints devin 6" eq "$(printf '%s\n' "$out" | grep -cx 'devin 6')" "1"
check "2: slots hatai prints exactly 2 lines" eq "$(printf '%s\n' "$out" | grep -c .)" "2"

# 試験 3: 登録情報のインスタンス名とモデルが運用中の名前と同じ。役割ごとの
# インスタンス名の表全体と、モデルの一覧全体を各担当で比較する。
pins="$(python3 -I - "$REPO/agent-team.toml" <<'PY' 2>&1
import sys, tomllib
d = tomllib.load(open(sys.argv[1], "rb"))
a = d["agents"]
want = {
    "opencode": (
        {"implement": "opencode", "investigate": "opencode"},
        ["zai-coding-plan/glm-5.4"],
    ),
    "devin": (
        {"implement": "acpRegistry_devin", "review": "devin_review"},
        ["swe-2-1-medium"],
    ),
    "codex": (
        {"review": "codex_review"},
        ["gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"],
    ),
    "claude": (
        {"review": "claude_review"},
        ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"],
    ),
}
bad = [
    f"{n}: instance={a[n]['instance']} models={a[n]['models']}"
    for n, (inst, models) in want.items()
    if a[n]["instance"] != inst or a[n]["models"] != models
]
print("\n".join(bad) if bad else "ok")
PY
)"
check "3: instance names and models match current ops" eq "$pins" "ok"

# 試験 4: 合成データの正常系は通る。
write_case "$ROOT/ok.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 1
devin = 2
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/ok.toml"; check "4: minimal valid file passes" eq "$?" "0"

# 試験 5: 上限が 0 のとき非 0 で止まり、違反したキーを伝える。
write_case "$ROOT/zero.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 0
devin = 2
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/zero.toml"; rc=$?
check "5: limit 0 fails" eq "$rc" "1"
check "5: names the violating key" has "$ROOT/err" "developers.dev.slots.opencode"

# 試験 6: 上限が整数でない（float・文字列・真偽値）とき非 0 で止まり、キーを伝える。
write_case "$ROOT/float.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 1.5
devin = 2
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/float.toml"; rc=$?
check "6: float limit fails" eq "$rc" "1"
check "6: names the violating key" has "$ROOT/err" "developers.dev.slots.opencode"
write_case "$ROOT/str.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = "3"
devin = 2
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/str.toml"; check "6: string limit fails" eq "$?" "1"
write_case "$ROOT/bool.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = true
devin = 2
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/bool.toml"; check "6: bool limit fails" eq "$?" "1"
write_case "$ROOT/rfloat.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 1
devin = 2
[developers.dev.review_limits]
codex = 1.5
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/rfloat.toml"; rc=$?
check "6: float review limit fails" eq "$rc" "1"
check "6: names the review limit key" has "$ROOT/err" "developers.dev.review_limits.codex"

# 試験 7: 優先順位に使える担当に無い担当を書いたとき非 0。
write_case "$ROOT/badprio.toml" <<'EOF'
[developers.dev]
use = ["opencode", "codex", "claude"]
[developers.dev.slots]
opencode = 1
[developers.dev.review_limits]
codex = 1
claude = 1
[developers.dev.priority.implement]
normal = ["opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/badprio.toml"; rc=$?
check "7: priority outside use fails" eq "$rc" "1"
check "7: names the priority key" has "$ROOT/err" "devin"

# 試験 8: 実装に使える担当が 0 種、レビューに使える担当が 0 種の表は非 0。
write_case "$ROOT/noimpl.toml" <<'EOF'
[developers.dev]
use = ["codex", "claude"]
[developers.dev.slots]
[developers.dev.review_limits]
codex = 1
claude = 1
[developers.dev.priority.implement]
normal = ["codex"]
[developers.dev.priority.review]
normal = ["codex", "claude"]
EOF
v_run "$ROOT/noimpl.toml"; rc=$?
check "8: no implement-capable agent fails" eq "$rc" "1"
check "8: names the use check for implement" has "$ROOT/err" "developers.dev.use: 実装の役割を持つ担当が 1 つも無い"
write_case "$ROOT/norev.toml" <<'EOF'
[developers.dev]
use = ["opencode"]
[developers.dev.slots]
opencode = 1
[developers.dev.review_limits]
[developers.dev.priority.implement]
normal = ["opencode"]
[developers.dev.priority.review]
normal = ["opencode"]
EOF
v_run "$ROOT/norev.toml"; rc=$?
check "8: no review-capable agent fails" eq "$rc" "1"
check "8: names the use check for review" has "$ROOT/err" "developers.dev.use: レビューの役割を持つ担当が 1 つも無い"

# 試験 9: TOML として読めないファイルは非 0。
printf 'this is [ not valid toml\n' > "$ROOT/broken.toml"
v_run "$ROOT/broken.toml"; check "9: unparsable TOML fails" eq "$?" "1"

# 試験 10: 共有部分に無い担当 id が書かれたファイルは非 0。
write_case "$ROOT/unknown.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "zed"]
[developers.dev.slots]
opencode = 1
devin = 2
zed = 1
[developers.dev.review_limits]
codex = 1
devin = 1
zed = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin", "zed"]
EOF
v_run "$ROOT/unknown.toml"; rc=$?
check "10: unregistered agent id fails" eq "$rc" "1"
check "10: names the unknown id" has "$ROOT/err" "zed"

# 試験 11: このテストが scripts/script-test.sh に収集される（mise run verify で走る）。
listed="$(bash "$REPO/scripts/script-test.sh" --list "$REPO" 2>/dev/null)"
check "11: this test is collected by script-test" eq "$(printf '%s\n' "$listed" | grep -cx 'scripts/tests/agent-team-config.test.sh')" "1"

# 試験 12: AGENTS.md の「Agent workflow」の共有層の列挙に agent-team.toml がある。
enum="$(grep -n 'Shared rules and skills live only where every tool reads them' "$REPO/AGENTS.md" | head -1)"
check "12: AGENTS.md shared-layer enumeration exists" eq "$([ -n "$enum" ] && echo yes)" "yes"
check "12: enumeration names agent-team.toml" eq "$(printf '%s\n' "$enum" | grep -c 'agent-team\.toml')" "1"

# 試験 13: slots で表に無い login は非 0。
bash "$CFG" slots nobody "$ROOT/ok.toml" > /dev/null 2>&1
check "13: slots for unknown login fails" eq "$?" "1"

# 試験 14: 使える実装担当に枠の上限が無い（無制限になる）表は非 0。
write_case "$ROOT/nolimit.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 1
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
v_run "$ROOT/nolimit.toml"; rc=$?
check "14: implement-capable agent without a limit fails" eq "$rc" "1"
check "14: names the missing limit" has "$ROOT/err" "devin"

# 試験 15: slots はファイル全体の検証を通してから出す。未登録の担当・枠の欠落・
# 途中の上限値の誤りでは、非 0 で標準出力は空。
s_run() { bash "$CFG" slots dev "$1" 2> "$ROOT/err" > "$ROOT/out"; }
s_run "$ROOT/unknown.toml"; rc=$?
check "15: slots with unregistered agent fails" eq "$rc" "1"
check "15: slots prints nothing on unregistered agent" eq "$(grep -c . "$ROOT/out")" "0"
s_run "$ROOT/nolimit.toml"; rc=$?
check "15: slots with missing limit fails" eq "$rc" "1"
check "15: slots prints nothing on missing limit" eq "$(grep -c . "$ROOT/out")" "0"
write_case "$ROOT/midbad.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 1
devin = 0
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
EOF
s_run "$ROOT/midbad.toml"; rc=$?
check "15: slots with mid-list bad limit fails" eq "$rc" "1"
check "15: slots prints nothing on mid-list bad limit" eq "$(grep -c . "$ROOT/out")" "0"

# ── agent-team.local.toml の重ね合わせ（Issue #804）────────────────
# 重ねた結果の検証は共有の toml と同じ規則に掛ける。上書きできる項目だけが
# 重なり、上書きできない項目はキー名つきの警告（値は出さない）を出して無視される。
dev_case() {  # 共通の開発者の表（use 4 種・上限・優先順位を持つ有効な形）
  cat <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 1
devin = 4
[developers.dev.review_limits]
codex = 1
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
high_risk = ["codex"]
EOF
}

# 16: local が無いときは slots の出力が今までと同じ（上書きの前の値）
write_case "$ROOT/l16.toml" < <(dev_case)
s_run "$ROOT/l16.toml"; rc=$?
check "16: no local: slots exits 0" eq "$rc" "0"
check "16: no local: devin 4" eq "$(grep -cx 'devin 4' "$ROOT/out")" "1"

# 17: 上限・優先順位・モデルが local で重なり、slots・effective に出る
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[agents.devin]
models = ["example-model-override"]
[agents.devin.effort]
raise = ["high"]

[developers.dev.slots]
devin = 9

[developers.dev.priority.implement]
normal = ["opencode", "devin"]
EOF
# local は <file> と同じディレクトリから読む（共有側も $ROOT に同じ名前で置く）
cp "$ROOT/l16.toml" "$ROOT/agent-team.toml"
s_run "$ROOT/agent-team.toml"; rc=$?
check "17: slots exits 0 with local" eq "$rc" "0"
check "17: slots reflects overridden limit" eq "$(grep -cx 'devin 9' "$ROOT/out")" "1"
bash "$CFG" effective dev "$ROOT/agent-team.toml" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "17: effective exits 0" eq "$rc" "0"
check "17: effective shows replaced priority" \
  python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['developers']['dev']['priority']['implement']['normal'] == ['opencode','devin']" "$ROOT/out"
check "17: effective shows narrowed models" \
  python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['agents']['devin']['models'] == ['example-model-override'] and d['agents']['devin']['effort']['raise'] == ['high']" "$ROOT/out"
check "17: effective shows only the caller developer" bash -c "grep -q '\"dev\"' '$ROOT/out'"
check "17: effective omits other developers tables" \
  python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); assert list(d['developers']) == ['dev']" "$ROOT/out"
rm "$ROOT/agent-team.local.toml"

# 18: use から担当を外すと、外した担当への参照（上限・優先順位の並び）が重ねた結果から
# 落ち、項目の警告（キー名つき）が出る。並びが空になるときは local が並びを置き換えて
# 埋める必要がある（埋めなければ重ねた結果の検証で止まる）
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "claude"]

[developers.dev.priority.review]
high_risk = ["claude"]
EOF
s_run "$ROOT/agent-team.toml"; rc=$?
check "18: slots exits 0 after dropping codex" eq "$rc" "0"
check "18: warns about dropped review_limits entry" has "$ROOT/err" "developers.dev.review_limits.codex"
check "18: warns about dropped priority entries" has "$ROOT/err" "developers.dev.priority.review"
check "18: warns codex became unusable" bash -c "grep -F 'developers.dev.use' '$ROOT/err' | grep -q codex"
check "18: warnings name keys not the value list" bash -c "! grep -q 'opencode.*devin.*codex.*claude' '$ROOT/err'"
bash "$CFG" effective dev "$ROOT/agent-team.toml" >"$ROOT/out" 2>/dev/null; rc=$?
check "18: effective exits 0" eq "$rc" "0"
check "18: effective replaces use" \
  python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['developers']['dev']['use'] == ['opencode','devin','claude'], d['developers']['dev']['use']" "$ROOT/out"
rm "$ROOT/agent-team.local.toml"

# 19: 上書きできない項目は警告を出して無視する（重ねた結果は共有のまま）
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[agents.devin]
assign_label = "agent:mine"
[agents.devin.effort]
option = "ULTRA_OPTION"
[agents.devin.instance]
review = "EVIL_INSTANCE"
[agents.newagent]
instance = { implement = "x" }

[developers.dev.bogus]
x = 1
[developers.dev.priority.implement]
newcond = ["devin"]

[developers.other]
use = ["devin"]

[unknown_top]
y = 1
EOF
bash "$CFG" effective dev "$ROOT/agent-team.toml" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "19: forbidden keys: still exits 0" eq "$rc" "0"
for k in "agents.devin.assign_label" "agents.devin.effort.option" "agents.devin.instance.review" \
         "agents.newagent" "developers.dev.bogus" "developers.dev.priority.implement.newcond" \
         "developers.other" "unknown_top"; do
  check "19: warns about $k" has "$ROOT/err" "$k"
done
check "19: warnings never leak values" bash -c "! grep -qE 'ULTRA_OPTION|EVIL_INSTANCE|agent:mine' '$ROOT/err'"
check "19: merged result keeps shared instance.review" bash -c "grep -q example-review-b '$ROOT/out' && ! grep -q EVIL_INSTANCE '$ROOT/out'"
check "19: merged result keeps shared effort.option" has "$ROOT/out" "thought_level"
check "19: merged result keeps shared assign_label" has "$ROOT/out" "agent:devin"
rm "$ROOT/agent-team.local.toml"

# 19b: 共有の toml でその担当が担わない役割の instance は警告して無視する
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[agents.devin.instance]
investigate = "EVIL_INVESTIGATE"
EOF
bash "$CFG" effective dev "$ROOT/agent-team.toml" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "19b: non-role instance.investigate still exits 0" eq "$rc" "0"
check "19b: warns about agents.devin.instance.investigate" has "$ROOT/err" "agents.devin.instance.investigate"
check "19b: warning never leaks value" bash -c "! grep -q EVIL_INVESTIGATE '$ROOT/err'"
check "19b: merged result omits non-role instance.investigate" bash -c "! grep -q EVIL_INVESTIGATE '$ROOT/out'"
rm "$ROOT/agent-team.local.toml"

# 20: 重ねた結果が共有と同じ検証を通れないときは非 0 で止まり、slots の標準出力は空
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev.slots]
devin = 0
EOF
s_run "$ROOT/agent-team.toml"; rc=$?
check "20: merged-invalid: slots exits 1" eq "$rc" "1"
check "20: merged-invalid: prints nothing" eq "$(grep -c . "$ROOT/out")" "0"
check "20: merged-invalid: error names the key" has "$ROOT/err" "developers.dev.slots.devin"
rm "$ROOT/agent-team.local.toml"

# 21: 重ねた結果の検証エラーはキー名と理由だけで、local に書いた値を出さない
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev.priority.review]
high_risk = ["LEAKED_MARKER_ID_9f2"]
EOF
s_run "$ROOT/agent-team.toml"; rc=$?
check "21: merged-invalid exits 1" eq "$rc" "1"
check "21: error names the key" has "$ROOT/err" "developers.dev.priority.review.high_risk"
check "21: local value never leaks to stderr" bash -c "! grep -q 'LEAKED_MARKER_ID_9f2' '$ROOT/err'"
rm "$ROOT/agent-team.local.toml"

# 22: local が TOML として読めないときは非 0 で止まる（共有が有効でも採用しない）
echo '[developers.dev' > "$ROOT/agent-team.local.toml"
v_run "$ROOT/agent-team.toml"; rc=$?
check "22: unreadable local fails" eq "$rc" "1"
rm "$ROOT/agent-team.local.toml"

# 23: 共有の toml の検証は local より先に止まる（共有側の違反に local は関係ない）
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
EOF
v_run "$ROOT/unknown.toml"; rc=$?
check "23: broken shared still fails first" eq "$rc" "1"
check "23: shared errors reported on shared file" bash -c "grep -qF '$ROOT/unknown.toml' '$ROOT/err' && grep -q zed '$ROOT/err'"
rm "$ROOT/agent-team.local.toml" "$ROOT/agent-team.toml"

# 24: local が symlink のときは（先が通常ファイルでも）重ねずに警告する
write_case "$ROOT/l24.toml" < <(dev_case)
ln -s /etc/hostname "$ROOT/agent-team.local.toml"
s_run "$ROOT/l24.toml"; rc=$?
check "24: symlink local: slots exits 0" eq "$rc" "0"
check "24: symlink local: warns and does not overlay" has "$ROOT/err" "agent-team.local.toml"
check "24: symlink local: output unchanged" eq "$(grep -cx 'devin 4' "$ROOT/out")" "1"
rm "$ROOT/agent-team.local.toml"

# 25: use から外した担当の項目を local が明示したときは、黙って落とさず検証にかける
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "claude"]

[developers.dev.slots]
codex = 5

[developers.dev.priority.review]
high_risk = ["claude"]
EOF
s_run "$ROOT/l24.toml"; rc=$?
check "25: explicit out-of-use slot is validated, not dropped" eq "$rc" "1"
check "25: error names the key" has "$ROOT/err" "developers.dev.slots.codex"
rm "$ROOT/agent-team.local.toml"

# 26: use が高リスクのレビュー担当を全て外すとき、検証で止まる前に担当不足の警告が出る
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin"]
EOF
s_run "$ROOT/l24.toml"; rc=$?
check "26: emptied high_risk fails validation" eq "$rc" "1"
check "26: staffing warning precedes the failure" has "$ROOT/err" "高リスクのレビュー担当"
check "26: warning names the fix" bash -c "grep -F 'priority.review.high_risk' '$ROOT/err' | grep -qF 'use に戻す'"
check "26: warning names human reassignment" bash -c "grep -F 'priority.review.high_risk' '$ROOT/err' | grep -qF '割り当て直す'"
rm "$ROOT/agent-team.local.toml"

# 27: local の use の型が違うときは、警告を読む前に検証がキー名つきで止める
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
use = 1
EOF
s_run "$ROOT/l24.toml"; rc=$?
check "27: non-list use fails validation" eq "$rc" "1"
check "27: no traceback" bash -c "! grep -q Traceback '$ROOT/err'"
check "27: error names developers.dev.use" has "$ROOT/err" "developers.dev.use"
rm "$ROOT/agent-team.local.toml"

# 28: local の priority の型が違うときも同じく検証がキー名つきで止める
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
priority = 1
EOF
s_run "$ROOT/l24.toml"; rc=$?
check "28: non-table priority fails validation" eq "$rc" "1"
check "28: no traceback" bash -c "! grep -q Traceback '$ROOT/err'"
check "28: error names developers.dev.priority" has "$ROOT/err" "developers.dev.priority"
rm "$ROOT/agent-team.local.toml" "$ROOT/l24.toml"

# 29: effective に別々の shared と local を渡せる（main の承認済みの版を土台に
# 本体の checkout の local を重ねる読み方）
write_case "$ROOT/shared29.toml" < <(dev_case)
# 共有と同じディレクトリに local を置き、明示した <local-file> だけが読まれることを確かめる
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev.slots]
devin = 9
EOF
cat > "$ROOT/some-dir.local.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]

[developers.dev.slots]
devin = 2
EOF
bash "$CFG" effective dev "$ROOT/shared29.toml" "$ROOT/some-dir.local.toml" > "$ROOT/out" 2>"$ROOT/err"; rc=$?
check "29: effective with explicit local exits 0" eq "$rc" "0"
check "29: local applied from the explicit path" bash -c "grep -qF '\"devin\": 2' '$ROOT/out'"
check "29: sibling local not applied when <local-file> given" bash -c "! grep -qF '\"devin\": 9' '$ROOT/out'"
rm "$ROOT/some-dir.local.toml" "$ROOT/shared29.toml" "$ROOT/agent-team.local.toml"

# 29b: 明示した <local-file> が無いときも、共有と同じディレクトリの local は重ならない
write_case "$ROOT/shared29b.toml" < <(dev_case)
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev.slots]
devin = 9
EOF
bash "$CFG" effective dev "$ROOT/shared29b.toml" "$ROOT/no-such.local.toml" > "$ROOT/out" 2>"$ROOT/err"; rc=$?
check "29b: explicit missing local exits 0" eq "$rc" "0"
check "29b: sibling local not applied" bash -c "! grep -qF '\"devin\": 9' '$ROOT/out'"
rm "$ROOT/shared29b.toml" "$ROOT/agent-team.local.toml"

# 31: local が読み取り障害（権限）のときは「無い」ではなく非 0 で止まる
write_case "$ROOT/l31.toml" < <(dev_case)
echo '[developers.dev]' > "$ROOT/agent-team.local.toml"
chmod 000 "$ROOT/agent-team.local.toml"
s_run "$ROOT/l31.toml"; rc=$?
chmod 644 "$ROOT/agent-team.local.toml"
check "31: unreadable local exits non-zero" eq "$rc" "1"
check "31: no traceback" bash -c "! grep -q Traceback '$ROOT/err'"
check "31: names the local file" has "$ROOT/err" "agent-team.local.toml"
rm "$ROOT/agent-team.local.toml" "$ROOT/l31.toml"

# 32: local が不正な UTF-8 のときも非 0 で止まり、ファイル名と固定の理由だけ出る
write_case "$ROOT/l32.toml" < <(dev_case)
printf '\xff\xfe[developers.dev]\n' > "$ROOT/agent-team.local.toml"
s_run "$ROOT/l32.toml"; rc=$?
check "32: invalid utf-8 local exits non-zero" eq "$rc" "1"
check "32: no traceback" bash -c "! grep -q Traceback '$ROOT/err'"
check "32: names the local file" has "$ROOT/err" "agent-team.local.toml"
rm "$ROOT/agent-team.local.toml" "$ROOT/l32.toml"

# 30: local が FIFO（ブロックする特殊ファイル）でも open が待たずに重ねない
write_case "$ROOT/l30.toml" < <(dev_case)
mkfifo "$ROOT/agent-team.local.toml"
timeout 10 bash "$CFG" slots dev "$ROOT/l30.toml" > "$ROOT/out" 2>"$ROOT/err"; rc=$?
check "30: fifo local does not hang" eq "$rc" "0"
check "30: fifo local warns" has "$ROOT/err" "通常ファイルでない"
rm "$ROOT/agent-team.local.toml" "$ROOT/l30.toml"

# 33: local で codex を外しても（高リスクの並びを使える担当に張り替えて有効な形でも）、
# 必須の役の不足として codex が missing-required の印と警告に出る。警告は
# priority.review.high_risk と直し方（codex を use に戻す／人が割り当て直す）を名指す。
# local で high_risk を書き換えても codex の approve の関門は消えない
write_case "$ROOT/l33.toml" < <(dev_case)
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "claude"]

[developers.dev.priority.review]
normal = ["claude", "devin"]
high_risk = ["claude", "devin"]
EOF
s_run "$ROOT/l33.toml"; rc=$?
check "33: codex dropped: slots exits 0" eq "$rc" "0"
check "33: missing-required marker names codex" has "$ROOT/err" "missing-required codex"
check "33: slots stdout has missing codex line" has "$ROOT/out" "missing codex"
check "33: missing is not counted as a limit" \
  bash -c "! grep -qE '^missing [0-9]+$' '$ROOT/out' && ! grep -qE '^codex [0-9]+$' '$ROOT/out'"
check "33: warning names priority.review.high_risk" \
  bash -c "grep -F 'developers.dev.use' '$ROOT/err' | grep -qF 'priority.review.high_risk'"
check "33: warning names the fix" \
  bash -c "grep -F 'developers.dev.use' '$ROOT/err' | grep -qF 'use に戻す'"
check "33: warning names human reassignment" \
  bash -c "grep -F 'developers.dev.use' '$ROOT/err' | grep -qF '割り当て直す'"
check "33: codex approve still required despite rewritten high_risk" \
  bash -c "grep -F 'developers.dev.use' '$ROOT/err' | grep -qF 'codex の有効な approve'"
bash "$CFG" effective dev "$ROOT/l33.toml" >"$ROOT/out" 2>/dev/null
check "33: codex absent from effective reviewers" \
  python3 -I -c "import json,sys; d=json.load(open(sys.argv[1]))['developers']['dev']; assert 'codex' not in d['use'] and 'codex' not in str(d['priority']['review'])" "$ROOT/out"
check "33: effective JSON has missing codex" \
  python3 -I -c "import json,sys; assert json.load(open(sys.argv[1]))['missing'] == ['codex']" "$ROOT/out"
rm "$ROOT/agent-team.local.toml"

# 34: codex が使える（local が use を変えない）ときは印も警告も出ず低リスクは止まらない
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev.slots]
devin = 9
EOF
s_run "$ROOT/l33.toml"; rc=$?
check "34: no missing-required when codex usable" bash -c "! grep -q 'missing-required' '$ROOT/err'"
check "34: no missing line on stdout when codex usable" \
  bash -c "! grep -q '^missing ' '$ROOT/out'"
check "34: no codex warning when codex usable" bash -c "! grep -q 'codex が使えない' '$ROOT/err'"
check "34: slots still emits limits" eq "$(grep -cx 'devin 9' "$ROOT/out")" "1"
bash "$CFG" effective dev "$ROOT/l33.toml" >"$ROOT/out" 2>/dev/null
check "34: effective JSON missing is empty" \
  python3 -I -c "import json,sys; assert json.load(open(sys.argv[1]))['missing'] == []" "$ROOT/out"
rm "$ROOT/agent-team.local.toml"

# 35: local が無くても missing-required の検査は共有の doc に掛かる
write_case "$ROOT/l35.toml" <<'EOF'
[developers.dev]
use = ["opencode", "devin", "claude"]
[developers.dev.slots]
opencode = 1
devin = 4
[developers.dev.review_limits]
devin = 1
claude = 1
[developers.dev.priority.implement]
normal = ["devin", "opencode"]
[developers.dev.priority.review]
normal = ["claude", "devin"]
high_risk = ["claude", "devin"]
EOF
s_run "$ROOT/l35.toml"; rc=$?
check "35: shared without codex still exits 0" eq "$rc" "0"
check "35: shared without codex: missing-required marker" has "$ROOT/err" "missing-required codex"
check "35: shared without codex: missing on stdout" has "$ROOT/out" "missing codex"
rm "$ROOT/l35.toml" "$ROOT/l33.toml"

# 36: 警告には local のキー名がそのまま入るため、キー名を細工すると標準エラーの
# 行に目印と一致する文字列を置ける（"missing-required codex" というキー名）。
# missing は標準出力の missing の行だけから拾うので、codex が使える設定では
# 警告が slots.json の missing に写らないことを見張り側の前提として固定する
write_case "$ROOT/l36.toml" < <(dev_case)
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[developers.dev]
"missing-required codex" = 1
EOF
s_run "$ROOT/l36.toml"; rc=$?
check "36: injection key: slots exits 0" eq "$rc" "0"
check "36: warning lands the crafted key on stderr" has "$ROOT/err" "missing-required codex"
check "36: crafted warning cannot reach stdout missing" \
  bash -c "! grep -q '^missing ' '$ROOT/out'"
check "36: limits still emitted" bash -c "grep -qE '^devin [0-9]+$' '$ROOT/out'"
bash "$CFG" effective dev "$ROOT/l36.toml" >"$ROOT/out" 2>/dev/null
check "36: crafted warning cannot reach effective missing" \
  python3 -I -c "import json,sys; assert json.load(open(sys.argv[1]))['missing'] == []" "$ROOT/out"
rm "$ROOT/agent-team.local.toml" "$ROOT/l36.toml"

# 37: fleet 外の参加名義は表と 2 つの一覧の形に限り、local では上書きできない
write_case "$ROOT/l37.toml" < <(dev_case)
cat >> "$ROOT/l37.toml" <<'EOF'

[external_participants]
collaborators = ["someone"]
platform_identities = ["app/example"]
EOF
v_run "$ROOT/l37.toml"; rc=$?
check "37: valid external participants pass" eq "$rc" "0"
cp "$ROOT/l37.toml" "$ROOT/l37bad.toml"
sed -i 's/collaborators = \["someone"\]/collaborators = "someone"/' "$ROOT/l37bad.toml"
v_run "$ROOT/l37bad.toml"; rc=$?
check "37: non-list collaborators fail" eq "$rc" "1"
check "37: error names collaborators" has "$ROOT/err" "external_participants.collaborators"
cp "$ROOT/l37.toml" "$ROOT/l37unknown.toml"
cat >> "$ROOT/l37unknown.toml" <<'EOF'
reviewers = ["someone-else"]
EOF
v_run "$ROOT/l37unknown.toml"; rc=$?
check "37: unknown external participant key fails" eq "$rc" "1"
check "37: error names unknown key" has "$ROOT/err" "external_participants.reviewers"
cp "$ROOT/l37.toml" "$ROOT/l37missing.toml"
sed -i '/^platform_identities = /d' "$ROOT/l37missing.toml"
v_run "$ROOT/l37missing.toml"; rc=$?
check "37: missing platform identities fail" eq "$rc" "1"
check "37: error names platform identities" has "$ROOT/err" "external_participants.platform_identities"
write_case "$ROOT/l37dup.toml" < <(dev_case)
cat >> "$ROOT/l37dup.toml" <<'EOF'

[external_participants]
collaborators = ["someone", "someone"]
platform_identities = []
EOF
v_run "$ROOT/l37dup.toml"; rc=$?
check "37: duplicate login fails" eq "$rc" "1"
cp "$ROOT/l37.toml" "$ROOT/l37crossdup.toml"
sed -i 's/platform_identities = \["app\/example"\]/platform_identities = ["someone"]/' "$ROOT/l37crossdup.toml"
v_run "$ROOT/l37crossdup.toml"; rc=$?
check "37: login in both external participant lists fails" eq "$rc" "1"
check "37: error names cross-list duplicate" has "$ROOT/err" "collaborators と platform_identities の両方"
cat > "$ROOT/agent-team.local.toml" <<'EOF'
[external_participants]
collaborators = ["someone-else", "someone-else"]
EOF
v_run "$ROOT/l37.toml" 2>"$ROOT/err" >/dev/null; rc=$?
check "37: local duplicate collaborators stay ignored" eq "$rc" "0"
check "37: local external participants warns" has "$ROOT/err" "external_participants"
rm "$ROOT/agent-team.local.toml" "$ROOT/l37.toml" "$ROOT/l37bad.toml" "$ROOT/l37unknown.toml" "$ROOT/l37missing.toml" "$ROOT/l37dup.toml" "$ROOT/l37crossdup.toml"

# ── 2 層構成（agent-team.policy.toml + agent-team.toml）の試験 ───────────
PDIR="$ROOT/p2"
mkdir -p "$PDIR/base" "$PDIR/other"
write_p2_policy() {
  cat > "$1" <<'EOF'
[agents.opencode]
roles = ["implement", "investigate"]
effort_option = "variant"
assign_label = ""
[agents.devin]
roles = ["implement", "review"]
review_instance = "example-review-b"
effort_option = "thought_level"
assign_label = "agent:devin"
[agents.codex]
roles = ["review"]
review_instance = "example-review-a"
effort_option = "reasoningEffort"
assign_label = ""
[agents.claude]
roles = ["review"]
review_instance = "example-review-c"
effort_option = "effort"
assign_label = ""
[priority_conditions]
implement = ["small", "normal"]
investigate = ["default"]
review = ["normal", "high_risk"]
[constraints]
required_agents = ["codex"]
[external_participants]
collaborators = []
platform_identities = []
EOF
}
write_p2_cfg() {
  cat > "$1" <<'EOF'
[agents.opencode]
instance = { implement = "opencode", investigate = "opencode" }
models = ["glm-5.4"]
effort = { raise = ["low", "high"] }
[agents.devin]
instance = { implement = "devin-cli" }
models = ["swe-2-1-medium"]
effort = { raise = ["medium", "high"] }
[agents.codex]
models = ["gpt-6.2-sol"]
effort = { raise = ["low", "high"] }
[agents.claude]
models = ["claude-opus-5-5"]
effort = { raise = ["low", "high"] }
[developers.dev]
use = ["opencode", "devin", "codex", "claude"]
[developers.dev.slots]
opencode = 3
devin = 4
[developers.dev.review_limits]
codex = 2
devin = 1
claude = 1
[developers.dev.priority.implement]
small = ["opencode"]
normal = ["devin", "opencode"]
[developers.dev.priority.investigate]
default = ["opencode"]
[developers.dev.priority.review]
normal = ["codex", "devin"]
high_risk = ["codex", "claude"]
[developers.other]
use = ["opencode", "codex"]
[developers.other.slots]
opencode = 1
[developers.other.review_limits]
codex = 1
[developers.other.priority.implement]
normal = ["opencode"]
[developers.other.priority.review]
normal = ["codex"]
EOF
}
P2="$PDIR/base/agent-team.policy.toml"
C2="$PDIR/base/agent-team.toml"
write_p2_policy "$P2"

# p2-1: policy-only validate passes; invalid policy fails before config
bash "$CFG" validate "$P2" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-1: policy-only validate exits 0" eq "$rc" "0"
check "p2-1: reports policy only" has "$ROOT/out" "(policy only)"
p2_bad_case() {
  local name="$1" expr="$2" want="$3" f="$PDIR/bad.policy.toml"
  write_p2_policy "$f"
  python3 -I -c "import pathlib,sys; p=pathlib.Path(sys.argv[1]); s=p.read_text(); p.write_text($expr)" "$f"
  bash "$CFG" validate "$f" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
  check "p2-1: $name fails" eq "$rc" "1"
  check "p2-1: $name names $want" has "$ROOT/err" "$want"
}
p2_bad_case "unknown top key" 's + "\n[bogus]\nx = 1\n"' "bogus"
p2_bad_case "unknown agent key" 's.replace("assign_label = \"\"", "assign_label = \"\"\nextra = 1", 1)' "extra"
p2_bad_case "invalid role" 's.replace("[\"implement\", \"investigate\"]", "[\"admin\"]")' "agents.opencode.roles"
p2_bad_case "review_instance on non-review" 's.replace("roles = [\"implement\", \"investigate\"]", "roles = [\"implement\", \"investigate\"]\nreview_instance = \"x\"")' "agents.opencode.review_instance"
p2_bad_case "missing priority_conditions" 's.replace("review = [\"normal\", \"high_risk\"]", "")' "priority_conditions.review"
p2_bad_case "unknown required_agents" 's.replace("required_agents = [\"codex\"]", "required_agents = [\"ghost\"]")' "constraints.required_agents"
p2_bad_case "duplicate external_participants" 's.replace("collaborators = []", "collaborators = [\"a\", \"a\"]")' "external_participants.collaborators"

# p2-2: full 2-layer validate, slots, effective JSON, subset CLI machine
write_p2_cfg "$C2"
bash "$CFG" validate "$P2" "$C2" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-2: validate policy + config exits 0" eq "$rc" "0"
bash "$CFG" slots dev "$P2" "$C2" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-2: slots exits 0" eq "$rc" "0"
check "p2-2: slots prints opencode 3 and devin 4" bash -c "grep -qx 'opencode 3' '$ROOT/out' && grep -qx 'devin 4' '$ROOT/out'"
bash "$CFG" effective dev "$P2" "$C2" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-2: effective exits 0" eq "$rc" "0"
check "p2-2: effective JSON keeps policy fields and isolates dev" python3 -I -c "
import json, sys; d = json.load(open(sys.argv[1]))
assert d['missing'] == []
assert list(d['developers']) == ['dev']
assert d['agents']['devin']['instance'] == {'implement': 'devin-cli', 'review': 'example-review-b'}
assert d['agents']['devin']['effort'] == {'option': 'thought_level', 'raise': ['medium', 'high']}
assert d['agents']['devin']['assign_label'] == 'agent:devin'
assert d['agents']['devin']['models'] == ['swe-2-1-medium']
" "$ROOT/out"
C2_SUB="$PDIR/subset.toml"
cat > "$C2_SUB" <<'EOF'
[agents.opencode]
instance = { implement = "oc", investigate = "oc" }
models = ["m1"]
effort = { raise = ["low"] }
[agents.codex]
models = ["m2"]
effort = { raise = ["low"] }
[developers.sub]
use = ["opencode", "codex"]
[developers.sub.slots]
opencode = 2
[developers.sub.review_limits]
codex = 1
[developers.sub.priority.implement]
normal = ["opencode"]
[developers.sub.priority.review]
normal = ["codex"]
EOF
bash "$CFG" effective sub "$P2" "$C2_SUB" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-2: subset machine exits 0" eq "$rc" "0"
check "p2-2: subset effective has only opencode and codex" python3 -I -c "
import json, sys; d = json.load(open(sys.argv[1]))
assert sorted(d['agents']) == ['codex', 'opencode'] and d['missing'] == []
" "$ROOT/out"

# p2-3: policy-immutable fields, unknown keys, non-role instance warn & ignore without leaking values
C2_IMM="$PDIR/imm.toml"
write_p2_cfg "$C2_IMM"
python3 -I -c "
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
s = s.replace('instance = { implement = \"devin-cli\" }', 'instance = { implement = \"devin-cli\", investigate = \"EVIL_INV\" }\nroles = [\"review\"]\nreview_instance = \"EVIL_REV\"\neffort_option = \"EVIL_OPT\"\nassign_label = \"EVIL_LBL\"')
s = s.replace('effort = { raise = [\"medium\", \"high\"] }', 'effort = { option = \"EVIL_EFF_OPT\", raise = [\"medium\", \"high\"] }')
s = s.replace('normal = [\"devin\", \"opencode\"]', 'normal = [\"devin\", \"opencode\"]\nunknown_cond = [\"opencode\"]')
s = s.replace('use = [\"opencode\", \"devin\", \"codex\", \"claude\"]', 'use = [\"opencode\", \"devin\", \"codex\", \"claude\"]\nbogus = \"EVIL_DEV\"')
s += '\n[constraints]\nrequired_agents = []\n[external_participants]\ncollaborators = [\"EVIL_COLLAB\"]\n[agents.ghost]\nmodels = [\"EVIL_GHOST\"]\n'
p.write_text(s)
" "$C2_IMM"
bash "$CFG" effective dev "$P2" "$C2_IMM" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-3: immutable overrides still exit 0" eq "$rc" "0"
for k in "constraints" "external_participants" "agents.devin.roles" "agents.devin.review_instance" \
         "agents.devin.effort_option" "agents.devin.assign_label" "agents.devin.instance.investigate" \
         "agents.devin.effort.option" "agents.ghost" "developers.dev.bogus" \
         "developers.dev.priority.implement.unknown_cond"; do
  check "p2-3: warns about $k" has "$ROOT/err" "$k"
done
check "p2-3: warnings never leak values" bash -c "! grep -qE 'EVIL_COLLAB|EVIL_REV|EVIL_OPT|EVIL_LBL|EVIL_INV|EVIL_EFF_OPT|EVIL_DEV|EVIL_GHOST' '$ROOT/err'"
check "p2-3: effective preserves policy fields" bash -c "! grep -qE 'EVIL_COLLAB|EVIL_REV|EVIL_OPT|EVIL_LBL|EVIL_INV|EVIL_EFF_OPT|EVIL_DEV|EVIL_GHOST' '$ROOT/out'"

# p2-4: missing required agent & crafted key name cannot pollute missing
C2_NOC="$PDIR/nocodex.toml"
cat > "$C2_NOC" <<'EOF'
[agents.opencode]
instance = { implement = "oc", investigate = "oc" }
models = ["m1"]
effort = { raise = ["low"] }
[agents.claude]
models = ["m2"]
effort = { raise = ["low"] }
[developers.dev]
use = ["opencode", "claude"]
"missing-required opencode" = 1
[developers.dev.slots]
opencode = 1
[developers.dev.review_limits]
claude = 1
[developers.dev.priority.implement]
normal = ["opencode"]
[developers.dev.priority.review]
normal = ["claude"]
high_risk = ["claude"]
EOF
bash "$CFG" slots dev "$P2" "$C2_NOC" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-4: missing codex slots exits 0" eq "$rc" "0"
check "p2-4: stderr has missing-required codex" has "$ROOT/err" "missing-required codex"
check "p2-4: stdout has missing codex" bash -c "grep -qx 'missing codex' '$ROOT/out'"
check "p2-4: crafted key does not enter stdout missing" bash -c "! grep -qx 'missing opencode' '$ROOT/out'"
bash "$CFG" effective dev "$P2" "$C2_NOC" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-4: effective missing is only codex" python3 -I -c "
import json, sys; assert json.load(open(sys.argv[1]))['missing'] == ['codex']
" "$ROOT/out"

# p2-5: value redaction & file-type security boundaries & explicit config isolation
C2_BADTOML="$PDIR/bad.toml"
printf 'secret = "TOP_SECRET_VAL"\n[broken\n' > "$C2_BADTOML"
bash "$CFG" validate "$P2" "$C2_BADTOML" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-5: bad TOML fails" eq "$rc" "1"
check "p2-5: bad TOML hides value" bash -c "! grep -q TOP_SECRET_VAL '$ROOT/err'"
C2_BADVAL="$PDIR/badval.toml"
write_p2_cfg "$C2_BADVAL"
sed -i 's/normal = \["devin", "opencode"\]/normal = ["SECRET_UNKNOWN"]/' "$C2_BADVAL"
bash "$CFG" validate "$P2" "$C2_BADVAL" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-5: validation error fails" eq "$rc" "1"
check "p2-5: validation error hides value" bash -c "! grep -q SECRET_UNKNOWN '$ROOT/err'"
ln -sf "$C2_IMM" "$PDIR/sym.toml"
bash "$CFG" validate "$P2" "$PDIR/sym.toml" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-5: symlink config fails" eq "$rc" "1"
mkfifo "$PDIR/fifo.toml"
timeout 5 bash "$CFG" validate "$P2" "$PDIR/fifo.toml" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-5: FIFO config fails without hang" eq "$rc" "1"
printf '\xff\xfe' > "$PDIR/utf8.toml"
bash "$CFG" validate "$P2" "$PDIR/utf8.toml" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-5: invalid UTF-8 fails without traceback" bash -c "[[ $rc -eq 1 ]] && ! grep -q Traceback '$ROOT/err'"
cp "$C2_IMM" "$PDIR/unreadable.toml" && chmod 000 "$PDIR/unreadable.toml"
if bash "$CFG" validate "$P2" "$PDIR/unreadable.toml" >"$ROOT/out" 2>"$ROOT/err"; then
  if (( $(id -u) == 0 )); then check "p2-5: unreadable (root skipped)" true; else check "p2-5: unreadable config fails" false; fi
else
  check "p2-5: unreadable config fails without traceback" bash -c "! grep -q Traceback '$ROOT/err'"
fi
chmod 644 "$PDIR/unreadable.toml"
# explicit <config-file> ignores sibling agent-team.toml
write_p2_cfg "$P2.tmp" && mv "$P2.tmp" "$C2"
rm -f "$C2"
printf 'broken = [\n' > "$C2"
bash "$CFG" effective sub "$P2" "$C2_SUB" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-5: explicit config ignores broken sibling" eq "$rc" "0"

# p2-6: use_policy_mode(None) routes to 2-layer mode when root has agent-team.policy.toml
mkdir -p "$PDIR/root-detect/scripts"
cp "$CFG" "$PDIR/root-detect/scripts/agent-team-config"
write_p2_policy "$PDIR/root-detect/agent-team.policy.toml"
write_p2_cfg "$PDIR/root-detect/agent-team.toml"
bash "$PDIR/root-detect/scripts/agent-team-config" validate >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-6: no-arg validate uses 2-layer mode" eq "$rc" "0"
bash "$PDIR/root-detect/scripts/agent-team-config" slots dev >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-6: no-arg slots uses 2-layer mode" eq "$rc" "0"
check "p2-6: no-arg slots prints opencode 3 and devin 4" bash -c "grep -qx 'opencode 3' '$ROOT/out' && grep -qx 'devin 4' '$ROOT/out'"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
