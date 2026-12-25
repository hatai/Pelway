#!/usr/bin/env bash
# agent-team.policy.toml / agent-team.toml と scripts/agent-team-config のテスト。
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
has() { grep -qF -- "$2" "$1"; }

# 試験 1: 共有ポリシー単体（CI と同じ状態）・テンプレート合成・既定 validate が通る
mkdir -p "$ROOT/policy-only"
cp "$REPO/agent-team.policy.toml" "$ROOT/policy-only/agent-team.policy.toml"
out="$(bash "$CFG" validate "$ROOT/policy-only/agent-team.policy.toml" 2>&1)"; rc=$?
check "1: repo policy validates alone (rc=0)" eq "$rc" "0"
check "1: policy-only output mentions policy only" bash -c "grep -q 'policy only' <<<\"$out\""
out="$(bash "$CFG" validate "$REPO/agent-team.policy.toml" "$REPO/agent-team.toml.example" 2>&1)"; rc=$?
check "1: repo policy + example validate (rc=0)" eq "$rc" "0"
out="$(bash "$CFG" validate 2>&1)"; rc=$?
check "1: default validate passes (rc=0)" eq "$rc" "0"

# 試験 2: slots hatai（テンプレート）が opencode 3 / devin 6 / claude 3 の 3 行を出す
out="$(bash "$CFG" slots hatai "$REPO/agent-team.policy.toml" "$REPO/agent-team.toml.example" 2>&1)"; rc=$?
check "2: slots hatai exits 0" eq "$rc" "0"
check "2: slots hatai prints opencode 3" eq "$(printf '%s\n' "$out" | grep -cx 'opencode 3')" "1"
check "2: slots hatai prints devin 6" eq "$(printf '%s\n' "$out" | grep -cx 'devin 6')" "1"
check "2: slots hatai prints claude 3" eq "$(printf '%s\n' "$out" | grep -cx 'claude 3')" "1"
check "2: slots hatai prints exactly 3 lines" eq "$(printf '%s\n' "$out" | grep -c .)" "3"

# 試験 3: 共有ポリシーの不変制約（roles / review_instance / effort_option / assign_label / priority_conditions / constraints）を pin
pins="$(python3 -I - "$REPO/agent-team.policy.toml" <<'PY' 2>&1
import sys, tomllib
d = tomllib.load(open(sys.argv[1], "rb"))
want_agents = {
    "opencode": {"roles": ["implement", "investigate"], "effort_option": "variant", "assign_label": ""},
    "devin": {"roles": ["implement", "review"], "review_instance": "devin_review", "effort_option": "thought_level", "assign_label": "agent:devin"},
    "codex": {"roles": ["review"], "review_instance": "codex_review", "effort_option": "reasoningEffort", "assign_label": ""},
    "claude": {"roles": ["implement", "investigate", "review"], "review_instance": "claude_review", "effort_option": "effort", "assign_label": "agent:claude"},
}
want_conds = {
    "implement": ["small", "normal", "ambiguous", "harness"],
    "investigate": ["default"],
    "review": ["normal", "high_risk", "sampling"],
}
want_constraints = {"required_agents": ["codex"]}
bad = []
if d.get("agents") != want_agents:
    bad.append(f"agents={d.get('agents')}")
if d.get("priority_conditions") != want_conds:
    bad.append(f"priority_conditions={d.get('priority_conditions')}")
if d.get("constraints") != want_constraints:
    bad.append(f"constraints={d.get('constraints')}")
print("\n".join(bad) if bad else "ok")
PY
)"
check "3: shared policy invariants match current ops" eq "$pins" "ok"

# 試験 11: このテストが scripts/script-test.sh に収集される
listed="$(bash "$REPO/scripts/script-test.sh" --list "$REPO" 2>/dev/null)"
check "11: this test is collected by script-test" eq "$(printf '%s\n' "$listed" | grep -cx 'scripts/tests/agent-team-config.test.sh')" "1"

# 試験 12: AGENTS.md の共有層の列挙に agent-team.policy.toml と agent-team.toml.example がある
enum="$(grep -n 'Shared rules and skills live only where every tool reads them' "$REPO/AGENTS.md" | head -1)"
check "12: AGENTS.md shared-layer enumeration exists" eq "$([ -n "$enum" ] && echo yes)" "yes"
check "12: enumeration names agent-team.policy.toml" eq "$(printf '%s\n' "$enum" | grep -c 'agent-team\.policy\.toml')" "1"
check "12: enumeration names agent-team.toml.example" eq "$(printf '%s\n' "$enum" | grep -c 'agent-team\.toml\.example')" "1"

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
[decision_makers]
daily = ["a"]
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
p2_bad_case "missing decision_makers" 's.replace("[decision_makers]\ndaily = [\"a\"]\n", "")' "decision_makers"
p2_bad_case "empty decision_makers.daily" 's.replace("daily = [\"a\"]", "daily = []")' "decision_makers.daily"
p2_bad_case "non-string decision_makers.daily" 's.replace("daily = [\"a\"]", "daily = [\"a\", 1]")' "decision_makers.daily"
p2_bad_case "duplicate decision_makers.daily" 's.replace("daily = [\"a\"]", "daily = [\"a\", \"a\"]")' "decision_makers.daily"
p2_bad_case "unknown decision_makers key" 's.replace("daily = [\"a\"]", "daily = [\"a\"]\nweekly = [\"a\"]")' "decision_makers.weekly"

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
s += '\n[constraints]\nrequired_agents = []\n[decision_makers]\ndaily = [\"EVIL_DECIDER\"]\n[external_participants]\ncollaborators = [\"EVIL_COLLAB\"]\n[agents.ghost]\nmodels = [\"EVIL_GHOST\"]\n'
p.write_text(s)
" "$C2_IMM"
bash "$CFG" effective dev "$P2" "$C2_IMM" >"$ROOT/out" 2>"$ROOT/err"; rc=$?
check "p2-3: immutable overrides still exit 0" eq "$rc" "0"
for k in "constraints" "decision_makers" "external_participants" "agents.devin.roles" "agents.devin.review_instance" \
         "agents.devin.effort_option" "agents.devin.assign_label" "agents.devin.instance.investigate" \
         "agents.devin.effort.option" "agents.ghost" "developers.dev.bogus" \
         "developers.dev.priority.implement.unknown_cond"; do
  check "p2-3: warns about $k" has "$ROOT/err" "$k"
done
check "p2-3: warnings never leak values" bash -c "! grep -qE 'EVIL_COLLAB|EVIL_DECIDER|EVIL_REV|EVIL_OPT|EVIL_LBL|EVIL_INV|EVIL_EFF_OPT|EVIL_DEV|EVIL_GHOST' '$ROOT/err'"
check "p2-3: effective preserves policy fields" bash -c "! grep -qE 'EVIL_COLLAB|EVIL_DECIDER|EVIL_REV|EVIL_OPT|EVIL_LBL|EVIL_INV|EVIL_EFF_OPT|EVIL_DEV|EVIL_GHOST' '$ROOT/out'"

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

# p2-6: no-arg validate and slots route to 2-layer mode when root has agent-team.policy.toml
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
