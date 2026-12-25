#!/usr/bin/env bash
# scripts/agent-team-setup（mise run agent-team:init / agent-team:update）のテスト。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

SETUP="$REPO/scripts/agent-team-setup"
CFG="$REPO/scripts/agent-team-config"
POLICY="$REPO/agent-team.policy.toml"
TMPL="$REPO/agent-team.toml.example"

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
eq() { [[ "$1" == "$2" ]]; }
has() { grep -qF -- "$2" "$1"; }

make_mock_bin() {
  local d="$1"
  shift
  rm -rf "$d"
  mkdir -p "$d"
  # 必要最小限の標準コマンドだけリンクし、他 CLI を PATH から隔離する
  for base in bash sh env python3 dirname basename cat seq; do
    local p
    p="$(command -v "$base" || true)"
    [[ -n "$p" ]] && ln -s "$p" "$d/$base"
  done
  local tool
  for tool in "$@"; do
    case "$tool" in
      opencode)
        cat > "$d/opencode" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "models" ]]; then
  cat <<'OUT'
opencode/free-alpha
zai-coding-plan/glm-5.4
zai-coding-plan/glm-5.3
OUT
  exit 0
fi
exit 1
EOF
        chmod +x "$d/opencode"
        ;;
      opencode_new)
        cat > "$d/opencode" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "models" ]]; then
  cat <<'OUT'
opencode/free-alpha
zai-coding-plan/glm-6.0
OUT
  exit 0
fi
exit 1
EOF
        chmod +x "$d/opencode"
        ;;
      devin)
        cat > "$d/devin" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "models" && "${2:-}" == "list" ]]; then
  cat <<'OUT'
Available models (30 families)

SWE-2.1 (swe-2.1)
  aliases: swe
  swe-2-1-medium     SWE-2.1 Medium     [262K context, Free]
  swe-2-1-high       SWE-2.1 High       [262K context, Free]
  swe-2-1-max        SWE-2.1 Max        [262K context, Free]
OUT
  for i in $(seq 1 25); do
    printf '  extra-model-%02d     Extra Model %02d     [100K context, $1 / 1M]\n' "$i" "$i"
  done
  exit 0
fi
exit 1
EOF
        chmod +x "$d/devin"
        ;;
      codex|claude)
        cat > "$d/$tool" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
        chmod +x "$d/$tool"
        ;;
    esac
  done
}

# 1. init --yes with all 4 mock CLIs
BIN="$ROOT/bin-all"
make_mock_bin "$BIN" opencode devin codex claude
OUT1="$ROOT/out1.toml"
PATH="$BIN" bash "$SETUP" init --yes --login alice --policy "$POLICY" --template "$TMPL" --output "$OUT1" >"$ROOT/stdout" 2>"$ROOT/stderr"; rc=$?
check "1: init --yes (all 4 CLIs) exits 0" eq "$rc" "0"
bash "$CFG" validate "$POLICY" "$OUT1" >/dev/null 2>&1
check "1: generated file passes validate" eq "$?" "0"
check "1: effective lists all 4 agents and missing=[]" \
  python3 -I -c "import json,subprocess,sys; r=subprocess.run(['bash',sys.argv[1],'effective','alice',sys.argv[2],sys.argv[3]],capture_output=True,text=True,check=True); d=json.loads(r.stdout); assert sorted(d['agents'])==['claude','codex','devin','opencode'] and d['missing']==[]" "$CFG" "$POLICY" "$OUT1"

# 2. init --yes with subset (opencode + codex only)
BIN="$ROOT/bin-sub"
make_mock_bin "$BIN" opencode codex
OUT2="$ROOT/out2.toml"
PATH="$BIN" bash "$SETUP" init --yes --login bob --policy "$POLICY" --template "$TMPL" --output "$OUT2" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "2: init --yes (opencode+codex) exits 0" eq "$rc" "0"
check "2: effective has only opencode and codex, missing=[]" \
  python3 -I -c "import json,subprocess,sys; r=subprocess.run(['bash',sys.argv[1],'effective','bob',sys.argv[2],sys.argv[3]],capture_output=True,text=True,check=True); d=json.loads(r.stdout); assert sorted(d['agents'])==['codex','opencode'] and d['missing']==[]" "$CFG" "$POLICY" "$OUT2"

# 3. init --yes without codex (opencode + devin + claude) -> missing=["codex"]
BIN="$ROOT/bin-nocodex"
make_mock_bin "$BIN" opencode devin claude
OUT3="$ROOT/out3.toml"
PATH="$BIN" bash "$SETUP" init --yes --login carol --policy "$POLICY" --template "$TMPL" --output "$OUT3" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "3: init --yes without codex exits 0" eq "$rc" "0"
check "3: effective reports missing codex" \
  python3 -I -c "import json,subprocess,sys; r=subprocess.run(['bash',sys.argv[1],'effective','carol',sys.argv[2],sys.argv[3]],capture_output=True,text=True,check=True); d=json.loads(r.stdout); assert d['missing']==['codex']" "$CFG" "$POLICY" "$OUT3"

# 4. init refuses to overwrite existing file without --force; --force overwrites
BIN="$ROOT/bin-all"
PATH="$BIN" bash "$SETUP" init --yes --login alice --policy "$POLICY" --template "$TMPL" --output "$OUT1" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "4: init without --force refuses overwrite" eq "$rc" "1"
PATH="$BIN" bash "$SETUP" init --yes --force --login dave --policy "$POLICY" --template "$TMPL" --output "$OUT1" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "4: init --force overwrites" eq "$rc" "0"
check "4: overwritten file has new login" has "$OUT1" "[developers.dave]"

# 5. init --models selects exact ordered models
OUT5="$ROOT/out5.toml"
PATH="$BIN" bash "$SETUP" init --yes --login alice \
  --models opencode=zai-coding-plan/glm-5.3,opencode/free-alpha \
  --models devin=swe-2-1-max,swe-2-1-high \
  --policy "$POLICY" --template "$TMPL" --output "$OUT5" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "5: init --models exits 0" eq "$rc" "0"
check "5: exact ordered models recorded" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb'))['agents']; assert d['opencode']['models']==['zai-coding-plan/glm-5.3','opencode/free-alpha'] and d['devin']['models']==['swe-2-1-max','swe-2-1-high'], d" "$OUT5"

# 6. interactive --select with /swe-2-1 search filter, numbered selection, and Enter default
OUT6="$ROOT/out6.toml"
# Prompts: login, enabled agents, opencode models, devin models (/swe-2-1 then 2,1), codex models, claude models
printf 'eve\n\n2\n/swe-2-1\n2,1\n\n\n' | \
  PATH="$BIN" bash "$SETUP" init --select --policy "$POLICY" --template "$TMPL" --output "$OUT6" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "6: interactive --select exits 0" eq "$rc" "0"
check "6: interactive choices persisted" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); assert 'eve' in d['developers']; assert d['agents']['opencode']['models']==['zai-coding-plan/glm-5.4']; assert d['agents']['devin']['models']==['swe-2-1-high','swe-2-1-medium'], d" "$OUT6"

# 7. update --yes preserves customizations and replaces disappeared CLI model
OUT7="$ROOT/out7.toml"
cat > "$OUT7" <<'EOF'
[agents.opencode]
instance = { implement = "my-opencode", investigate = "my-opencode-inv" }
models = ["zai-coding-plan/glm-5.4"]
effort = { raise = ["low", "high"] }

[agents.codex]
models = ["gpt-6.2-sol"]
effort = { raise = ["high"] }

[developers.alice]
use = ["opencode", "codex"]

[developers.alice.slots]
opencode = 7

[developers.alice.review_limits]
codex = 4

[developers.alice.priority.implement]
normal = ["opencode"]

[developers.alice.priority.review]
normal = ["codex"]
EOF
BIN7="$ROOT/bin-upd"
make_mock_bin "$BIN7" opencode_new devin codex claude
PATH="$BIN7" bash "$SETUP" update --yes --policy "$POLICY" --template "$TMPL" --output "$OUT7" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "7: update --yes exits 0" eq "$rc" "0"
check "7: update preserves customizations and drops undetected model" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); a=d['agents']; dev=d['developers']['alice']; assert sorted(a)==['codex','opencode']; assert a['opencode']['instance']=={'implement':'my-opencode','investigate':'my-opencode-inv'}; assert a['opencode']['effort']['raise']==['low','high']; assert a['opencode']['models']==['opencode/free-alpha']; assert a['codex']['models']==['gpt-6.2-sol']; assert dev['slots']['opencode']==7 and dev['review_limits']['codex']==4, d" "$OUT7"

# 8. update --models changes only specified agent models
PATH="$BIN7" bash "$SETUP" update --yes --models codex=gpt-6.1-terra --policy "$POLICY" --template "$TMPL" --output "$OUT7" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "8: update --models exits 0" eq "$rc" "0"
check "8: only codex models updated" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); assert d['agents']['codex']['models']==['gpt-6.1-terra'] and d['developers']['alice']['slots']['opencode']==7" "$OUT7"

# 9. update --add-detected adds newly detected CLI tools without clobbering existing settings
PATH="$BIN7" bash "$SETUP" update --yes --add-detected --policy "$POLICY" --template "$TMPL" --output "$OUT7" >/dev/null 2>"$ROOT/stderr"; rc=$?
check "9: update --add-detected exits 0" eq "$rc" "0"
check "9: newly detected tools added while keeping opencode slot" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); assert sorted(d['agents'])==['claude','codex','devin','opencode'] and d['developers']['alice']['slots']['opencode']==7" "$OUT7"

# 10. update --dry-run does not modify file
BEFORE="$(cat "$OUT7")"
PATH="$BIN7" bash "$SETUP" update --yes --dry-run --models codex=gpt-6-luna --policy "$POLICY" --template "$TMPL" --output "$OUT7" >"$ROOT/dryout" 2>"$ROOT/stderr"; rc=$?
check "10: update --dry-run exits 0" eq "$rc" "0"
check "10: dry-run prints updated model" has "$ROOT/dryout" '"gpt-6-luna"'
check "10: dry-run does not modify output file" eq "$(cat "$OUT7")" "$BEFORE"

# 11. init --list prints detection without writing output
OUT11="$ROOT/should-not-exist.toml"
PATH="$BIN" bash "$SETUP" init --list --policy "$POLICY" --template "$TMPL" --output "$OUT11" >"$ROOT/listout" 2>"$ROOT/stderr"; rc=$?
check "11: init --list exits 0" eq "$rc" "0"
check "11: init --list reports opencode and devin" bash -c "grep -q 'opencode: installed (source=cli' '$ROOT/listout' && grep -q 'devin: installed (source=cli' '$ROOT/listout'"
check "11: init --list writes no file" test ! -e "$OUT11"

# 12. mise.toml registers agent-team:init and agent-team:update
check "12: mise tasks registered" \
  python3 -I -c "import tomllib,sys; t=tomllib.load(open(sys.argv[1],'rb'))['tasks']; assert t['agent-team:init']['run']=='bash scripts/agent-team-setup init' and t['agent-team:update']['run']=='bash scripts/agent-team-setup update'" "$REPO/mise.toml"

# 13. per-condition priority fallback (opencode+claude) & completion summary
BIN_OC="$ROOT/bin-oc"
make_mock_bin "$BIN_OC" opencode claude
OUT13="$ROOT/out13.toml"
PATH="$BIN_OC" bash "$SETUP" init --yes --login carol --policy "$POLICY" --template "$TMPL" --output "$OUT13" >/dev/null 2>"$ROOT/stderr13"; rc=$?
check "13: opencode+claude exits 0" eq "$rc" "0"
check "13: review.normal falls back to claude" \
  python3 -I -c "import tomllib,sys; p=tomllib.load(open(sys.argv[1],'rb'))['developers']['carol']['priority']; assert p['review']['normal']==['claude'] and p['review']['high_risk']==['claude'], p" "$OUT13"
check "13: summary reports login, use, and model source" bash -c "grep -q 'summary: login=carol use=opencode,claude' '$ROOT/stderr13' && grep -q '(cli)' '$ROOT/stderr13'"

# 14. recommended_models fallbacks (free, first-candidate, failing CLI -> template)
BIN_FB="$ROOT/bin-fb"
make_mock_bin "$BIN_FB" opencode_new codex
OUT14="$ROOT/out14.toml"
PATH="$BIN_FB" bash "$SETUP" init --yes --login dave --policy "$POLICY" --template "$TMPL" --output "$OUT14" >/dev/null 2>"$ROOT/stderr14"; rc=$?
check "14: no-match opencode picks first candidate" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb'))['agents']; assert d['opencode']['models']==['opencode/free-alpha'], d" "$OUT14"
BIN_FAIL="$ROOT/bin-fail"
make_mock_bin "$BIN_FAIL" codex
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN_FAIL/opencode" && chmod +x "$BIN_FAIL/opencode"
OUT14B="$ROOT/out14b.toml"
PATH="$BIN_FAIL" bash "$SETUP" init --yes --login dave --policy "$POLICY" --template "$TMPL" --output "$OUT14B" >/dev/null 2>"$ROOT/stderr14b"; rc=$?
check "14: failing CLI falls back to template with note" bash -c "[[ $rc -eq 0 ]] && grep -q 'template' '$ROOT/stderr14b'"

# 15. --models for a disabled agent exits 2
PATH="$BIN" bash "$SETUP" init --yes --agents opencode,codex --models devin=swe-2-1-medium --login eve --policy "$POLICY" --template "$TMPL" --output "$ROOT/out15.toml" >/dev/null 2>"$ROOT/stderr15"; rc=$?
check "15: --models for disabled agent exits 2" eq "$rc" "2"
check "15: error names devin" has "$ROOT/stderr15" "devin"

# 16. interactive update --select adds newly detected agent and marks missing CLI models
OUT16="$ROOT/out16.toml"
cat > "$OUT16" <<'EOF'
[agents.opencode]
instance = { implement = "opencode", investigate = "opencode" }
models = ["zai-coding-plan/glm-5.4"]
effort = { raise = ["low", "high"] }

[agents.codex]
models = ["gpt-6.2-sol"]
effort = { raise = ["high"] }

[developers.alice]
use = ["opencode", "codex"]

[developers.alice.slots]
opencode = 5

[developers.alice.review_limits]
codex = 2

[developers.alice.priority.implement]
normal = ["opencode"]

[developers.alice.priority.review]
normal = ["codex"]
EOF
BIN16="$ROOT/bin-upd16"
make_mock_bin "$BIN16" opencode_new devin codex
# Prompts: add newly detected (devin) -> y, opencode -> 1, devin -> Enter, codex -> Enter
printf 'y\n1\n\n\n' | \
  PATH="$BIN16" bash "$SETUP" update --select --policy "$POLICY" --template "$TMPL" --output "$OUT16" >/dev/null 2>"$ROOT/stderr16"; rc=$?
check "16: interactive update --select exits 0" eq "$rc" "0"
check "16: stderr marks undetected opencode model" has "$ROOT/stderr16" "[未検出]"
check "16: newly detected devin added and opencode updated" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); assert sorted(d['developers']['alice']['use'])==['codex','devin','opencode']; assert d['agents']['opencode']['models']==['opencode/free-alpha']; assert d['developers']['alice']['slots']['opencode']==5, d" "$OUT16"
check "16: updated file passes validate" bash -c "bash '$CFG' validate '$POLICY' '$OUT16' >/dev/null 2>&1"

# 17. multi-developer update preserves other developer's agents and handles malformed table cleanly
OUT17="$ROOT/out17.toml"
cat > "$OUT17" <<'EOF'
[agents.opencode]
instance = { implement = "opencode", investigate = "opencode" }
models = ["zai-coding-plan/glm-5.4"]
effort = { raise = ["high"] }

[agents.devin]
instance = { implement = "acpRegistry_devin" }
models = ["swe-2-1-medium"]
effort = { raise = ["medium", "high", "max"] }

[agents.codex]
models = ["gpt-6.2-sol"]
effort = { raise = ["high"] }

[developers.alice]
use = ["opencode", "codex"]

[developers.alice.slots]
opencode = 3

[developers.alice.review_limits]
codex = 2

[developers.alice.priority.implement]
normal = ["opencode"]

[developers.alice.priority.review]
normal = ["codex"]

[developers.bob]
use = ["devin", "codex"]

[developers.bob.slots]
devin = 4

[developers.bob.review_limits]
devin = 2
codex = 1

[developers.bob.priority.implement]
normal = ["devin"]

[developers.bob.priority.review]
normal = ["codex"]
EOF
BIN17="$ROOT/bin-upd17"
make_mock_bin "$BIN17" opencode codex
PATH="$BIN17" bash "$SETUP" update --yes --login alice --policy "$POLICY" --template "$TMPL" --output "$OUT17" >/dev/null 2>"$ROOT/stderr17"; rc=$?
check "17: multi-dev update --yes exits 0" eq "$rc" "0"
check "17: bob and absent devin agent are preserved" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); assert 'devin' in d['agents']; assert d['agents']['devin']['models']==['swe-2-1-medium']; assert d['developers']['bob']['use']==['devin','codex']; assert d['developers']['alice']['use']==['opencode','codex'], d" "$OUT17"
check "17: multi-dev file passes validate" bash -c "bash '$CFG' validate '$POLICY' '$OUT17' >/dev/null 2>&1"

OUT17B="$ROOT/out17b.toml"
cat > "$OUT17B" <<'EOF'
[agents.opencode]
instance = { implement = "opencode", investigate = "opencode" }
models = ["zai-coding-plan/glm-5.4"]
effort = { raise = ["high"] }

[agents.devin]
instance = { implement = "acpRegistry_devin" }
models = ["swe-2-1-medium"]
effort = { raise = ["medium", "high", "max"] }

[agents.codex]
models = ["gpt-6.2-sol"]
effort = { raise = ["high"] }

[developers.alice]
use = ["opencode", "codex"]

[developers.alice.slots]
opencode = 3

[developers.alice.review_limits]
codex = 2

[developers.alice.priority.implement]
normal = ["opencode"]

[developers.alice.priority.review]
normal = ["codex"]

[developers.bob]
use = ["devin", "codex"]
EOF
PATH="$BIN17" bash "$SETUP" update --yes --login alice --policy "$POLICY" --template "$TMPL" --output "$OUT17B" >/dev/null 2>"$ROOT/stderr17b"; rc=$?
check "17: malformed bob table fails validation cleanly" eq "$rc" "1"
check "17: malformed bob table produces no KeyError or Traceback" bash -c "! grep -qE 'KeyError|Traceback' '$ROOT/stderr17b'"

# 18. non-interactive update prints dropped-model summary and rejects --models for disabled agent
OUT18="$ROOT/out18.toml"
cat > "$OUT18" <<'EOF'
[agents.opencode]
instance = { implement = "opencode", investigate = "opencode" }
models = ["zai-coding-plan/glm-5.4"]
effort = { raise = ["high"] }

[agents.codex]
models = ["gpt-6.2-sol"]
effort = { raise = ["high"] }

[developers.alice]
use = ["opencode", "codex"]

[developers.alice.slots]
opencode = 3

[developers.alice.review_limits]
codex = 2

[developers.alice.priority.implement]
normal = ["opencode"]

[developers.alice.priority.review]
normal = ["codex"]
EOF
PATH="$BIN7" bash "$SETUP" update --yes --policy "$POLICY" --template "$TMPL" --output "$OUT18" >/dev/null 2>"$ROOT/stderr18"; rc=$?
check "18: update --yes with dropped model exits 0" eq "$rc" "0"
check "18: stderr prints dropped models summary" has "$ROOT/stderr18" "dropped models:"
PATH="$BIN7" bash "$SETUP" update --yes --models devin=swe-2-1-medium --policy "$POLICY" --template "$TMPL" --output "$OUT18" >/dev/null 2>"$ROOT/stderr18b"; rc=$?
check "18: update --models for disabled agent exits 2" eq "$rc" "2"
check "18: update error names devin" has "$ROOT/stderr18b" "devin"

# 19. 共有ポリシーで担当の役割が増えたとき、古い agent-team.toml は検証で落ち、update が足りない値だけを補う
OUT19="$ROOT/out19.toml"
BIN="$ROOT/bin-all"
PATH="$BIN" bash "$SETUP" init --yes --login alice --policy "$POLICY" --template "$TMPL" --output "$OUT19" >/dev/null 2>&1
sed -i -e '/^instance = .*claudeAgent/d' -e '/^claude = 3$/d' -e 's/"claude", "devin", "opencode"/"devin", "opencode"/' "$OUT19"
cat >> "$OUT19" <<'EOF'

[developers.bob]
use = ["opencode", "codex", "claude"]
[developers.bob.slots]
opencode = 5
[developers.bob.review_limits]
codex = 4
claude = 2
[developers.bob.priority.implement]
normal = ["opencode"]
[developers.bob.priority.review]
normal = ["codex"]
EOF
bash "$CFG" validate "$POLICY" "$OUT19" >/dev/null 2>"$ROOT/stderr19"; rc=$?
check "19: config without claude instance fails validate" eq "$([ "$rc" -ne 0 ] && echo yes)" "yes"
check "19: error names the missing instance" has "$ROOT/stderr19" "agents.claude.instance.implement"
PATH="$BIN" bash "$SETUP" update --yes --login alice --policy "$POLICY" --template "$TMPL" --output "$OUT19" >/dev/null 2>&1; rc=$?
check "19: update exits 0" eq "$rc" "0"
check "19: update fills instance and slot, keeps priority" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); dev=d['developers']['alice']; assert d['agents']['claude']['instance']=={'implement':'claudeAgent','investigate':'claudeAgent'} and dev['slots']['claude']==3 and dev['priority']['implement']['normal']==['devin','opencode'], d" "$OUT19"
check "19: update fills only the missing slot of the other developer" \
  python3 -I -c "import tomllib,sys; b=tomllib.load(open(sys.argv[1],'rb'))['developers']['bob']; assert b=={'use':['opencode','codex','claude'],'slots':{'opencode':5,'claude':3},'review_limits':{'codex':4,'claude':2},'priority':{'implement':{'normal':['opencode']},'review':{'normal':['codex']}}}, b" "$OUT19"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
