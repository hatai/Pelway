#!/usr/bin/env bash
# scripts/conductor-watch.sh のラベル操作裏付け検査（Issue #405、2026-11-17 の要件変更）のテスト。
# actor だけでは判定しない（エージェントが hatai のトークンで gh を動かすと actor が hatai に
# なることがある）。needs-human の unlabeled について、
# イベント時刻の前 24 時間以内に同じ Issue・PR への日常の判断者本人のコメントがあるかを突き合わせ、
# 無ければ LABEL unbacked（出どころ不明）行を出す。needs-human の解除では Grok Bot 自身の決定の
# コメント（<!-- grokbot-decision -->）を裏付けに数えない（Issue #602）。モック gh の api が
# issues/events と issues/{n}/comments の固定応答を返す。runbook の記述も grep で確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RUNBOOK="$REPO/docs/agents/grokbot-runbook.md"
ROOT="$(mktemp -d)"
WPID=""
trap '[[ -n "${WPID:-}" ]] && kill "$WPID" 2>/dev/null; rm -rf "$ROOT"' EXIT
failures=()

MOCK="$ROOT/mock"
mkdir -p "$ROOT/repo/scripts" "$ROOT/bin" "$MOCK" "$ROOT/state/pelway"

# 本物の conductor-watch.sh と patrol-state-update（書き戻しの共通手順）をコピーした偽リポジトリ（gh は PATH の先頭のモックに差し替える）
cp "$REPO/scripts/conductor-watch.sh" "$ROOT/repo/scripts/"
cp "$REPO/scripts/patrol-state-update" "$ROOT/repo/scripts/"
cat > "$ROOT/bin/gh" <<'EOF'
#!/usr/bin/env bash
# モック: issue list / pr list は空を返す。api は issues/events と issues/{n}/comments に
# $MOCK の JSON を返す。MOCK_EVENTS_FAIL / MOCK_COMMENTS_FAIL があるとき失敗する。
if [[ "$1 $2" == "issue list" || "$1 $2" == "pr list" ]]; then echo '[]'; exit 0; fi
if [[ "$1" == "api" ]]; then
  case "$2" in
    "/repos/hatai/Pelway/issues/events?per_page=100")
      [[ -n "${MOCK_EVENTS_FAIL:-}" ]] && exit 9
      cat "$MOCK/events.json"; exit 0 ;;
    /repos/hatai/Pelway/issues/*/comments*)
      n="${2#/repos/hatai/Pelway/issues/}"; n="${n%%/*}"
      [[ -n "${MOCK_COMMENTS_FAIL:-}" ]] && exit 9
      cat "$MOCK/comments-$n.json"; exit 0 ;;
  esac
fi
exit 9
EOF
chmod +x "$ROOT/bin/gh"

cat > "$ROOT/bin/t3" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "thread list" ]] && echo '[]' && exit 0
exit 9
EOF
chmod +x "$ROOT/bin/t3"

cat > "$ROOT/bin/sleep" <<'EOF'
#!/usr/bin/env bash
# 巡回の周期を縮める。SLEEP_MAX 回目の呼び出しで親（conductor-watch.sh）を終了させ、
# 巡回を規定回数で確定させる。
n=$(( $(cat "$MOCK/sleeps" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$MOCK/sleeps"
if [[ -n "${SLEEP_MAX:-}" ]] && (( n >= SLEEP_MAX )); then
  kill -TERM "$PPID"; exit 0
fi
exec /bin/sleep 0.03
EOF
chmod +x "$ROOT/bin/sleep"

write_policy() { printf '[decision_makers]\ndaily = %s\n' "$1" > "$ROOT/repo/agent-team.policy.toml"; }
write_policy '["hatai"]'
mock_events() { printf '%s\n' "$1" > "$MOCK/events.json"; }
mock_comments() { printf '%s\n' "$2" > "$MOCK/comments-$1.json"; }

# lev <id> <labeled|unlabeled> <label> <actor> <number> <iso時刻> [pr] — issue イベント 1 件の JSON。
# 7 番目に pr を渡すと issue が pull_request を持つ（PR のラベルイベント）。
lev() {
  python3 -I - "$@" <<'EOF'
import json, sys
issue = {"number": int(sys.argv[5])}
if len(sys.argv) > 7 and sys.argv[7] == "pr":
    issue["pull_request"] = {"url": f"https://api.github.com/repos/hatai/Pelway/pulls/{sys.argv[5]}"}
print(json.dumps({"id": int(sys.argv[1]), "event": sys.argv[2],
                  "actor": {"login": sys.argv[4]}, "label": {"name": sys.argv[3]},
                  "issue": issue, "created_at": sys.argv[6]}))
EOF
}

# lc <author> <iso時刻> [本文] [編集の時刻] — issue コメント 1 件の JSON（編集の時刻の既定は作成と同じ＝未編集）
lc() {
  python3 -I - "$@" <<'EOF'
import json, sys
print(json.dumps({"user": {"login": sys.argv[1]}, "created_at": sys.argv[2],
                  "updated_at": sys.argv[4] if len(sys.argv) > 4 else sys.argv[2], **({"body": sys.argv[3]} if len(sys.argv) > 3 else {})}))
EOF
}

jarr() { local out="" x; for x in "$@"; do out+="${out:+,}$x"; done; printf '[%s]' "$out"; }

start_watch() {
  MOCK="$MOCK" SLEEP_MAX="${SLEEP_MAX:-}" MOCK_EVENTS_FAIL="${MOCK_EVENTS_FAIL:-}" \
  MOCK_COMMENTS_FAIL="${MOCK_COMMENTS_FAIL:-}" \
  XDG_STATE_HOME="$ROOT/state" PATH="$ROOT/bin:$PATH" \
  PELWAY_PATROL_STATE="$ROOT/state/pelway/patrol-state.json" \
  PELWAY_BOARD_QUEUE_DIR="$ROOT/queue" PELWAY_BOARD_SNAPSHOT="" \
    bash "$ROOT/repo/scripts/conductor-watch.sh" >>"$ROOT/out.log" 2>&1 &
  WPID=$!
}

# 巡回 n 回（n 回目の処理まで完了）を待って終了する
run_cycles() {
  echo 0 > "$MOCK/sleeps"
  SLEEP_MAX="$1" start_watch
  wait "$WPID" 2>/dev/null; WPID=""
}

check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}

has() { grep -qF -- "$2" "$1"; }
nhas() { ! grep -qF -- "$2" "$1"; }
eq() { [[ "$1" == "$2" ]]; }
# ラベルイベント <id> が処理済み（状態ファイルの label_seen）になっている
event_seen() {
  python3 -I -c 'import json, sys
sys.exit(int(sys.argv[2]) not in json.load(open(sys.argv[1])).get("label_seen", []))' \
    "$ROOT/state/pelway/conductor-watch/state.json" "$1"
}
not_seen() { ! event_seen "$1"; }
has_all() { local f="$1"; shift; local w; for w in "$@"; do grep -qF -- "$w" "$f" || return 1; done; }
sec_has_all() { local s="$1"; shift; local w; for w in "$@"; do grep -qF -- "$w" <<<"$s" || return 1; done; }
sec_lacks() { ! sec_has_all "$@"; }

# 一致した行の後に長い文字列が続いても、照合の途中の書き込みの失敗を「文言が無い」と取り違えない
long_section="$(printf 'needle\n'; head -c 300000 /dev/zero | tr '\0' 'a')"
check "sec_has_all: finds a word followed by a long section" sec_has_all "$long_section" 'needle'
check "sec_has_all: fails when the word is missing" sec_lacks "$long_section" 'needle' 'missing-word'

T0="2026-11-17T01:00:00Z"       # イベントの時刻
T1H="2026-11-17T00:00:00Z"      # 1 時間前（裏付けになる窓の中）
T48H="2026-11-15T01:00:00Z"     # 48 時間前（窓の外）
TAFT="2026-11-17T02:00:00Z"     # イベントの後（裏付けにならない）

# 1. 初回観測は基準化だけ（過去のイベントを遡って報告しない。#188 の遡及処理は対象外）
mock_events "$(jarr "$(lev 1 unlabeled needs-human pelway-dev[bot] 188 "$T0")")"
: > "$ROOT/out.log"
run_cycles 2
check "first observation is baseline (no retroactive report)" nhas "$ROOT/out.log" "LABEL unbacked"

# 2. 旧状態（label_seen 無し）からの更新も基準化だけ（導入時の旧イベントの波を防ぐ）
python3 -I -c 'import json,sys
p = sys.argv[1]; d = json.load(open(p)); d.pop("label_seen", None)
json.dump(d, open(p, "w"))' "$ROOT/state/pelway/conductor-watch/state.json"
: > "$ROOT/out.log"
run_cycles 2
check "upgrade from old state is baseline too" nhas "$ROOT/out.log" "LABEL unbacked"

# 3. needs-human の解除: 解除時刻の前 24 時間以内に hatai 本人のコメントがあれば沈黙、無ければ警告行
: > "$ROOT/out.log"
mock_comments 188 "[]"
mock_comments 190 "$(jarr "$(lc hatai "$T1H")")"
mock_events "$(jarr \
  "$(lev 10 unlabeled needs-human pelway-dev[bot] 188 "$T0")" \
  "$(lev 11 unlabeled needs-human hatai 190 "$T0")")"
run_cycles 2
check "needs-human removal without hatai comment warns as unbacked" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #188 at=$T0 by=pelway-dev[bot]"
check "needs-human removal with hatai comment is silent" nhas "$ROOT/out.log" "#190"

# 4. 窓の外・イベントの後の hatai コメントは裏付けにならない
: > "$ROOT/out.log"
mock_comments 194 "$(jarr "$(lc hatai "$T48H")")"
mock_comments 195 "$(jarr "$(lc hatai "$TAFT")")"
mock_events "$(jarr \
  "$(lev 20 unlabeled needs-human pelway-dev[bot] 194 "$T0")" \
  "$(lev 21 unlabeled needs-human pelway-dev[bot] 195 "$T0")")"
run_cycles 2
check "comment older than window does not back" has "$ROOT/out.log" "issue #194 at=$T0"
check "comment after the event does not back" has "$ROOT/out.log" "issue #195 at=$T0"

# 4b. 見張り自身の格上げのコメントは、判断者と同じ名義でも裏付けにならない
: > "$ROOT/out.log"
mock_comments 196 "$(jarr "$(lc hatai "$T1H" $'<!-- conductor-watch-escalation -->\n@hatai 替えました。')")"
mock_events "$(jarr "$(lev 22 unlabeled needs-human hatai 196 "$T0")")"
run_cycles 2
check "the watcher's own escalation comment does not back" has "$ROOT/out.log" "issue #196 at=$T0"

# 5. automerge ラベルは検査しない（キューへの投入に使わないため、裏付けの無い付け外しでも沈黙する）
: > "$ROOT/out.log"
mock_comments 391 "[]"
mock_events "$(jarr \
  "$(lev 30 labeled automerge stranger 391 "$T0" pr)" \
  "$(lev 31 unlabeled automerge stranger 391 "$T0" pr)")"
run_cycles 2
check "automerge label is not checked" nhas "$ROOT/out.log" "LABEL unbacked"

# 6. needs-human の付与（labeled）は検査しない（エスカレーションでの付与は日常的）
: > "$ROOT/out.log"
mock_events "$(jarr "$(lev 40 labeled needs-human pelway-dev[bot] 191 "$T0")")"
run_cycles 2
check "labeled needs-human is not checked" nhas "$ROOT/out.log" "LABEL unbacked"

# 7. 同じイベントは 2 度報告しない
: > "$ROOT/out.log"
mock_comments 192 "[]"
mock_events "$(jarr "$(lev 41 unlabeled needs-human rogue 192 "$T0")")"
run_cycles 2
check "new violation in window reported" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #192 at=$T0 by=rogue"
check "warning emitted exactly once" eq "$(grep -c 'LABEL unbacked' "$ROOT/out.log")" "1"
run_cycles 2
check "no duplicate after refetch" eq "$(grep -c 'LABEL unbacked' "$ROOT/out.log")" "1"

# 8. comments の取得失敗は判定を翌巡回に延期（誤報しない）。回復後は 1 度だけ報告
mock_comments 193 "[]"
mock_events "$(jarr "$(lev 50 unlabeled needs-human rogue 193 "$T0")")"
: > "$ROOT/out.log"
MOCK_COMMENTS_FAIL=1 run_cycles 2
check "failed comments fetch defers judgment" nhas "$ROOT/out.log" "#193"
check "no traceback on comments fetch failure" nhas "$ROOT/out.log" "Traceback"
# MOCK_COMMENTS_FAIL=x の前置代入は関数実行中だけ有効なので、素の run_cycles で復帰する
run_cycles 2
check "deferred violation reported after recovery" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #193 at=$T0 by=rogue"
check "recovered violation reported once" eq "$(grep -c 'LABEL unbacked' "$ROOT/out.log")" "1"

# 9. events の取得失敗は警告無し・クラッシュ無し
mock_events "$(jarr "$(lev 60 unlabeled needs-human rogue 196 "$T0")")"
: > "$ROOT/out.log"
MOCK_EVENTS_FAIL=1 run_cycles 2
check "failed events fetch emits no warning" nhas "$ROOT/out.log" "#196"
check "no traceback on events fetch failure" nhas "$ROOT/out.log" "Traceback"

# 10. needs-human の解除では、hatai の名義でも Grok Bot 自身の決定のコメント（<!-- grokbot-decision -->）を裏付けに数えない。
# 人間の判断の記録（<!-- grokbot-human-decision -->）と目印の無い hatai のコメントは数える。
DEC=$'<!-- grokbot-decision -->\n決定: 範囲を縮めて続ける'
HUM=$'<!-- grokbot-human-decision -->\nhatai「続けてよい」（09:50 JST）'
mock_comments 501 "$(jarr "$(lc hatai "$T1H" "$DEC")" "$(lc hatai "$T1H" "$DEC")")"
mock_comments 502 "$(jarr "$(lc hatai "$T1H" "$HUM")")"
mock_comments 503 "$(jarr "$(lc hatai "$T1H" "$DEC")" "$(lc hatai "$T1H" "外してよい")")"
mock_events "$(jarr \
  "$(lev 70 unlabeled needs-human hatai 501 "$T0")" \
  "$(lev 71 unlabeled needs-human hatai 502 "$T0")" \
  "$(lev 72 unlabeled needs-human hatai 503 "$T0")")"
: > "$ROOT/out.log"
run_cycles 2
check "needs-human removal backed only by grokbot-decision comments is unbacked (exact line)" \
  eq "$(grep '^LABEL ' "$ROOT/out.log")" "LABEL unbacked unlabeled needs-human issue #501 at=$T0 by=hatai"
check "grokbot-human-decision comment backs needs-human removal" nhas "$ROOT/out.log" "#502"
check "unmarked hatai comment still backs needs-human removal" nhas "$ROOT/out.log" "#503"

# 10b. runbook 7 のエスカレーションの定型コメントは、目印が無くても裏付けにしない。
# 目印付きのエスカレーションも同じく除く。人間の短い決定や、別の通常の指示が残る場合は裏付けに数える。
ESC507=$'停滞を検出しました。\n\nチームのおすすめ: このスレッドの stuck run を中断し、レビュー再委託へ進めることです。\nほかの案: T3 の回復を待つ案がありますが、レビューが止まります。\n\nスレッド: [実装 #507](t3-thread://example)'
MARKED510=$'<!-- grokbot-escalation -->\n停滞を検出しました。\n\nチームのおすすめ: このスレッドの stuck run を中断し、レビュー再委託へ進めることです。\nほかの案: T3 の回復を待つ案がありますが、レビューが止まります。\n\nスレッド: [実装 #510](t3-thread://example)'
HUMDEC=$'hatai の判断: チームのおすすめで進める。'
# 実際に投稿された目印の無いエスカレーション（#460#issuecomment-8118743908）の形。
# 見出しは太字で、スレッドのリンクは「起きたこと」の行の中にある。
BOLDESC=$'- **起きたこと**: 実装スレッド（[実装 #511](t3-thread://example)）はレビューと修正まで完了しました。\n- **hatai に決めてほしいこと**: 添付の件数の上限値。\n  - **チームのおすすめ**: **10 件**。通常利用を妨げず待ち時間を抑えられます。\n  - **ほかの案**: 上限を入れずに先行マージする案があります。'
# 実際に投稿された目印の無いエスカレーション（#1338#issuecomment-8000501682）の形。
# 見出しは「おすすめ」だけで、スレッドは https の行にある。
SHORTESC=$'決めてほしいこと: 未署名のまま認め、QA を起動してよいか。\n\nおすすめ: 未署名のまま認め、QA を起動する。履歴の書き換えを避けるためです。\n\nほかの案:\n- 署名し直すために履歴を書き換える。\n- QA を起動せず止める。\n\n実装スレッド: https://app.t3.codes/threads/example'
mock_comments 507 "$(jarr "$(lc hatai "$T1H" "$ESC507")")"
mock_comments 508 "$(jarr "$(lc hatai "$T1H" "$ESC507")" "$(lc hatai "$T1H" "外してよい")")"
mock_comments 509 "$(jarr "$(lc hatai "$T1H" "$HUMDEC")")"
mock_comments 510 "$(jarr "$(lc hatai "$T1H" "$MARKED510")")"
mock_comments 511 "$(jarr "$(lc hatai "$T1H" "$BOLDESC")")"
mock_comments 512 "$(jarr "$(lc hatai "$T1H" "$SHORTESC")")"
mock_events "$(jarr \
  "$(lev 82 unlabeled needs-human hatai 507 "$T0")" \
  "$(lev 83 unlabeled needs-human hatai 508 "$T0")" \
  "$(lev 84 unlabeled needs-human hatai 509 "$T0")" \
  "$(lev 85 unlabeled needs-human hatai 510 "$T0")" \
  "$(lev 86 unlabeled needs-human hatai 511 "$T0")" \
  "$(lev 87 unlabeled needs-human hatai 512 "$T0")")"
: > "$ROOT/out.log"
run_cycles 2
check "runbook escalation-shaped comment does not back needs-human removal" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #507 at=$T0 by=hatai"
check "marked grokbot escalation does not back needs-human removal" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #510 at=$T0 by=hatai"
check "ordinary human comment next to escalation-shaped comment backs" nhas "$ROOT/out.log" "#508"
check "ordinary-human-backed removal next to escalation is judged, not deferred" event_seen 83
check "short human decision mentioning the recommendation backs" nhas "$ROOT/out.log" "#509"
check "short human decision removal is judged, not deferred" event_seen 84
check "bold nested escalation from real comment does not back" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #511 at=$T0 by=hatai"
check "short-label escalation from real comment does not back" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #512 at=$T0 by=hatai"

WAIT505=$'<!-- human-wait pr=505 head=1111111111111111111111111111111111111111 label=pr since=2026-11-17T00:00:00+09:00 --> 判断待ち: 解除してよいか'
WAIT506=$'<!-- human-wait pr=506 head=1111111111111111111111111111111111111111 label=pr since=2026-11-17T00:00:00+09:00 --> 判断待ち: 解除してよいか'
mock_comments 505 "$(jarr "$(lc hatai "$T1H" "$WAIT505")")"
mock_comments 506 "$(jarr "$(lc hatai "$T1H" "$WAIT506")" "$(lc hatai "$T1H" "$HUM")")"
mock_events "$(jarr \
  "$(lev 80 unlabeled needs-human hatai 505 "$T0" pr)" \
  "$(lev 81 unlabeled needs-human hatai 506 "$T0" pr)")"
: > "$ROOT/out.log"
run_cycles 2
check "needs-human removal backed only by human-wait record is unbacked" \
  has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human PR #505 at=$T0 by=hatai"
check "human decision distinguishes needs-human removal from human-wait-only case" nhas "$ROOT/out.log" "#506"
# 警告が無いだけでは、コメントの取得に失敗して判定を次の巡回へ回した場合と区別できない
check "human-decision-backed removal is judged, not deferred" event_seen 81

# 10c. 1 行目が <!-- で始まる機械の記録（手順に未定義の印も含む）と /trunk merge だけのコメントは裏付けにしない（Issue #1827）。
# 例外は 1 行目が <!-- grokbot-human-decision --> で始まる人間の判断の記録だけ。
rec_n=520 rec_events=()
declare -A rec_names rec_want
record_case() {  # <名前> <backs|unbacked> <コメントの JSON の配列>
  rec_n=$((rec_n + 1))
  rec_names[$rec_n]="$1" rec_want[$rec_n]="$2"
  mock_comments "$rec_n" "$3"
  rec_events+=("$(lev "$rec_n" unlabeled needs-human hatai "$rec_n" "$T0")")
}
ASSIGN=$'<!-- conductor-assign issue=1 -->\n新規実装を割り当てます。'
one() { jarr "$(lc hatai "$T1H" "$1")"; }
record_case "conductor-assign record" unbacked "$(one "$ASSIGN")"
record_case "claim record" unbacked "$(one $'<!-- claim branch=agent/1-x -->\n着手: claude')"
record_case "implementer-record" unbacked "$(one $'<!-- implementer-record issue=1 round=1 -->\n## 実装者メモ')"
record_case "ai-review record" unbacked "$(one $'<!-- ai-review round=1 -->\n指摘なし')"
record_case "record with an undefined mark" unbacked "$(one $'<!-- some-new-record -->\n記録')"
record_case "record quoting the human-decision mark below line 1" unbacked "$(one "$ASSIGN"$'\n<!-- grokbot-human-decision -->')"
record_case "bare /trunk merge" unbacked "$(one '/trunk merge')"
record_case "bare /trunk merge with surrounding whitespace" unbacked "$(one $'/trunk merge\r\n')"
record_case "human-decision record" backs "$(one "$HUM")"
record_case "unmarked instruction next to records" backs \
  "$(jarr "$(lc hatai "$T1H" "$ASSIGN")" "$(lc hatai "$T1H" "/trunk merge")" "$(lc hatai "$T1H" "外してよい")")"
record_case "instruction mentioning a mark and /trunk merge in its text" backs \
  "$(one $'外してよい。その後 /trunk merge で入れる。\n<!-- 補足 -->')"
mock_events "$(jarr "${rec_events[@]}")"
: > "$ROOT/out.log"
run_cycles 2
for n in $(printf '%s\n' "${!rec_names[@]}" | sort -n); do
  if [[ "${rec_want[$n]}" == backs ]]; then
    check "${rec_names[$n]} backs" nhas "$ROOT/out.log" "#$n"
    check "${rec_names[$n]}: removal is judged, not deferred" event_seen "$n"
  else
    check "${rec_names[$n]} does not back" has "$ROOT/out.log" "issue #$n at=$T0 by=hatai"
  fi
done

# 11. 日常の判断者（agent-team.policy.toml の [decision_makers].daily）だけが裏付けになる（Issue #1478）
write_policy '["hatai", "second"]'
mock_comments 601 "$(jarr "$(lc second "$T1H" "外してよい")")"
mock_comments 602 "$(jarr "$(lc stranger "$T1H" "外してよい")")"
mock_comments 603 "$(jarr "$(lc second "$T1H" "$DEC")")"
mock_comments 604 "$(jarr "$(lc second "$T1H" "$WAIT505")")"
mock_events "$(jarr \
  "$(lev 90 unlabeled needs-human second 601 "$T0")" \
  "$(lev 91 unlabeled needs-human stranger 602 "$T0")" \
  "$(lev 92 unlabeled needs-human second 603 "$T0")" \
  "$(lev 93 unlabeled needs-human second 604 "$T0")")"
: > "$ROOT/out.log"
run_cycles 2
check "comment by a listed login other than hatai backs" nhas "$ROOT/out.log" "#601"
check "listed-login-backed removal is judged, not deferred" event_seen 90
check "comment by an unlisted login does not back" has "$ROOT/out.log" "issue #602 at=$T0"
check "grokbot-decision under a listed login does not back" has "$ROOT/out.log" "issue #603 at=$T0"
check "human-wait record under a listed login does not back" has "$ROOT/out.log" "issue #604 at=$T0"

# 11b. 作成後に編集されたコメントは裏付けに数えない。未編集のコメントが別にあれば数える（Issue #1484）
mock_comments 606 "$(jarr "$(lc hatai "$T1H" "外してよい" "$T0")")"
mock_comments 607 "$(jarr "$(lc hatai "$T1H" "外してよい" "$T0")" "$(lc hatai "$T1H" "外してよい")")"
mock_events "$(jarr "$(lev 95 unlabeled needs-human hatai 606 "$T0")" "$(lev 96 unlabeled needs-human hatai 607 "$T0")")"
: > "$ROOT/out.log"
run_cycles 2
check "edited comment does not back" has "$ROOT/out.log" "issue #606 at=$T0"
check "unedited comment next to an edited one backs" nhas "$ROOT/out.log" "#607"
check "removal backed by the unedited comment is judged, not deferred" event_seen 96

# 12. 日常の判断者が読めない間は判定を延期して 1 回だけ知らせ、読めるようになったら判定する
mock_comments 605 "[]"
mock_events "$(jarr "$(lev 94 unlabeled needs-human rogue 605 "$T0")")"
for broken in missing empty malformed; do
  case "$broken" in
    missing) rm -f "$ROOT/repo/agent-team.policy.toml" ;;
    empty) write_policy '[]' ;;
    malformed) write_policy '[' ;;
  esac
  [[ "$broken" == missing ]] && : > "$ROOT/out.log"
  run_cycles 2
  check "unreadable deciders ($broken) defer judgment" nhas "$ROOT/out.log" "#605"
  check "unreadable deciders ($broken) keep the event unprocessed" not_seen 94
done
check "unreadable deciders are reported once" eq "$(grep -c '^LABEL deciders unreadable$' "$ROOT/out.log")" "1"
check "no traceback on unreadable deciders" nhas "$ROOT/out.log" "Traceback"
write_policy '["hatai"]'
run_cycles 2
check "deciders recovery is reported" has "$ROOT/out.log" "LABEL deciders recovered"
check "deferred removal is judged after deciders recover" has "$ROOT/out.log" "LABEL unbacked unlabeled needs-human issue #605 at=$T0 by=rogue"

# 呼び出し元のキュー（本物の場所と同じ渡し方）に置いた要求は、試験の巡回に取られない（Issue #1386）。
OUTER_QUEUE="$ROOT/outer-queue"
mkdir -p "$OUTER_QUEUE"
echo '{"probe": true}' > "$OUTER_QUEUE/probe.json"
PELWAY_BOARD_QUEUE_DIR="$OUTER_QUEUE" run_cycles 2
check "a caller's board queue is not drained by the test watcher" \
  eq "$(ls "$OUTER_QUEUE")" "probe.json"

# --- runbook の記述（Issue #405 の受け入れ条件と 2026-11-17 の要件変更） ---

check "runbook: permission table limits needs-human removal to decision-makers" \
  has_all "$RUNBOOK" '`needs-human` を外すのは日常の判断者（`AGENTS.md`「Hard rules」の「Agent workflow」）のみ' '指揮役は Grok Bot 経由で解除を依頼する'
check "runbook: resume procedure waits for a decision-maker's removal" \
  has "$RUNBOOK" '日常の判断者が `needs-human` を外すのを待つ'
check "runbook: resume procedure no longer removes the label itself" \
  nhas "$RUNBOOK" '`needs-human` を外す（戻り先は使わない）'
check "runbook: cross-check does not trust actor alone" \
  has "$RUNBOOK" 'actor だけでは判定しない'
check "runbook: unbacked label ops are reported" \
  has_all "$RUNBOOK" 'LABEL unbacked' '出どころ不明'
check "runbook: patrol cross-checks conductor and T3 records" \
  has "$RUNBOOK" '指揮役と T3 スレッドの操作記録'
# 除外の文は 3 箇所（検査の決まり・LABEL unbacked の分類手順・判断待ち記録の節）のそれぞれに要る。
# ファイル全体を見ると 1 箇所が消えても通るので、箇所ごとに取り出して見る。
wait_not_backing='1 行目が `<!-- human-wait` の判断待ち記録'
backing_rule="$(grep '^ラベル操作の裏付け検査: ' "$RUNBOOK")"
unbacked_triage="$(grep '^- `LABEL unbacked` の行は' "$RUNBOOK")"
wait_section="$(awk '/^### PR の判断待ち記録/{f=1;next} /^##/{f=0} f' "$RUNBOOK")"
check "runbook: backing rule excludes human-wait records" \
  sec_has_all "$backing_rule" "$wait_not_backing" '`needs-human` の解除の裏付けにしない'
check "runbook: LABEL unbacked triage excludes human-wait records" \
  sec_has_all "$unbacked_triage" "$wait_not_backing" '`needs-human` の解除の裏付けにしない'
check "runbook: wait record section excludes human-wait records" \
  sec_has_all "$wait_section" "$wait_not_backing" '`needs-human` の解除の裏付けにしない'
check "runbook: backing rule excludes grokbot escalations" \
  sec_has_all "$backing_rule" '`<!-- grokbot-escalation -->`' 'おすすめ・ほかの案の見出しとスレッドのリンク'
check "runbook: LABEL unbacked triage excludes grokbot escalations" \
  sec_has_all "$unbacked_triage" '`<!-- grokbot-escalation -->`' 'おすすめ・ほかの案の見出しとスレッドのリンク'
for section in backing_rule unbacked_triage; do
  check "runbook: $section excludes machine records and bare /trunk merge" \
    sec_has_all "${!section}" '1 行目が `<!--` で始まるコメント' '本文が `/trunk merge` だけのコメント' \
    '1 行目が `<!-- grokbot-human-decision -->` で始まる人間の判断の記録'
done
check "runbook: escalation comments carry a grokbot marker" \
  has "$RUNBOOK" '1 行目は `<!-- grokbot-escalation -->` とし'
check "runbook: wait resolution uses the actually labeled target" \
  has_all "$RUNBOOK" '記録の `label` が示す、その待ちで実際に `needs-human` を付けた対象' '`label=issue` なら紐づく Issue の、`label=pr` なら PR の `needs-human` のラベル履歴'
if ((${#failures[@]})); then
  printf '\n%d failed\n' "${#failures[@]}"
  exit 1
fi
printf '\nall passed\n'
