#!/usr/bin/env bash
# scripts/review-extract のテスト（Issue #985）。偽の scripts/agent-gh が返す固定の GitHub API 応答で、
# 対象期間の PR の選択、レビュー本文からの指摘の抽出、ラウンドへの割り付け、後のラウンドの
# 取り下げ・反論受入の判定、QA 合否、同じ入力に対する出力のバイト一致を確かめる。
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
failures=()

TOOL="$REPO/scripts/review-extract"
FAKE="$ROOT/repo"
FIXTURE="$ROOT/fixture"
mkdir -p "$FAKE/scripts" "$FIXTURE"
cp "$TOOL" "$FAKE/scripts/" 2>/dev/null || true

python3 - "$FIXTURE" <<'PY'
import json
import pathlib
import sys
root = pathlib.Path(sys.argv[1])
def write(name, value):
    (root / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
def pull(number, updated, body="", merged=None, title=None, created=None, branch=None):
    return {"number": number, "html_url": f"https://github.com/hatai/Pelway/pull/{number}", "updated_at": updated, "state": "closed",
            "created_at": created or "2026-11-01T00:00:00Z", "head": {"ref": branch or f"agent/test-{number}", "sha": "0" * 40},
            "body": body, "merged_at": merged, "title": title or f"PR {number}", "merge_commit_sha": (f"{number:040x}" if merged else None)}
def review(number, rid, user, state, submitted, commit, body, linked=True):
    item = {"id": rid, "user": user, "state": state, "submitted_at": submitted, "commit_id": commit, "body": body}
    if linked:
        item["html_url"] = f"https://github.com/hatai/Pelway/pull/{number}#pullrequestreview-{rid}"
    return item
def comment(number, cid, user, created, body, updated=None):
    return {"id": cid, "user": user, "created_at": created, "updated_at": updated or created,
            "html_url": f"https://github.com/hatai/Pelway/pull/{number}#issuecomment-{cid}", "body": body}
REVIEW_BOT = {"login": "pelway-review[bot]", "type": "Bot"}
DEV_BOT = {"login": "pelway-dev[bot]", "type": "Bot"}
QA_BOT = {"login": "pelway-qa[bot]", "type": "Bot"}
def workflow_run(rid, created, branch, sha):
    return {"id": rid, "created_at": created, "head_branch": branch, "head_sha": sha,
            "html_url": f"https://github.com/hatai/Pelway/actions/runs/{rid}"}
write("verify-runs.json", {"total_count": 7, "workflow_runs": [
    workflow_run(6001, "2026-11-10T09:00:05Z", "agent/123-test", "a" * 40),
    workflow_run(6002, "2026-11-10T11:00:05Z", "agent/123-test", "b" * 40),
    workflow_run(6003, "2026-11-10T12:00:05Z", "agent/123-test", "b" * 40),
    workflow_run(6004, "2026-11-15T09:30:05Z", "agent/123-test", "c" * 40),
    workflow_run(6005, "2026-11-15T10:30:05Z", "agent/other", "d" * 40),
    workflow_run(6010, "2026-11-01T00:10:00Z", "agent/test-125", "e" * 40),
    workflow_run(6011, "2026-11-01T01:00:00Z", "agent/test-125", "f" * 40),
]})
notify_sync = workflow_run(7004, "2026-11-15T09:30:04Z", "agent/123-test", "c" * 40)
notify_sync["display_title"] = "notify #123 synchronize"
write("notify-runs.json", {"total_count": 1, "workflow_runs": [notify_sync]})
write("pulls.json", [
    pull(123, "2026-11-20T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/123-test"), pull(124, "2026-11-19T12:00:00Z"), pull(125, "2026-11-18T12:00:00Z"),
    pull(126, "2026-10-15T12:00:00Z"), pull(126, "2026-11-17T12:00:00Z"), pull(127, "2026-11-17T12:00:00Z"),
    pull(128, "2026-11-16T12:00:00Z"), pull(122, "2026-10-31T12:00:00Z"), pull(129, "2026-11-17T12:00:00Z"),
    pull(130, "2026-11-17T12:00:00Z"), pull(131, "2026-11-17T12:00:00Z"), pull(132, "2026-11-17T12:00:00Z"), pull(133, "2026-11-17T12:00:00Z"), pull(134, "2026-11-17T12:00:00Z"),
    pull(135, "2026-11-17T12:00:00Z", body="## 概要\n\nPart of #710\n\n- `docs/worklogs/bugs/legacy-assignment-rows/report.md` を追加", merged="2026-11-17T13:00:00Z", title="調査報告: 旧記録の割り当て行"),
    pull(136, "2026-11-17T12:00:00Z", body="Part of #711\n\n- `docs/worklogs/bugs/old-report/report.md` を追加", merged="2026-10-31T13:00:00Z", title="調査報告: 期間外"),
    pull(137, "2026-11-17T12:00:00Z", body="Part of #712\n\n- `docs/research/not-a-bug.md` を追加", merged="2026-11-17T13:00:00Z", title="調査報告: バグではない"),
    pull(138, "2026-11-17T12:00:00Z", body="Part of #713\n\n調査報告は `docs/worklogs/bugs/mentioned-only/report.md`", merged="2026-11-17T13:00:00Z", title="修正: 言及だけ"),
    pull(139, "2026-11-17T12:00:00Z", body="Part of #714\n\n記録の置き場は `docs/worklogs/bugs/<slug>/report.md`", merged="2026-11-17T13:00:00Z", title="手順: 雛形の言及"),
    pull(140, "2026-11-17T12:00:00Z", body="Part of #715\n\n`docs/worklogs/bugs/legacy-assignment-rows/report.md` を更新", merged="2026-11-17T13:00:00Z", title="修正: 既存報告の更新"),
    pull(141, "2026-11-17T12:00:00Z", body="調査報告だけを追加", merged="2026-11-17T13:00:00Z", title="調査報告: パスを本文に書かない"),
    pull(142, "2026-11-17T12:00:00Z", body="修正と調査記録を含む", merged="2026-11-17T13:00:00Z", title="修正: 見張りの停止"),
])
review_round1 = "Verdict: request-changes\nReviewed: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n\n## must-fix\n- scripts/foo.sh:12 抽出スクリプトが無い。直し方: scripts/review-extract を足す\n- docs/agents/review-finding-classes.md:1 分類表が無い。直し方: 正本を足す\n\n## 別 Issue\n- scripts/foo.sh:30 週次集計は別 Issue に回す\n\n## nit\n- scripts/foo.sh:20 出力の並びをそろえる\n\n## 検査（PR のチェック）\n- mise run verify: pass\n- pr-size: pass\n\n<!-- reviewer-version: instructions=bad action=bad model=bad taxonomy=bad -->\n<!-- reviewer-version: instructions=0123456789abcdef0123456789abcdef01234567 action=none model=gpt-6.1-terra taxonomy=1 -->\nReviewer: agent=codex model=gpt-6.1-terra effort=low run=7001\n"
review_round2 = "Verdict: approve\nReviewed: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n\n## must-fix\n- なし\n\n## nit\n- なし\n\n<!-- reviewer-version: instructions=stale action=stale model=stale taxonomy=stale -->\n## 後の確認\n- scripts/foo.sh:12 撤回: 指摘の前提だった配置の読み違いが分かった\n- docs/agents/review-finding-classes.md:1 反論受入: 実装側の根拠を確認した\n\nReviewer: agent=codex model=gpt-6.1-terra effort=high run=7002\n"
review_cross_agent = "Verdict: approve\nReviewed: " + "a" * 40 + "\n\n## 後の確認\n- scripts/foo.sh:30 撤回: 別担当の確認\n\nReviewer: agent=claude model=claude-opus-5-5 effort=high run=7003\n"
round3_body = "Verdict: request-changes\nReviewed: " + "c" * 40 + "\n\n## must-fix\n- scripts/foo.sh:12 同じ位置に再び指摘\n\nReviewer: agent=codex model=gpt-6.1-terra effort=high run=7005\n"
late_body = "Verdict: request-changes\nReviewed: " + "a" * 40 + "\n\n## must-fix\n- scripts/foo.sh:12 遅着の指摘\n\nReviewer: agent=codex model=gpt-6.1-terra effort=high run=7006\n"
write("reviews-123.json", [
    review(123, 501, REVIEW_BOT, "CHANGES_REQUESTED", "2026-11-10T10:00:00Z", "a" * 40, review_round1),
    review(123, 504, REVIEW_BOT, "CHANGES_REQUESTED", "2026-11-15T13:00:00Z", "a" * 40, late_body),
    review(123, 502, REVIEW_BOT, "APPROVED", "2026-11-15T10:00:00Z", "b" * 40, review_round2),
    review(123, 503, REVIEW_BOT, "APPROVED", "2026-11-15T11:00:00Z", "b" * 40, review_cross_agent),
    review(123, 505, REVIEW_BOT, "CHANGES_REQUESTED", "2026-11-16T10:00:00Z", "c" * 40, round3_body),
])
write("reviews-124.json", [
    review(124, 601, {"login": "coderabbitai[bot]", "type": "Bot"}, "COMMENTED", "2026-11-19T10:00:00Z", "c" * 40, "external review"),
])
write("reviews-125.json", [
    review(125, 701, REVIEW_BOT, "APPROVED", "2026-11-18T10:00:00Z", "d" * 40,
           "Verdict: approve\\nReviewed: " + "d" * 40 + "\\n\\n## must-fix\\n- scripts/legacy.sh:1 \\u65e7\\u5f62\\u5f0f\\u306e\\u6307\\u6458\\ud83d\\ude00\\ud83d\\n", linked=False),
    review(125, 702, REVIEW_BOT, "APPROVED", "2026-11-19T10:00:00Z", "e" * 40,
           "Verdict: approve\nReviewed: " + "e" * 40 + "\n\n## 後の確認\n- scripts/legacy.sh:1 撤回: 確認した\n"),
])
dup_r1 = "Verdict: request-changes\nReviewed: " + "g" * 40 + "\n\n## must-fix\n- scripts/dup.sh:5 一つ目の指摘\n- scripts/dup.sh:5 二つ目の指摘\n\nReviewer: agent=codex model=gpt-6.1-terra effort=low run=8001\n"
dup_r2 = "Verdict: approve\nReviewed: " + "h" * 40 + "\n\n## 後の確認\n- scripts/dup.sh:5 撤回: 確認した\n\nReviewer: agent=codex model=gpt-6.1-terra effort=high run=8002\n"
write("reviews-128.json", [
    review(128, 910, REVIEW_BOT, "CHANGES_REQUESTED", "2026-11-12T10:00:00Z", "g" * 40, dup_r1),
    review(128, 911, REVIEW_BOT, "APPROVED", "2026-11-15T10:00:00Z", "h" * 40, dup_r2),
])
write("comments-128.json", [])
def summary(number, verdict, mustfix):
    return f"### review round {number}\nReviewer: agent=codex model=gpt-6.1-terra effort=low\nverdict: {verdict}\nmust-fix: {mustfix}\n別 Issue: なし\n"
round1 = summary(1, "request-changes（must-fix 2）", "抽出スクリプトと分類表を足した")
round2 = summary(2, "approve", "なし")
qa_pass = "QA: pass\nsha: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\nrun: https://github.com/hatai/Pelway/actions/runs/12345\n\n- 必須チェック: pass\n- 受け入れ条件: pass\n- 確かめ方を弱める変更: なし\n"
def vb(state, sha, inner, agent, run):
    return "Verdict: " + state + "\nReviewed: " + sha + "\n\n" + inner + "\nReviewer: agent=" + agent + " run=" + run + "\n"
def std(pr, rid, bodies):
    # (state, sha, inner, agent, run, submitted)。ラウンドサマリーは 10/15/16 日の 12 時
    shas = [round1, round2, "### review round 3\nReviewer: agent=codex\nverdict: approve\nmust-fix: なし\n別 Issue: なし\n"]
    write(f"reviews-{pr}.json", [review(pr, rid + i, REVIEW_BOT, b[0], b[5], b[1], vb(b[0], b[1], b[2], b[3], b[4])) for i, b in enumerate(bodies)])
    write(f"comments-{pr}.json", [comment(pr, rid + 100 + i, DEV_BOT, day + "T12:00:00Z", shas[i]) for i, day in enumerate(["2026-11-10", "2026-11-15", "2026-11-16"][:len(shas)])])
CX = "codex model=gpt-6.2-sol effort=xhigh"
CL = "claude model=claude-opus-5-5 effort=xhigh"
T1, T2, T3 = "2026-11-10T10:00:00Z", "2026-11-15T10:00:00Z", "2026-11-16T10:00:00Z"
write("reviews-126.json", [])
write("reviews-127.json", [
    review(127, 900, REVIEW_BOT, "CHANGES_REQUESTED", "2026-11-17T07:30:00Z", "e" * 40,
           "Verdict: request-changes\nReviewed: " + "e" * 40 + "\n\nReviewer: agent=codex model=gpt-6.1-terra effort=low run=9000\n"),
    review(127, 901, REVIEW_BOT, "APPROVED", "2026-11-17T10:00:00Z", "e" * 40,
           "Verdict: approve\nReviewed: " + "e" * 40 + "\n\nReviewer: agent=codex model=gpt-6.1-terra effort=low run=9001\n"),
    review(127, 902, REVIEW_BOT, "APPROVED", "2026-11-17T10:30:00Z", "f" * 40,
           "Verdict: approve\nReviewed: " + "f" * 40 + "\n\nReviewer: agent=codex model=gpt-6.1-terra effort=low run=9002\n"),
])
write("comments-123.json", [
    comment(123, 801, DEV_BOT, "2026-11-10T12:00:00Z", round1),
    comment(123, 802, DEV_BOT, "2026-11-15T12:00:00Z", round2),
    comment(123, 806, DEV_BOT, "2026-11-16T12:00:00Z", "### review round 3\nReviewer: agent=codex model=gpt-6.1-terra effort=high\nverdict: request-changes（must-fix 1）\nmust-fix: 同じ位置の指摘を再確認\n別 Issue: なし\n"),
    comment(123, 803, QA_BOT, "2026-11-15T13:00:00Z", qa_pass),
    comment(123, 804, QA_BOT, "2026-11-15T14:00:00Z", "QA: fail\nsha: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\nrun: https://github.com/hatai/Pelway/actions/runs/99999\n", updated="2026-11-15T14:30:00Z"),
    comment(123, 805, {"login": "hatai", "type": "User"}, "2026-11-15T15:00:00Z", "QA: fail\nsha: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\nrun: https://github.com/hatai/Pelway/actions/runs/88888\n"),
])
write("comments-124.json", [])
write("comments-125.json", [])
write("comments-126.json", [
    comment(126, 901, QA_BOT, "2026-11-17T11:00:00Z", "QA: fail\nsha: eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\nrun: https://github.com/hatai/Pelway/actions/runs/12601\n"),
])
std(129, 950, [
    ("CHANGES_REQUESTED", "i" * 40, "## must-fix\n- scripts/led.sh:7 台帳の指摘\n- [残る] scripts/led.sh:9 残る指摘\n\n", CX, "9101", T1),
    ("APPROVED", "j" * 40, "## 撤回した指摘\n- scripts/led.sh:7 台帳の指摘（反論による、撤回した round 2）。根拠を確認した\n- scripts/led.sh:7 台帳の指摘（hatai の決定、撤回した round 2）。https://example.com/1\n\n", CX, "9102", T2),
    ("APPROVED", "k" * 40, "## 撤回した指摘\n- scripts/led.sh:7 台帳の指摘（反論による、撤回した round 2）。根拠を確認した\n\n", CX, "9103", T3),
])
std(130, 960, [
    ("CHANGES_REQUESTED", "l" * 40, "## must-fix\n- scripts/x.sh:1 両担当の指摘\n- scripts/z.sh:3 甲の問題\n\n", CX, "9201", T1),
    ("CHANGES_REQUESTED", "l" * 40, "## must-fix\n- scripts/x.sh:1 両担当の指摘\n- scripts/y.sh:2 保留の指摘\n- scripts/z.sh:3 乙の問題\n\n", CL, "9202", "2026-11-10T11:00:00Z"),
    ("APPROVED", "m" * 40, "## 撤回した指摘\n- scripts/x.sh:1 両担当の指摘（再判定による、撤回した round 2）。誤りだった\n- scripts/z.sh:3 甲の問題（再判定による、撤回した round 2）。誤りだった\n\n", CX, "9203", T2),
    ("APPROVED", "n" * 40, "## 撤回した指摘\n- scripts/x.sh:1 両担当の指摘（再判定による、撤回した round 2）。誤りだった\n- scripts/y.sh:2 保留の指摘（再判定による、撤回した round 2）。後追い\n\n", CL, "9204", T3),
    ("APPROVED", "m" * 40, "## 撤回した指摘\n- scripts/x.sh:1 両担当の指摘（再判定による、撤回した round 2）。誤りだった（round 2 に再び出した）\n- scripts/z.sh:3 乙の問題（再判定による、撤回した round 2）。誤りだった\n\n", CL, "9205", "2026-11-15T11:00:00Z"),
])
std(131, 970, [
    ("CHANGES_REQUESTED", "o" * 40, "## must-fix\n- scripts/c.sh:1 継続の指摘\n- scripts/d.sh:5 節外の指摘\n- scripts/e.sh:7 括弧の指摘\n\n## nit\n- scripts/c.sh:1 nitの指摘\n\n", CX, "9301", T1),
    ("CHANGES_REQUESTED", "p" * 40, "## must-fix\n- [残る] scripts/c.sh:1 継続の指摘\n\n", CX, "9302", T2),
    ("APPROVED", "q" * 40, "## 撤回した指摘\n- scripts/c.sh:1 継続の指摘「撤回した round 2」の表示（再判定による、撤回した round 3）。誤りだった\n- scripts/e.sh:7 括弧の指摘（再判定による、撤回した round 3）。根拠は別の箇所（反論による誤解）\n\n- scripts/d.sh:5 撤回: の表記（hatai の決定、撤回した round 3）。人が決めた\n\n## 直った指摘\n- scripts/d.sh:5 節外の指摘（再判定による、撤回した round 3）。直した\n\n", CX, "9303", T3),
])
VBMIN = "Verdict: approve\n\nReviewer: agent=codex model=m effort=low run=1\n"
write("reviews-132.json", [review(132, 981, REVIEW_BOT, "APPROVED", "2026-10-30T10:00:00Z", "a" * 40, VBMIN)])
write("comments-132.json", [])
write("reviews-133.json", [review(133, 982, REVIEW_BOT, "APPROVED", "2026-12-01T10:00:00Z", "a" * 40, VBMIN)])
write("comments-133.json", [])
write("reviews-134.json", [
    review(134, 983, REVIEW_BOT, "APPROVED", "2026-11-12T10:00:00Z", "a" * 40, VBMIN),
    review(134, 984, REVIEW_BOT, "APPROVED", "2026-12-01T10:00:00Z", "b" * 40, VBMIN.replace("run=1", "run=2")),
])
write("comments-134.json", [
    comment(134, 985, QA_BOT, "2026-11-12T11:00:00Z", qa_pass),
    comment(134, 986, QA_BOT, "2026-12-01T11:00:00Z", qa_pass.replace("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "c" * 40).replace("12345", "12346")),
])
write("comments-127.json", [
    comment(127, 902, DEV_BOT, "2026-11-17T08:00:00Z", round1),
    comment(127, 903, DEV_BOT, "2026-11-17T09:00:00Z", round2, updated="2026-11-17T09:30:00Z"),
])
for number in (135, 136, 137, 138, 139, 140, 141, 142):
    write(f"reviews-{number}.json", [])
    write(f"comments-{number}.json", [])
write("files-135.json", [{"filename": "docs/worklogs/bugs/legacy-assignment-rows/report.md", "status": "added"}])
write("files-136.json", [{"filename": "docs/worklogs/bugs/old-report/report.md", "status": "added"}])
write("files-137.json", [])
write("files-138.json", [{"filename": "scripts/foo.sh", "status": "modified"}])
write("files-139.json", [{"filename": "docs/agents/guide.md", "status": "modified"}])
write("files-140.json", [{"filename": "docs/worklogs/bugs/legacy-assignment-rows/report.md", "status": "modified"}])
write("files-141.json", [{"filename": "docs/worklogs/bugs/no-body-path/report.md", "status": "added"}])
write("files-142.json", [{"filename": "scripts/conductor-watch.sh", "status": "modified"}, {"filename": "docs/worklogs/bugs/unmarked-report/report.md", "status": "added"}, {"filename": "docs/worklogs/bugs/second-report/report.md", "status": "added"}])
PY
cat >"$FAKE/scripts/agent-gh" <<'AGENTGH'
#!/usr/bin/env bash
printf '%s\n' "$3" >>"$FIXTURE/calls.log"
[[ "$1 $2" == "dev api" ]] || exit 9
emit() {
  if [[ "${FIXTURE_REVERSED:-}" == 1 ]]; then
    jq 'if type == "array" then reverse elif has("workflow_runs") then .workflow_runs |= reverse else . end' "$FIXTURE/$1"
  else
    cat "$FIXTURE/$1"
  fi
}
rest="${3#repos/hatai/Pelway/}"
case "$rest" in
  'pulls?state=all&sort=created&direction=desc&per_page=100&page=1') emit pulls.json ;;
  actions/workflows/verify.yml/runs*) emit verify-runs.json ;;
  actions/workflows/notify-grokbot.yml/runs*) emit notify-runs.json ;;
  pulls/*/reviews*) n="${rest#pulls/}"; emit "reviews-${n%%/*}.json" ;;
  issues/*/comments*) n="${rest#issues/}"; emit "comments-${n%%/*}.json" ;;
  pulls/*/files*) n="${rest#pulls/}"; emit "files-${n%%/*}.json" ;;
  contents/docs/worklogs/bugs/*) ref="${rest##*ref=}"; printf '{\"content\":\"%s\\n\"}' "$(printf 'merge-time report body %s' "$ref" | base64 -w0)" ;;
  *) echo "unexpected endpoint: $3" >&2; exit 9 ;;
esac
AGENTGH
chmod +x "$FAKE/scripts/agent-gh"
: >"$FIXTURE/calls.log"
run_extract() {
  (cd "$ROOT" && FIXTURE="$FIXTURE" FIXTURE_REVERSED="${FIXTURE_REVERSED:-}" python3 -I "$FAKE/scripts/review-extract" --start 2026-11-01 --end 2026-11-30) >"$1" 2>"$ROOT/stderr"
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
jqok() { jq -e "$1" "$ROOT/out.json" >/dev/null; }
run_extract "$ROOT/out.json"
rc=$?
check "extract exits 0" test "$rc" -eq 0
check "selects only PRs with team review or QA activity in the range" jqok '.prs | map(.number) == [123,125,126,127,128,129,130,131,134]'
check "excludes PRs with activity only outside the period" jqok '([.prs[].number] | index(132) == null) and ([.prs[].number] | index(133) == null)'
check "marks out-of-period reviews and QA in a mixed PR" jqok '.prs[] | select(.number == 134) | .rounds[0].reviews[0].in_period == true and .qa_verdicts[0].in_period == true'
check "does not count out-of-period activity in a mixed PR" jqok '.prs[] | select(.number == 134) | .in_period_round_count == 1 and ([.rounds[].reviews[] | select(.in_period == false)] | length == 1) and ([.qa_verdicts[] | select(.in_period == false)] | length == 1)'
check "does not fetch the PR outside the range" env FIXTURE="$FIXTURE" bash -c '! grep -q "/122/" "$FIXTURE/calls.log"'
check "reports reviewer identity from the Reviewer line" jqok '.prs[0].rounds[0].reviews[0].reviewer == {"agent":"codex","model":"gpt-6.1-terra","effort":"low"}'
check "extracts reviewer version tuple" jqok '.prs[0].rounds[0].reviews[0].reviewer_version == {"instructions":"0123456789abcdef0123456789abcdef01234567","action":"none","model":"gpt-6.1-terra","taxonomy":"1"}'
check "fills missing reviewer version fields with unknown" jqok '.prs[1].rounds[0].reviews[0].reviewer_version == {"instructions":"unknown","action":"unknown","model":"unknown","taxonomy":"unknown"}'
check "ignores a reviewer version declaration outside the trailing lines" jqok '.prs[0].rounds[1].reviews[0].reviewer_version == {"instructions":"unknown","action":"unknown","model":"unknown","taxonomy":"unknown"}'
check "includes the PR creation time" jqok '.prs[0].created_at == "2026-11-10T09:00:00Z"'
check "extracts synchronize events for new heads only" jqok '.prs[0].synchronize_events | map(.head_sha) == ["bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","cccccccccccccccccccccccccccccccccccccccc"]'
check "keeps synchronize event time source run and period marker" jqok '.prs[0].synchronize_events[0] | .occurred_at == "2026-11-10T11:00:05Z" and .run_id == 6002 and .source == "verify-workflow-run" and .run_url == "https://github.com/hatai/Pelway/actions/runs/6002" and .in_period == true'
check "ignores repeated same-head and other-branch workflow runs" jqok '.prs[0].synchronize_events | length == 2'
check "prefers an exact notify synchronize record over the inferred verify run" jqok '.prs[0].synchronize_events[1] | .occurred_at == "2026-11-15T09:30:04Z" and .run_id == 7004 and .source == "notify-workflow-run" and .run_url == "https://github.com/hatai/Pelway/actions/runs/7004"'
check "counts the first new head when no opening run is near creation" jqok '.prs[] | select(.number == 125) | .synchronize_events | map(.head_sha) == ["eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","ffffffffffffffffffffffffffffffffffffffff"]'
check "counts the review rounds" jqok '.prs[0].round_count == 3 and (.prs[0].rounds | map(.round) == [1,2,3])'
check "uses round summaries for the main round assignment" jqok '.prs[0].rounds[0].reviews[0].round_assignment == "summary-interval" and .prs[0].rounds[1].reviews[0].round_assignment == "summary-interval"'
check "extracts must-fix nit and separate-issue findings" jqok '.prs[0].rounds[0].reviews[0].findings | map(.kind) == ["must-fix","must-fix","separate-issue","nit"]'
check "does not extract dash-written none markers as findings" jqok '.prs[0].rounds[1].reviews[0].findings == []'
check "extracts finding location text and review link" jqok '.prs[0].rounds[0].reviews[0].findings[0] | .location == "scripts/foo.sh:12" and .text == "抽出スクリプトが無い。直し方: scripts/review-extract を足す" and .review_url == "https://github.com/hatai/Pelway/pull/123#pullrequestreview-501"'
check "marks the withdrawal in a later round" jqok '.prs[0].rounds[0].reviews[0].findings[0].resolution.withdrawn == true and .prs[0].rounds[0].reviews[0].findings[0].resolution.evidence[0].type == "withdrawn" and (.prs[0].rounds[0].reviews[0].findings[0].resolution.evidence[0].submitted_at | length) > 0'
check "marks the accepted rebuttal in a later round" jqok '.prs[0].rounds[0].reviews[0].findings[1].resolution.rebuttal_accepted == true and .prs[0].rounds[0].reviews[0].findings[1].resolution.evidence[0].type == "rebuttal_accepted"'
check "does not resolve unrelated findings" jqok '.prs[0].rounds[0].reviews[0].findings[2].resolution.withdrawn == false and .prs[0].rounds[0].reviews[0].findings[2].resolution.rebuttal_accepted == false'
check "reads the valid QA pass and ignores edited or non-QA comments" jqok '.prs[0].qa.verdict == "pass" and .prs[0].qa.sha == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" and .prs[0].qa.run == "https://github.com/hatai/Pelway/actions/runs/12345"'
check "marks reviews and QA in the requested period" jqok '.prs[0].rounds[0].reviews[0].in_period == true and .prs[0].qa.in_period == true'
check "keeps valid QA verdict history and in-period round count" jqok '(.prs[0].qa_verdicts | length == 1) and .prs[0].in_period_round_count == 3 and .prs[1].in_period_round_count == 2'
check "fills missing reviewer fields with unknown" jqok '.prs[1].rounds[0].reviews[0].reviewer == {"agent":"unknown","model":"unknown","effort":"unknown"} and .prs[1].rounds[0].reviews[0].run_id == null'
check "fills a missing review link and reports missing QA as none" jqok '.prs[1].rounds[0].reviews[0].url == "https://github.com/hatai/Pelway/pull/125#pullrequestreview-701" and .prs[1].qa.verdict == "none"'
check "infers a head round when round summaries are missing" jqok '.prs[1].round_count == 2 and .prs[1].rounds[0].reviews[0].round_assignment == "inferred-head"'
check "includes a PR with only a QA verdict in the range" jqok '.prs[2].number == 126 and .prs[2].qa.verdict == "fail" and (.prs[2].rounds | length == 0)'
check "uses after-last-summary and ignores edited summaries" jqok '.prs[3].number == 127 and .prs[3].rounds[1].reviews[0].round_assignment == "after-last-summary" and .prs[3].round_count == 2'
check "keeps reviews of the same head in one round" jqok '.prs[3].rounds[0].reviews | map(.id) == [900,901]'
check "reads legacy escaped-newline review bodies" jqok '.prs[1].rounds[0].reviews[0].verdict == "approve" and .prs[1].rounds[0].reviews[0].findings[0].location == "scripts/legacy.sh:1" and (.prs[1].rounds[0].reviews[0].findings[0].text | contains("旧形式の指摘😀"))'
check "keeps lone surrogates as literal escapes" jqok '.prs[1].rounds[0].reviews[0].findings[0].text | endswith("\\ud83d")'
check "does not resolve declarations of unknown reviewers" jqok '.prs[1].rounds[0].reviews[0].findings[0].resolution.withdrawn == false and .prs[1].rounds[0].reviews[0].findings[0].resolution.rebuttal_accepted == false'
check "keeps a duplicated PR row once in the output" jqok '[.prs[].number] | map(select(. == 126)) | length == 1'
check "folds same-head reviews across summary intervals into one round" jqok '.prs[0].rounds[0].reviews | map(.id) == [501,504]'
check "keeps a resolution when the same location is found again later" jqok '.prs[0].rounds[2].reviews[0].findings[0].location == "scripts/foo.sh:12" and .prs[0].rounds[2].reviews[0].findings[0].resolution.withdrawn == false and .prs[0].rounds[0].reviews[0].findings[0].resolution.withdrawn == true'
check "ignores a late same-round review in resolution matching" jqok '.prs[0].rounds[0].reviews[1].id == 504 and .prs[0].rounds[0].reviews[1].findings[0].location == "scripts/foo.sh:12" and .prs[0].rounds[0].reviews[1].findings[0].resolution.withdrawn == false and .prs[0].rounds[0].reviews[1].findings[0].resolution.rebuttal_accepted == false'
check "reads formal withdrawal ledger and strips the remaining marker" jqok '.prs[5].number == 129 and .prs[5].rounds[0].reviews[0].findings[0].resolution.rebuttal_accepted == true and .prs[5].rounds[0].reviews[0].findings[0].resolution.withdrawn == false and .prs[5].rounds[0].reviews[0].findings[1].location == "scripts/led.sh:9"'
check "does not double count transcribed ledger entries" jqok '[.prs[5].rounds[0].reviews[0].findings[0].resolution.evidence[] | select(.type == "rebuttal_accepted")] | length == 1'
check "attributes same-round transcription only to the withdrawing agent with one evidence" jqok '.prs[6].rounds[0].reviews[0].findings[0].resolution.withdrawn == true and ([.prs[6].rounds[0].reviews[0].findings[0].resolution.evidence[] | select(.type == "withdrawn")] | length == 1) and .prs[6].rounds[0].reviews[1].findings[0].resolution.withdrawn == false'
check "leaves resolution undetermined when the first appearance mismatches the claimed round" jqok '.prs[6].rounds[0].reviews[1].findings[1].resolution.withdrawn == false'
check "collapses continued findings to the original and skips nits in ledger matching" jqok '.prs[7].rounds[0].reviews[0].findings[0].resolution.withdrawn == true and .prs[7].rounds[0].reviews[0].findings[3].resolution.withdrawn == false'
check "scopes ledger parsing to the withdrawal section" jqok '.prs[7].rounds[0].reviews[0].findings[1].resolution.withdrawn == false'
check "reads the reason from the prescribed parenthesis only" jqok '.prs[7].rounds[0].reviews[0].findings[2].resolution.withdrawn == true and .prs[7].rounds[0].reviews[0].findings[2].resolution.rebuttal_accepted == false'
check "counts distinct findings at one location once each" jqok '.prs[6].rounds[0].reviews[0].findings[1].resolution.withdrawn == true and .prs[6].rounds[0].reviews[1].findings[2].resolution.withdrawn == true'
check "does not resolve when earlier candidates are ambiguous" jqok '.prs[4].number == 128 and ([.prs[4].rounds[0].reviews[0].findings[].resolution.withdrawn] == [false,false])'
check "collects only merged bug investigation report PRs in the range" jqok '.bug_investigations | map(.number) == [135,141,142] and .[0].report_path == "docs/worklogs/bugs/legacy-assignment-rows/report.md" and .[0].linked_issue == 710 and .[0].merged_at == "2026-11-17T13:00:00Z"'
check "keeps the report body at merge time" jqok '.bug_investigations[0].report_body == "merge-time report body 0000000000000000000000000000000000000087"'
check "detects an unmarked PR by the added report file" jqok '.bug_investigations[2].number == 142 and (.bug_investigations[2].report_paths | index("docs/worklogs/bugs/unmarked-report/report.md") != null) and (.bug_investigations[2].report_paths | length == 2) and (.bug_investigations[2].report_bodies["docs/worklogs/bugs/second-report/report.md"] | contains("merge-time report body"))'
check "keeps the investigation body and link for classification" jqok '.bug_investigations[0].url == "https://github.com/hatai/Pelway/pull/135" and (.bug_investigations[0].body | contains("Part of #710"))'
cp "$ROOT/out.json" "$ROOT/out-first.json"
run_extract "$ROOT/out-second.json"
check "same input produces byte-identical output" cmp -s "$ROOT/out-first.json" "$ROOT/out-second.json"
FIXTURE_REVERSED=1 run_extract "$ROOT/out-reversed.json"
check "input ordering does not change the output" cmp -s "$ROOT/out-first.json" "$ROOT/out-reversed.json"
python3 -I "$FAKE/scripts/review-extract" --start 2026-11-30 --end 2026-11-01 >"$ROOT/bad-out" 2>"$ROOT/bad-err"
rc=$?
check "end before start is rejected with exit 2" test "$rc" -eq 2
check "usage is printed for bad dates" grep -q '^usage:' "$ROOT/bad-err"
if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
