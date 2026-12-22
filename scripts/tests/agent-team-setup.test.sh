#!/usr/bin/env bash
# scripts/agent-team-setup（mise run agent-team:init）のテスト。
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

# 11. init --list prints detection without writing output
OUT11="$ROOT/should-not-exist.toml"
PATH="$BIN" bash "$SETUP" init --list --policy "$POLICY" --template "$TMPL" --output "$OUT11" >"$ROOT/listout" 2>"$ROOT/stderr"; rc=$?
check "11: init --list exits 0" eq "$rc" "0"
check "11: init --list reports opencode and devin" bash -c "grep -q 'opencode: installed (source=cli' '$ROOT/listout' && grep -q 'devin: installed (source=cli' '$ROOT/listout'"
check "11: init --list writes no file" test ! -e "$OUT11"

# 12. mise.toml registers agent-team:init
check "12: mise.toml has agent-team:init" has "$REPO/mise.toml" '[tasks."agent-team:init"]'

# 13. per-condition priority fallback (opencode+claude) & completion summary
BIN_OC="$ROOT/bin-oc"
make_mock_bin "$BIN_OC" opencode claude
OUT13="$ROOT/out13.toml"
PATH="$BIN_OC" bash "$SETUP" init --login carol --policy "$POLICY" --template "$TMPL" --output "$OUT13" >/dev/null 2>"$ROOT/stderr13"; rc=$?
check "13: opencode+claude exits 0" eq "$rc" "0"
check "13: review.normal falls back to claude" \
  python3 -I -c "import tomllib,sys; p=tomllib.load(open(sys.argv[1],'rb'))['developers']['carol']['priority']; assert p['review']['normal']==['claude'] and p['review']['high_risk']==['claude'], p" "$OUT13"
check "13: summary reports login, use, and model source" bash -c "grep -q 'summary: login=carol use=opencode,claude' '$ROOT/stderr13' && grep -q '(cli)' '$ROOT/stderr13'"

# 14. recommended_models fallbacks (free, first-candidate, failing CLI -> template)
BIN_FB="$ROOT/bin-fb"
make_mock_bin "$BIN_FB" opencode_new codex
OUT14="$ROOT/out14.toml"
PATH="$BIN_FB" bash "$SETUP" init --login dave --policy "$POLICY" --template "$TMPL" --output "$OUT14" >/dev/null 2>"$ROOT/stderr14"; rc=$?
check "14: no-match opencode picks first candidate" \
  python3 -I -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb'))['agents']; assert d['opencode']['models']==['opencode/free-alpha'], d" "$OUT14"
BIN_FAIL="$ROOT/bin-fail"
make_mock_bin "$BIN_FAIL" codex
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN_FAIL/opencode" && chmod +x "$BIN_FAIL/opencode"
OUT14B="$ROOT/out14b.toml"
PATH="$BIN_FAIL" bash "$SETUP" init --login dave --policy "$POLICY" --template "$TMPL" --output "$OUT14B" >/dev/null 2>"$ROOT/stderr14b"; rc=$?
check "14: failing CLI falls back to template with note" bash -c "[[ $rc -eq 0 ]] && grep -q 'template' '$ROOT/stderr14b'"

# 15. --models for a disabled agent exits 2
PATH="$BIN" bash "$SETUP" init --agents opencode,codex --models devin=swe-2-1-medium --login eve --policy "$POLICY" --template "$TMPL" --output "$ROOT/out15.toml" >/dev/null 2>"$ROOT/stderr15"; rc=$?
check "15: --models for disabled agent exits 2" eq "$rc" "2"
check "15: error names devin" has "$ROOT/stderr15" "devin"

if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
