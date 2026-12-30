#!/usr/bin/env bash
# scripts/review-extract のテスト（Issue #985）。偽の gh が返す固定の GitHub API 応答で、
# 対象期間の PR の選択、レビュー本文からの指摘の抽出、ラウンドへの割り付け、後のラウンドの
# 取り下げ・反論受入の判定、QA 合否、outcome（revert・fix-forward）の検出、同じ入力に対する出力のバイト一致を確かめる。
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
def pull(number, updated, body="", merged=None, title=None, created=None, branch=None, repoid=999, head=None, labels=()):
    item = {"number": number, "html_url": f"https://github.com/hatai/Pelway/pull/{number}", "updated_at": updated, "state": "closed",
            "created_at": created or "2026-11-01T00:00:00Z", "closed_at": merged or updated, "head": {"ref": branch or f"agent/test-{number}", "sha": "0" * 40, "repo": {"id": repoid}},
            "body": body, "merged_at": merged, "title": title or f"PR {number}", "merge_commit_sha": (f"{number:040x}" if merged else None)}
    if head is not None:
        item["head"]["ref"] = head
    item["labels"] = [{"name": label} for label in labels]
    return item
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
def workflow_run(rid, created, branch, sha, prs=None, title=None, repoid=999):
    item = {"id": rid, "created_at": created, "head_branch": branch, "head_sha": sha,
            "html_url": f"https://github.com/hatai/Pelway/actions/runs/{rid}", "pull_requests": [{"number": n} for n in (prs or [])],
            "head_repository": {"id": repoid}}
    if title:
        item["display_title"] = title
    return item
def write_runs(name, days):
    write(name, {"days": {day: runs for day, runs in sorted(days.items())}})
verify_days = {
    "2026-11-01": [
        workflow_run(6010, "2026-11-01T00:10:00Z", "agent/test-125", "e" * 40),
        workflow_run(6011, "2026-11-01T01:00:00Z", "agent/test-125", "f" * 40),
    ],
    "2026-11-05": [
        workflow_run(6301, "2026-11-05T09:00:05Z", "agent/shared-x", "aa" * 20, prs=[144]),
    ],
    "2026-11-06": [
        workflow_run(6302, "2026-11-06T10:00:00Z", "agent/shared-x", "bb" * 20, prs=[144]),
        workflow_run(6307, "2026-11-11T10:00:00Z", "agent/shared-x", "gg" * 20),
        workflow_run(6308, "2026-11-11T11:00:00Z", "agent/shared-x", "hh" * 20, repoid=888),
        workflow_run(6306, "2026-11-06T11:00:00Z", "agent/shared-x", "ff" * 20, prs=[143]),
    ],
    "2026-11-10": [
        workflow_run(6001, "2026-11-10T09:00:05Z", "agent/123-test", "a" * 40),
        workflow_run(6002, "2026-11-10T11:00:05Z", "agent/123-test", "b" * 40),
        workflow_run(6003, "2026-11-10T12:00:05Z", "agent/123-test", "b" * 40),
        workflow_run(6401, "2026-11-10T09:00:05Z", "agent/test-145", "aa" * 19 + "aa01"),
        workflow_run(6402, "2026-11-10T10:00:00Z", "agent/test-145", "bb" * 19 + "bb01"),
        workflow_run(6403, "2026-11-10T11:00:00Z", "agent/test-145", "cc" * 19 + "cc01"),
        workflow_run(6404, "2026-11-10T12:00:00Z", "agent/test-145", "bb" * 19 + "bb01"),
        workflow_run(6501, "2026-11-10T09:30:00Z", "agent/test-146", "xx" * 20),
        workflow_run(6502, "2026-11-10T10:30:00Z", "agent/test-146", "yy" * 20),
        workflow_run(6601, "2026-11-10T09:30:00Z", "agent/test-147", "zz" * 20),
        workflow_run(6602, "2026-11-10T11:00:00Z", "agent/test-147", "z" * 39 + "1"),
        workflow_run(6410, "2026-11-10T10:00:00Z", "agent/test-148", "b" * 39 + "a1"),
        workflow_run(6411, "2026-11-10T10:01:00Z", "agent/test-148", "c" * 39 + "c1"),
        workflow_run(6412, "2026-11-10T10:02:00Z", "agent/test-148", "b" * 39 + "a1"),
        workflow_run(6420, "2026-11-10T09:01:30Z", "agent/test-149", "x" * 39 + "x1"),
        workflow_run(6421, "2026-11-10T10:00:00Z", "agent/test-149", "y" * 39 + "y1"),
        workflow_run(6430, "2026-11-10T10:00:05Z", "agent/test-153", "b" * 39 + "b5"),
        workflow_run(6431, "2026-11-10T10:02:00Z", "agent/test-153", "b" * 39 + "b5"),
        workflow_run(6440, "2026-11-10T11:00:00Z", "agent/test-154", "a" * 39 + "a5"),
        workflow_run(6450, "2026-11-10T10:02:00Z", "agent/test-155", "b" * 39 + "b9"),
        workflow_run(6460, "2026-11-10T10:02:00Z", "agent/test-156", "c" * 39 + "c7"),
        workflow_run(6470, "2026-11-10T09:00:00Z", "agent/prestart-shared", "d" * 40),
        workflow_run(6590, "2026-11-10T10:00:01Z", "agent/test-159", "b" * 39 + "b2"),
        workflow_run(6591, "2026-11-10T10:00:02Z", "agent/test-159", "c" * 39 + "c2"),
        workflow_run(6690, "2026-11-10T10:00:01Z", "agent/test-160", "b" * 39 + "b3"),
        workflow_run(6691, "2026-11-10T10:01:00Z", "agent/test-160", "b" * 39 + "b3"),
        workflow_run(6790, "2026-11-10T10:00:59Z", "agent/test-161", "g" * 39 + "g1"),
        workflow_run(6791, "2026-11-10T10:01:00Z", "agent/test-161", "h" * 39 + "h1"),
        workflow_run(6792, "2026-11-10T10:01:02Z", "agent/test-161", "g" * 39 + "g1"),
        workflow_run(6890, "2026-11-10T10:00:02Z", "agent/test-162", "j" * 39 + "j1"),
        workflow_run(6990, "2026-11-10T10:00:59Z", "agent/test-163", "l" * 39 + "l1"),
        workflow_run(6991, "2026-11-10T10:01:00Z", "agent/test-163", "m" * 39 + "m1"),
        workflow_run(6992, "2026-11-10T10:01:00Z", "agent/test-163", "l" * 39 + "l1"),
        workflow_run(6993, "2026-11-10T10:01:02Z", "agent/test-163", "l" * 39 + "l1"),
        workflow_run(6940, "2026-11-10T10:00:58Z", "agent/test-164", "p" * 39 + "p1"),
        workflow_run(6941, "2026-11-10T10:01:00Z", "agent/test-164", "q" * 39 + "q1"),
        workflow_run(6942, "2026-11-10T10:01:00Z", "agent/test-164", "p" * 39 + "p1"),
        workflow_run(6943, "2026-11-10T10:01:01Z", "agent/test-164", "p" * 39 + "p1"),
        workflow_run(6944, "2026-11-10T10:01:02Z", "agent/test-164", "q" * 39 + "q1"),
        workflow_run(6950, "2026-11-10T10:00:00Z", "agent/test-165", "r" * 39 + "r1"),
        workflow_run(6951, "2026-11-10T10:00:01Z", "agent/test-165", "s" * 39 + "s1"),
        workflow_run(6952, "2026-11-10T10:00:01Z", "agent/test-165", "r" * 39 + "r1"),
        workflow_run(6960, "2026-11-10T10:00:00Z", "agent/test-166", "t" * 39 + "t1"),
        workflow_run(6961, "2026-11-10T10:00:00Z", "agent/test-166", "u" * 39 + "u1"),
        workflow_run(6962, "2026-11-10T10:00:01Z", "agent/test-166", "t" * 39 + "t1"),
        workflow_run(6963, "2026-11-10T10:00:02Z", "agent/test-166", "u" * 39 + "u1"),
        workflow_run(6970, "2026-11-10T10:00:00Z", "agent/test-167", "w" * 39 + "w1"),
        workflow_run(6971, "2026-11-10T10:00:01Z", "agent/test-167", "v" * 39 + "v1"),
        workflow_run(6972, "2026-11-10T10:00:01Z", "agent/test-167", "w" * 39 + "w1"),
        workflow_run(6980, "2026-11-10T10:00:00Z", "agent/test-168", "c" * 39 + "c8"), workflow_run(6981, "2026-11-10T10:00:00Z", "agent/test-168", "b" * 39 + "b8"),
        workflow_run(6982, "2026-11-10T10:00:01Z", "agent/test-168", "c" * 39 + "c8"), workflow_run(6983, "2026-11-10T10:00:01Z", "agent/test-168", "b" * 39 + "b8"),
        workflow_run(6984, "2026-11-10T10:00:02Z", "agent/test-168", "b" * 39 + "b8"),
        workflow_run(6900, "2026-11-10T10:00:00Z", "agent/test-169", "b" * 39 + "b9"), workflow_run(6901, "2026-11-10T10:00:01Z", "agent/test-169", "c" * 39 + "c9"),
        workflow_run(6902, "2026-11-10T10:00:01Z", "agent/test-169", "b" * 39 + "b9"), workflow_run(6903, "2026-11-10T10:00:02Z", "agent/test-169", "b" * 39 + "b9"),
        workflow_run(6910, "2026-11-10T10:00:00Z", "agent/test-170", "c" * 39 + "c0"), workflow_run(6911, "2026-11-10T10:00:00Z", "agent/test-170", "b" * 39 + "b0"),
        workflow_run(6912, "2026-11-10T10:00:01Z", "agent/test-170", "c" * 39 + "c0"),
        workflow_run(6921, "2026-11-10T10:00:00Z", "agent/test-171", "b" * 39 + "b1"), workflow_run(6922, "2026-11-10T10:01:00Z", "agent/test-171", "c" * 39 + "c1"), workflow_run(6923, "2026-11-10T10:08:00Z", "agent/test-171", "b" * 39 + "b1"),
        workflow_run(6931, "2026-11-10T10:01:00Z", "agent/test-172", "e" * 39 + "e2"), workflow_run(6932, "2026-11-10T10:08:00Z", "agent/test-172", "d" * 39 + "d2"),
        workflow_run(6831, "2026-11-10T10:00:00Z", "agent/test-173", "b" * 39 + "b3"), workflow_run(6832, "2026-11-10T10:06:00Z", "agent/test-173", "c" * 39 + "c3"),
        workflow_run(6833, "2026-11-10T10:07:00Z", "agent/test-173", "b" * 39 + "b3"), workflow_run(6834, "2026-11-10T10:12:00Z", "agent/test-173", "b" * 39 + "b3"),
        workflow_run(6842, "2026-11-10T10:06:00Z", "agent/test-174", "e" * 39 + "e3"), workflow_run(6843, "2026-11-10T10:07:00Z", "agent/test-174", "d" * 39 + "d3"), workflow_run(6844, "2026-11-10T10:12:00Z", "agent/test-174", "d" * 39 + "d3"),
        workflow_run(6851, "2026-11-10T10:00:00Z", "agent/test-175", "g" * 39 + "g3"), workflow_run(6853, "2026-11-10T10:07:00Z", "agent/test-175", "g" * 39 + "g3"), workflow_run(6854, "2026-11-10T10:12:00Z", "agent/test-175", "g" * 39 + "g3"), workflow_run(6861, "2026-11-10T10:00:00Z", "agent/test-176", "b" * 39 + "b4"), workflow_run(6862, "2026-11-10T10:06:00Z", "agent/test-176", "c" * 39 + "c4"), workflow_run(6863, "2026-11-10T10:06:00Z", "agent/test-176", "b" * 39 + "b4"), workflow_run(6864, "2026-11-10T10:12:00Z", "agent/test-176", "b" * 39 + "b4"),
    ],
    "2026-11-13": [
        workflow_run(6303, "2026-11-13T10:00:00Z", "agent/shared-x", "cc" * 20),
    ],
    "2026-11-15": [
        workflow_run(6004, "2026-11-15T09:30:05Z", "agent/123-test", "c" * 40),
        workflow_run(6005, "2026-11-15T10:30:05Z", "agent/other", "d" * 40),
        workflow_run(6304, "2026-11-15T09:00:05Z", "agent/shared-x", "dd" * 20),
    ],
    "2026-11-16": [
        workflow_run(6305, "2026-11-16T10:00:00Z", "agent/shared-x", "ee" * 20),
    ],
}
write_runs("verify-runs.json", verify_days)
overflow_days = {day: list(runs) for day, runs in verify_days.items()}
overflow_days["2026-11-20"] = [
    workflow_run(90000 + i, f"2026-11-20T{i // 3600:02d}:{(i // 60) % 60:02d}:{i % 60:02d}Z", "agent/test-125", f"{i:040x}")
    for i in range(1001)
]
write_runs("verify-runs-plus-overflow.json", overflow_days)
notify_days = {
    "2026-11-01": [
        workflow_run(7470, "2026-11-01T09:00:03Z", "agent/prestart-shared", "p" * 40, title="notify #158 opened"),
    ],
    "2026-11-03": [
        workflow_run(7471, "2026-11-03T10:00:00Z", "agent/prestart-shared", "d" * 40, title="notify #158 synchronize"),
    ],
    "2026-11-10": [
        workflow_run(7401, "2026-11-10T10:00:01Z", "agent/test-145", "bb" * 19 + "bb01", title="notify #145 synchronize"),
        workflow_run(7402, "2026-11-10T09:00:04Z", "agent/test-145", "aa" * 19 + "aa01", title="notify #145 opened"),
        workflow_run(7403, "2026-11-10T09:00:02Z", "agent/123-test", "a" * 40, title="notify #123 opened"),
        workflow_run(7450, "2026-11-10T09:00:03Z", "agent/test-146", "xx" * 20, title="notify #146 opened"),
        workflow_run(7410, "2026-11-10T10:00:02Z", "agent/test-148", "b" * 39 + "a1", title="notify #148 synchronize"),
        workflow_run(7411, "2026-11-10T09:00:03Z", "agent/test-148", "a" * 39 + "a9", title="notify #148 opened"),
        workflow_run(7420, "2026-11-10T09:00:03Z", "agent/test-153", "a" * 39 + "a4", title="notify #153 opened"),
        workflow_run(7421, "2026-11-10T10:00:02Z", "agent/test-153", "b" * 39 + "b5", title="notify #153 synchronize"),
        workflow_run(7422, "2026-11-10T10:01:00Z", "agent/test-153", "c" * 39 + "c5", title="notify #153 synchronize"),
        workflow_run(7430, "2026-11-10T09:00:03Z", "agent/test-154", "a" * 39 + "a5", title="notify #154 opened"),
        workflow_run(7431, "2026-11-10T10:00:02Z", "agent/test-154", "b" * 39 + "b6", title="notify #154 synchronize"),
        workflow_run(7440, "2026-11-10T09:00:03Z", "agent/test-155", "a" * 39 + "a6", title="notify #155 opened"),
        workflow_run(7441, "2026-11-10T10:00:02Z", "agent/test-155", "b" * 39 + "b9", title="notify #155 synchronize"),
        workflow_run(7442, "2026-11-10T10:01:00Z", "agent/test-155", "c" * 39 + "c9", title="notify #155 synchronize"),
        workflow_run(7451, "2026-11-10T10:00:02Z", "agent/test-156", "b" * 39 + "b7", title="notify #156 synchronize"),
        workflow_run(7580, "2026-11-10T09:00:03Z", "agent/test-159", "a" * 39 + "a8", title="notify #159 opened"),
        workflow_run(7590, "2026-11-10T10:00:00Z", "agent/test-159", "b" * 39 + "b2", title="notify #159 synchronize"),
        workflow_run(7591, "2026-11-10T10:00:01Z", "agent/test-159", "c" * 39 + "c2", title="notify #159 synchronize"),
        workflow_run(7680, "2026-11-10T09:00:03Z", "agent/test-160", "a" * 39 + "a7", title="notify #160 opened"),
        workflow_run(7690, "2026-11-10T10:00:00Z", "agent/test-160", "b" * 39 + "b3", title="notify #160 synchronize"),
        workflow_run(7691, "2026-11-10T10:00:01Z", "agent/test-160", "c" * 39 + "c3", title="notify #160 synchronize"),
        workflow_run(7780, "2026-11-10T09:00:03Z", "agent/test-161", "f" * 39 + "f1", title="notify #161 opened"),
        workflow_run(7791, "2026-11-10T10:01:00Z", "agent/test-161", "g" * 39 + "g1", title="notify #161 synchronize"),
        workflow_run(7880, "2026-11-10T09:00:03Z", "agent/test-162", "i" * 39 + "i1", title="notify #162 opened"),
        workflow_run(7890, "2026-11-10T10:00:02Z", "agent/test-162", "j" * 39 + "j1", title="notify #162 synchronize"),
        workflow_run(7980, "2026-11-10T09:00:03Z", "agent/test-163", "k" * 39 + "k1", title="notify #163 opened"),
        workflow_run(7991, "2026-11-10T10:01:00Z", "agent/test-163", "l" * 39 + "l1", title="notify #163 synchronize"),
        workflow_run(7940, "2026-11-10T09:00:03Z", "agent/test-164", "n" * 39 + "n1", title="notify #164 opened"),
        workflow_run(7941, "2026-11-10T10:01:00Z", "agent/test-164", "p" * 39 + "p1", title="notify #164 synchronize"),
        workflow_run(7950, "2026-11-10T09:00:03Z", "agent/test-165", "n" * 39 + "n1", title="notify #165 opened"),
        workflow_run(7951, "2026-11-10T10:00:00Z", "agent/test-165", "s" * 39 + "s1", title="notify #165 synchronize"),
        workflow_run(7960, "2026-11-10T09:00:03Z", "agent/test-166", "n" * 39 + "n1", title="notify #166 opened"),
        workflow_run(7970, "2026-11-10T09:00:03Z", "agent/test-167", "w" * 39 + "w1", title="notify #167 opened"),
        workflow_run(7971, "2026-11-10T10:00:00Z", "agent/test-167", "v" * 39 + "v1", title="notify #167 synchronize"),
        workflow_run(7985, "2026-11-10T09:00:03Z", "agent/test-168", "a" * 39 + "a8", title="notify #168 opened"),
        workflow_run(7990, "2026-11-10T09:00:03Z", "agent/test-169", "a" * 39 + "a9", title="notify #169 opened"), workflow_run(7992, "2026-11-10T10:00:00Z", "agent/test-169", "c" * 39 + "c9", title="notify #169 synchronize"),
        workflow_run(7920, "2026-11-10T10:00:00Z", "agent/test-170", "c" * 39 + "c0", title="notify #170 opened"),
        workflow_run(7933, "2026-11-10T09:00:03Z", "agent/test-171", "a" * 39 + "a1", title="notify #171 opened"), workflow_run(7934, "2026-11-10T10:02:00Z", "agent/test-171", "b" * 39 + "b1", title="notify #171 synchronize"),
        workflow_run(7935, "2026-11-10T09:00:03Z", "agent/test-172", "d" * 39 + "d2", title="notify #172 opened"), workflow_run(7936, "2026-11-10T10:02:00Z", "agent/test-172", "d" * 39 + "d2", title="notify #172 synchronize"),
        workflow_run(7831, "2026-11-10T09:00:03Z", "agent/test-173", "a" * 39 + "a3", title="notify #173 opened"), workflow_run(7832, "2026-11-10T10:06:00Z", "agent/test-173", "b" * 39 + "b3", title="notify #173 synchronize"),
        workflow_run(7841, "2026-11-10T09:00:03Z", "agent/test-174", "d" * 39 + "d3", title="notify #174 opened"), workflow_run(7842, "2026-11-10T10:06:00Z", "agent/test-174", "d" * 39 + "d3", title="notify #174 synchronize"),
        workflow_run(7850, "2026-11-10T09:00:03Z", "agent/test-175", "f" * 39 + "f3", title="notify #175 opened"), workflow_run(7851, "2026-11-10T10:06:00Z", "agent/test-175", "h" * 39 + "h3", title="notify #175 synchronize"), workflow_run(7852, "2026-11-10T10:06:00Z", "agent/test-175", "g" * 39 + "g3", title="notify #175 synchronize"), workflow_run(7860, "2026-11-10T09:00:03Z", "agent/test-176", "a" * 39 + "a4", title="notify #176 opened"), workflow_run(7861, "2026-11-10T10:06:00Z", "agent/test-176", "b" * 39 + "b4", title="notify #176 synchronize"),
        workflow_run(7496, "2026-11-10T09:00:30Z", "agent/test-149", "u" * 39 + "u1", title="notify #149 opened", repoid=888),
        workflow_run(7497, "2026-11-10T09:00:30Z", "agent/other-149", "v" * 39 + "v1", title="notify #149 opened"),
        workflow_run(7498, "2026-11-10T10:01:30Z", "agent/other-153", "w" * 39 + "w1", title="notify #153 synchronize"),
        workflow_run(7499, "2026-11-10T10:01:30Z", "agent/test-153", "e" * 39 + "e1", title="notify #153 synchronize", repoid=888),
    ],
    "2026-11-13": [
        workflow_run(7460, "2026-11-13T10:00:00Z", "agent/shared-x", "n" * 40, title="notify #143 synchronize"),
        workflow_run(7461, "2026-11-13T11:00:00Z", "agent/test-145", "o" * 40, title="notify #145 synchronize"),
    ],
    "2026-11-15": [
        workflow_run(7004, "2026-11-15T09:30:04Z", "agent/123-test", "c" * 40, title="notify #123 synchronize"),
    ],
    "2026-11-18": [
        workflow_run(8101, "2026-11-18T10:00:00Z", "agent/test-push-only", "d" * 39 + "d1", title="notify #291 synchronize"),
    ],
}
write_runs("notify-runs.json", notify_days)
pulls = [
    pull(123, "2026-11-20T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/123-test"), pull(124, "2026-11-19T12:00:00Z"), pull(125, "2026-11-18T12:00:00Z"),
    pull(126, "2026-10-15T12:00:00Z"), pull(126, "2026-11-17T12:00:00Z"), pull(127, "2026-11-17T12:00:00Z"),
    pull(128, "2026-11-16T12:00:00Z"), pull(122, "2026-10-31T12:00:00Z"), pull(129, "2026-11-17T12:00:00Z"),
    pull(130, "2026-11-17T12:00:00Z"), pull(131, "2026-11-17T12:00:00Z"), pull(132, "2026-11-17T12:00:00Z", created="2026-10-25T00:00:00Z"), pull(133, "2026-11-17T12:00:00Z", created="2026-10-25T00:00:00Z"), pull(134, "2026-11-17T12:00:00Z"),
    pull(135, "2026-11-17T12:00:00Z", body="## 概要\n\nPart of #710\n\n- `docs/worklogs/bugs/legacy-assignment-rows/report.md` を追加", merged="2026-11-17T13:00:00Z", title="調査報告: 旧記録の割り当て行"),
    pull(136, "2026-11-17T12:00:00Z", body="Part of #711\n\n- `docs/worklogs/bugs/old-report/report.md` を追加", merged="2026-10-31T13:00:00Z", title="調査報告: 期間外"),
    pull(137, "2026-11-17T12:00:00Z", body="Part of #712\n\n- `docs/research/not-a-bug.md` を追加", merged="2026-11-17T13:00:00Z", title="調査報告: バグではない"),
    pull(138, "2026-11-17T12:00:00Z", body="Part of #713\n\n調査報告は `docs/worklogs/bugs/mentioned-only/report.md`", merged="2026-11-17T13:00:00Z", title="修正: 言及だけ"),
    pull(139, "2026-11-17T12:00:00Z", body="Part of #714\n\n記録の置き場は `docs/worklogs/bugs/<slug>/report.md`", merged="2026-11-17T13:00:00Z", title="手順: 雛形の言及"),
    pull(140, "2026-11-17T12:00:00Z", body="Part of #715\n\n`docs/worklogs/bugs/legacy-assignment-rows/report.md` を更新", merged="2026-11-17T13:00:00Z", title="修正: 既存報告の更新"),
    pull(141, "2026-11-17T12:00:00Z", body="調査報告だけを追加", merged="2026-11-17T13:00:00Z", title="調査報告: パスを本文に書かない"),
    pull(142, "2026-11-17T12:00:00Z", body="修正と調査記録を含む", merged="2026-11-17T13:00:00Z", title="修正: 見張りの停止"),
    pull(143, "2026-11-18T12:00:00Z", created="2026-11-05T09:00:00Z", branch="agent/shared-x"),
    pull(144, "2026-11-17T12:00:00Z", created="2026-11-13T09:00:00Z", branch="agent/shared-x"),
    pull(145, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-145"),
    pull(146, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-146"),
    pull(147, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-147"),
    pull(153, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-153"),
    pull(154, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-154"),
    pull(155, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-155"),
    pull(148, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-148"),
    pull(149, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-149"),
    pull(150, "2026-11-17T12:00:00Z", created="2026-11-17T09:00:00Z", branch="agent/test-153"),
    pull(156, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-156"),
    pull(157, "2026-11-05T12:00:00Z", created="2026-10-20T09:00:00Z", branch="agent/prestart-shared"),
    pull(158, "2026-11-17T12:00:00Z", created="2026-11-01T09:00:00Z", branch="agent/prestart-shared"),
    pull(159, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-159"),
    pull(160, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-160"),
    pull(161, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-161"),
    pull(162, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-162"),
    pull(163, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-163"),
    pull(164, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-164"),
    pull(165, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-165"),
    pull(166, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-166"),
    pull(167, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-167"), pull(168, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-168"),
    pull(169, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-169"), pull(170, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-170"),
    pull(171, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-171"), pull(172, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-172"),
    pull(173, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-173"), pull(174, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-174"), pull(175, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-175"), pull(176, "2026-11-17T12:00:00Z", created="2026-11-10T09:00:00Z", branch="agent/test-176"),
    pull(289, "2026-11-18T12:00:00Z", created="2026-10-20T09:00:00Z", branch="agent/test-review-only"),
    pull(290, "2026-11-18T12:00:00Z", created="2026-10-20T09:00:00Z", branch="agent/test-qa-only"),
    pull(291, "2026-11-18T12:00:00Z", created="2026-10-20T09:00:00Z", branch="agent/test-push-only"),
]
def outcome_pull(number, merged, title, body="", head=None, labels=()):
    return pull(number, merged, body=body, merged=merged, title=title, head=head, labels=labels)
pulls.extend([
    outcome_pull(250, "2026-11-10T01:00:00Z", "出力の形式を変える"),
    outcome_pull(251, "2026-11-12T01:00:00Z", "出力を元に戻す", body="main の失敗を止めるため、#253 の変更は残したまま #250より前の状態に戻します。#253 の更新まで巻き戻す事故は避ける。Closes #160", head="agent/160-revert-output"),
    outcome_pull(253, "2026-11-10T02:00:00Z", "入力の形式を変える"),
    outcome_pull(252, "2026-11-13T01:00:00Z", 'Revert "入力の形式を変える"', body="Reverts hatai/Pelway#253\n\nThis reverts commit 0000099."),
    outcome_pull(255, "2026-11-11T01:00:00Z", "共通部品を #256 の版に戻す"),
    outcome_pull(254, "2026-11-12T02:00:00Z", "入力の失敗を直す", body="PR #255で入れた変更の修正。Closes #170", head="agent/170-fix-input"),
    outcome_pull(256, "2026-11-12T03:00:00Z", "yank された crate を更新して失敗を解消", body="Closes #171", head="agent/171-yanked-crate"),
    outcome_pull(258, "2026-11-13T02:00:00Z", "共通部品を変える"),
    outcome_pull(259, "2026-11-13T03:00:00Z", "共通部品を変える"),
    outcome_pull(288, "2026-11-13T02:30:00Z", 'Revert "共通部品を変える"'),
    outcome_pull(257, "2026-11-14T01:00:00Z", "表示の回帰を修正", body="Closes #172", head="agent/172-display-fix"),
    outcome_pull(264, "2026-11-15T01:00:00Z", "依存の版を元に戻す"),
    outcome_pull(265, "2026-11-16T01:00:00Z", "評価データを追加", body="PR #258 を未取り込みでマージして main を壊したインシデントを記録する。", head="agent/180-fix-eval-data"),
    outcome_pull(266, "2026-11-16T02:00:00Z", "入力の失敗を直す", body="関連 PR #258。PR #999999999999999999999999 の修正。Closes #181", head="agent/181-fix-input-unrelated"),
    outcome_pull(267, "2026-11-16T03:00:00Z", "offset の巻き戻りを防ぐ"),
    outcome_pull(268, "2026-11-16T04:00:00Z", "インシデント記録を修正", body="PR #258 を未取り込みでマージして main を壊したインシデントを記録する。"),
    outcome_pull(269, "2026-11-16T05:00:00Z", "deny-check を green に戻す"),
    outcome_pull(270, "2026-11-16T06:00:00Z", "利用の上限で失敗した場合の再開を手順書に明記"),
    outcome_pull(271, "2026-11-14T05:00:00Z", "週次ダイジェストの fix-forward 表示を整える"),
    outcome_pull(279, "2026-11-15T06:00:00Z", "未知の変更を取り下げる", body="Reverts hatai/Pelway#999"),
    outcome_pull(280, "2026-11-15T07:00:00Z", "外部の変更を取り下げる", body="Reverts example/other#153"),
    outcome_pull(281, "2026-11-15T08:00:00Z", "Revert output handling"),
    outcome_pull(282, "2026-11-15T09:00:00Z", "入力処理を更新", body="PR hatai/Pelway#258 で入れた変更の修正。"),
    outcome_pull(283, "2026-11-15T10:00:00Z", "外部の変更を元に戻す", body="other/tool-#153 より前の状態に戻す"),
    outcome_pull(284, "2026-11-15T11:00:00Z", "Revert external output", body="other/tool.#153 を rollback"),
    outcome_pull(285, "2026-11-15T12:00:00Z", "外部起因の入力の失敗を直す", body="other/tool-#158 の修正"),
    outcome_pull(286, "2026-11-15T13:00:00Z", 'Revert "共通部品を #256 の版に戻す (#258)"', body="Reverts hatai/Pelway#259"),
    outcome_pull(287, "2026-11-15T14:00:00Z", 'Revert "共通部品を変える"'),
    outcome_pull(273, "2026-11-13T10:00:00Z", "計測の置き方を変える"),
    outcome_pull(274, "2026-11-13T11:00:00Z", "作業記録の置き方を変える"),
    outcome_pull(275, "2026-11-14T02:00:00Z", "作業記録の失敗を直す"),
    outcome_pull(276, "2026-11-13T12:00:00Z", "弱い重なりの元変更"),
    outcome_pull(277, "2026-11-14T03:00:00Z", "弱い重なりの失敗を直す"),
    outcome_pull(272, "2026-11-14T04:00:00Z", "古い入力の失敗を直す", body="PR #261 の修正。Closes #182"),
    outcome_pull(261, "2026-11-01T01:00:00Z", "古い入力を変える"),
    outcome_pull(262, "2026-11-20T01:00:00Z", "古い入力の失敗を直す", body="PR #261 の修正。Closes #173", head="agent/173-late-fix"),
    outcome_pull(263, "2026-12-01T01:00:00Z", "出力を再び戻す", body="#250 より前の状態に戻します。", head="agent/174-revert-output-again"),
])
write("pulls.json", pulls)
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
    comment(123, 807, DEV_BOT, "2026-11-10T11:05:00Z", "[review-request] head: " + "b" * 40 + " to: codex\n\n本文の続き"),
    comment(123, 808, QA_BOT, "2026-11-10T11:06:00Z", "[review-request] head: " + "b" * 40 + " to: codex\n"),
    comment(123, 809, DEV_BOT, "2026-11-10T11:07:00Z", "[review-request] head: " + "c" * 40 + " to: codex 追記"),
    comment(123, 810, DEV_BOT, "2026-11-10T11:08:00Z", "[review-request] head: " + "b" * 40 + " to: codex", updated="2026-11-10T11:09:00Z"),
    comment(123, 811, {"login": "pelway-dev[bot]", "type": "User"}, "2026-11-10T11:10:00Z", "[review-request] head: " + "b" * 40 + " to: codex"),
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
write("reviews-289.json", [
    review(289, 3001, REVIEW_BOT, "APPROVED", "2026-11-18T10:00:00Z", "e" * 40, VBMIN),
])
write("comments-289.json", [])
write("reviews-290.json", [])
write("comments-290.json", [
    comment(290, 3002, QA_BOT, "2026-11-18T11:00:00Z", qa_pass),
])
write("reviews-291.json", [])
write("comments-291.json", [])
for number in (289, 290, 291):
    write(f"timeline-{number}.json", [])
for number in (135, 136, 137, 138, 139, 140, 141, 142, 144, 145, 146, 147, 148, 149, 150, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 250, 251, 252, 253, 254, 255, 256, 257, 258, 259, 261, 262, 263, 264, 265, 266, 267, 268, 269, 270, 271, 272, 273, 274, 275, 276, 277, 279, 280, 281, 282, 283, 284, 285, 286, 287, 288):
    write(f"reviews-{number}.json", [])
    write(f"comments-{number}.json", [])
write("reviews-143.json", [])
write("comments-143.json", [])
for number in (143, 144, 145, 146, 147):
    write(f"reviews-{number}.json", [
        review(number, 2000 + number, REVIEW_BOT, "APPROVED", "2026-11-16T10:00:00Z", "a" * 40, VBMIN),
    ])
write("files-143.json", [])
for number in list(range(122, 177)):
    write(f"timeline-{number}.json", [])
for number in (250, 251, 252, 253, 254, 255, 256, 257, 258, 259, 261, 262, 263, 264, 265, 266, 267, 268, 269, 270, 271, 272, 273, 274, 275, 276, 277, 279, 280, 281, 282, 283, 284, 285, 286, 287, 288):
    write(f"timeline-{number}.json", [])
def tl_event(kind, when, eid):
    return {"event": kind, "created_at": when, "id": eid}
write("timeline-143.json", [
    tl_event("closed", "2026-11-12T12:00:00Z", 1),
    tl_event("reopened", "2026-11-16T09:00:00Z", 2),
    tl_event("closed", "2026-11-18T09:00:00Z", 3),
])
write("timeline-144.json", [
    tl_event("closed", "2026-11-14T12:00:00Z", 1),
])
write("timeline-145.json", [
    tl_event("closed", "2026-11-12T12:00:00Z", 1),
])
write("timeline-157.json", [
    tl_event("closed", "2026-11-05T12:00:00Z", 1),
])
write("timeline-158.json", [
    tl_event("closed", "2026-11-18T12:00:00Z", 1),
])
write("files-135.json", [{"filename": "docs/worklogs/bugs/legacy-assignment-rows/report.md", "status": "added"}])
write("files-136.json", [{"filename": "docs/worklogs/bugs/old-report/report.md", "status": "added"}])
write("files-137.json", [])
write("files-138.json", [{"filename": "scripts/foo.sh", "status": "modified"}])
write("files-139.json", [{"filename": "docs/agents/guide.md", "status": "modified"}])
write("files-140.json", [{"filename": "docs/worklogs/bugs/legacy-assignment-rows/report.md", "status": "modified"}])
write("files-141.json", [{"filename": "docs/worklogs/bugs/no-body-path/report.md", "status": "added"}])
write("files-142.json", [{"filename": "scripts/conductor-watch.sh", "status": "modified"}, {"filename": "docs/worklogs/bugs/unmarked-report/report.md", "status": "added"}, {"filename": "docs/worklogs/bugs/second-report/report.md", "status": "added"}])
write("files-264.json", [{"filename": "scripts/dependency.sh", "status": "modified"}])
write("files-265.json", [{"filename": "evals/incident.json", "status": "added"}])
write("files-266.json", [{"filename": "scripts/unrelated-input.sh", "status": "modified"}])
write("files-267.json", [{"filename": "scripts/offset.sh", "status": "modified"}])
write("files-268.json", [{"filename": "evals/incident-followup.json", "status": "modified"}])
write("files-269.json", [{"filename": "Cargo.lock", "status": "modified"}])
write("files-270.json", [{"filename": "scripts/fallback.sh", "status": "modified"}])
write("files-271.json", [{"filename": "scripts/mustfix.sh", "status": "modified"}])
write("files-286.json", [])
write("files-287.json", [])
write("files-288.json", [])
write("files-272.json", [{"filename": "scripts/input.sh", "status": "modified"}])
write("files-273.json", [{"filename": "scripts/mustfix.sh", "status": "modified"}])
write("files-274.json", [{"filename": "docs/worklogs/2026-12-20-inventory.md", "status": "modified"}])
write("files-275.json", [{"filename": "docs/worklogs/2026-12-20-inventory.md", "status": "modified"}])
write("files-276.json", [{"filename": "scripts/weak.sh", "status": "modified"}, {"filename": "scripts/cause-extra.sh", "status": "modified"}])
write("files-277.json", [{"filename": "scripts/weak.sh", "status": "modified"}, {"filename": "scripts/fix-extra.sh", "status": "modified"}])
write("files-250.json", [{"filename": "scripts/outcome.sh", "status": "modified"}])
write("files-251.json", [{"filename": "scripts/outcome.sh", "status": "modified"}])
write("files-252.json", [{"filename": "scripts/input.sh", "status": "modified"}])
write("files-253.json", [{"filename": "scripts/input.sh", "status": "modified"}])
write("files-254.json", [{"filename": "scripts/input.sh", "status": "modified"}])
write("files-255.json", [{"filename": "scripts/input.sh", "status": "modified"}])
write("files-256.json", [{"filename": "Cargo.lock", "status": "modified"}])
write("files-257.json", [{"filename": "scripts/fallback.sh", "status": "modified"}, {"filename": "scripts/display-extra.sh", "status": "modified"}, {"filename": "scripts/common.sh", "status": "modified"}])
write("files-258.json", [{"filename": "scripts/fallback.sh", "status": "modified"}, {"filename": "scripts/display-extra.sh", "status": "modified"}, {"filename": "scripts/common.sh", "status": "modified"}])
write("files-259.json", [{"filename": "scripts/common.sh", "status": "modified"}])
write("files-279.json", [])
write("files-280.json", [])
write("files-281.json", [])
write("files-282.json", [{"filename": "scripts/input.sh", "status": "modified"}])
write("files-283.json", [])
write("files-284.json", [])
write("files-285.json", [])
write("files-261.json", [{"filename": "scripts/old-input.sh", "status": "modified"}])
write("files-262.json", [{"filename": "scripts/old-input.sh", "status": "modified"}])
write("files-263.json", [{"filename": "scripts/outcome.sh", "status": "modified"}])
PY
mkdir -p "$FAKE/bin"
cat >"$FAKE/bin/gh" <<'FAKEGH'
#!/usr/bin/env bash
printf '%s\n' "$2" >>"$FIXTURE/calls.log"
[[ "$1" == "api" ]] || exit 9
emit() {
  if [[ "${FIXTURE_REVERSED:-}" == 1 ]]; then
    jq 'if type == "array" then reverse elif has("workflow_runs") then .workflow_runs |= reverse else . end' "$FIXTURE/$1"
  else
    cat "$FIXTURE/$1"
  fi
}
rest="${2#repos/hatai/Pelway/}"
serve_runs() {
  local normal="$1" overflow="$2" wf="$3" endpoint="$4"
  if [[ "${FIXTURE_WF404:-}" == "$wf" ]]; then
    printf 'gh: Not Found (HTTP 404)\n' >&2; exit 1
  fi
  if [[ "${FIXTURE_WF500:-}" == "$wf" ]]; then
    printf 'gh: HTTP 500 (Internal Server Error)\n' >&2; exit 1
  fi
  local file="$normal"
  if [[ "${FIXTURE_OVERFLOW:-}" == 1 ]]; then file="$overflow"; fi
  local query="${endpoint#*\?}"
  local created page day endday
  created="$(printf '%s' "$query" | tr '&' '\n' | sed -n 's/^created=//p' | head -1)"
  page="$(printf '%s' "$query" | tr '&' '\n' | sed -n 's/^page=//p' | head -1)"
  day="${created%%..*}"
  endday="${created##*..}"
  if [[ -z "$created" || "$day" != "$endday" || -z "$day" ]]; then
    printf '{"total_count":0,"workflow_runs":[]}\n'
    return
  fi
  local rev=false
  if [[ "${FIXTURE_REVERSED:-}" == 1 ]]; then rev=true; fi
  jq -c --arg day "$day" --argjson page "${page:-1}" --argjson rev "$rev" '
    (.days[$day] // []) as $runs
    | {total_count: ($runs | length),
       workflow_runs: ($runs | (if $rev then reverse else . end) | .[(($page - 1) * 100):($page * 100)])}
  ' "$FIXTURE/$file"
}
case "$rest" in
  'pulls?state=all&sort=created&direction=desc&per_page=100&page=1') emit pulls.json ;;
  actions/workflows/verify.yml/runs*) serve_runs verify-runs.json verify-runs-plus-overflow.json verify "$rest" ;;
  actions/workflows/notify-grokbot.yml/runs*) serve_runs notify-runs.json notify-runs.json notify-grokbot "$rest" ;;
  pulls/*/reviews*) n="${rest#pulls/}"; emit "reviews-${n%%/*}.json" ;;
  issues/*/comments*) n="${rest#issues/}"; emit "comments-${n%%/*}.json" ;;
  issues/*/timeline*) n="${rest#issues/}"; emit "timeline-${n%%/*}.json" ;;
  pulls/*/files*) n="${rest#pulls/}"; emit "files-${n%%/*}.json" ;;
  contents/docs/worklogs/bugs/*) ref="${rest##*ref=}"; printf '{\"content\":\"%s\\n\"}' "$(printf 'merge-time report body %s' "$ref" | base64 -w0)" ;;
  *) echo "unexpected endpoint: $2" >&2; exit 9 ;;
esac
FAKEGH
chmod +x "$FAKE/bin/gh"
: >"$FIXTURE/calls.log"
run_extract_range() {
  local start="$1" end="$2" out="$3"
  (cd "$ROOT" && env PATH="$FAKE/bin:$PATH" FIXTURE="$FIXTURE" FIXTURE_REVERSED="${FIXTURE_REVERSED:-}" FIXTURE_OVERFLOW="${FIXTURE_OVERFLOW:-}" FIXTURE_WF404="${FIXTURE_WF404:-}" FIXTURE_WF500="${FIXTURE_WF500:-}" python3 -I "$FAKE/scripts/review-extract" --start "$start" --end "$end") >"$out" 2>"$ROOT/stderr"
}
run_extract() {
  run_extract_range 2026-11-01 2026-11-30 "$1"
}
check() {
  local name="$1"; shift
  if "$@"; then printf 'ok   %s\n' "$name"; else printf 'FAIL %s\n' "$name"; failures+=("$name"); fi
}
jqok() { jq -e "$1" "$ROOT/out.json" >/dev/null; }
jqpre() { jq -e "$1" "$ROOT/out-prestart.json" >/dev/null; }
run_extract "$ROOT/out.json"
rc=$?
run_extract_range 2026-11-10 2026-11-30 "$ROOT/out-prestart.json"
prestart_rc=$?
check "extract exits 0" test "$rc" -eq 0
check "pre-start extraction exits 0" test "$prestart_rc" -eq 0
check "selects PRs created, pushed, reviewed or QAed in the range" jqok '.prs | map(.number) == [123,124,125,126,127,128,129,130,131,134,135,136,137,138,139,140,141,142,143,144,145,146,147,148,149,150,153,154,155,156,158,159,160,161,162,163,164,165,166,167,168,169,170,171,172,173,174,175,176,250,251,252,253,254,255,256,257,258,259,261,262,263,264,265,266,267,268,269,270,271,272,273,274,275,276,277,279,280,281,282,283,284,285,286,287,288,289,290,291]'
check "excludes PRs with activity only outside the period" jqok '([.prs[].number] | index(132) == null) and ([.prs[].number] | index(133) == null)'
check "marks out-of-period reviews and QA in a mixed PR" jqok '.prs[] | select(.number == 134) | .rounds[0].reviews[0].in_period == true and .qa_verdicts[0].in_period == true'
check "does not count out-of-period activity in a mixed PR" jqok '.prs[] | select(.number == 134) | .in_period_round_count == 1 and ([.rounds[].reviews[] | select(.in_period == false)] | length == 1) and ([.qa_verdicts[] | select(.in_period == false)] | length == 1)'
check "does not fetch the PR outside the range" env FIXTURE="$FIXTURE" bash -c '! grep -q "/122/" "$FIXTURE/calls.log"'
check "reports reviewer identity from the Reviewer line" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].reviewer == {"agent":"codex","model":"gpt-6.1-terra","effort":"low"}'
check "extracts reviewer version tuple" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].reviewer_version == {"instructions":"0123456789abcdef0123456789abcdef01234567","action":"none","model":"gpt-6.1-terra","taxonomy":"1"}'
check "fills missing reviewer version fields with unknown" jqok '([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].reviewer_version == {"instructions":"unknown","action":"unknown","model":"unknown","taxonomy":"unknown"}'
check "ignores a reviewer version declaration outside the trailing lines" jqok '([.prs[] | select(.number == 123)][0]).rounds[1].reviews[0].reviewer_version == {"instructions":"unknown","action":"unknown","model":"unknown","taxonomy":"unknown"}'
check "includes the PR creation time" jqok '([.prs[] | select(.number == 123)][0]).created_at == "2026-11-10T09:00:00Z"'
check "extracts synchronize events for new heads only" jqok '([.prs[] | select(.number == 123)][0]).synchronize_events | map(.head_sha) == ["bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","cccccccccccccccccccccccccccccccccccccccc"]'
check "keeps synchronize event time source run and period marker" jqok '([.prs[] | select(.number == 123)][0]).synchronize_events[0] | .occurred_at == "2026-11-10T11:00:05Z" and .run_id == 6002 and .source == "verify-workflow-run" and .run_url == "https://github.com/hatai/Pelway/actions/runs/6002" and .in_period == true'
check "ignores repeated same-head and other-branch workflow runs" jqok '([.prs[] | select(.number == 123)][0]).synchronize_events | length == 2'
check "prefers an exact notify synchronize record over the inferred verify run" jqok '([.prs[] | select(.number == 123)][0]).synchronize_events[1] | .occurred_at == "2026-11-15T09:30:04Z" and .run_id == 7004 and .source == "notify-workflow-run" and .run_url == "https://github.com/hatai/Pelway/actions/runs/7004"'
check "attributes same-branch runs to the PR open at the run time using reopen history" jqok '.prs[] | select(.number == 143) | .synchronize_events | map(.run_id) == [6301,6302,6306,6307,6305]'
check "attributes a run in the reopened gap to the then-open same-branch PR" jqok '(.prs[] | select(.number == 144) | .synchronize_events | map(.run_id) == [6303]) and (.prs[] | select(.number == 143) | [.synchronize_events[].run_id] | any(. == 6303) | not)'
check "drops a notify run for a same-branch PR that was not open then" jqok '(.prs[] | select(.number == 143) | [.synchronize_events[].run_id] | any(. == 7460) | not) and (.prs[] | select(.number == 144) | [.synchronize_events[].run_id] | any(. == 7460) | not)'
check "drops a notify run after its PR closed" jqok '.prs[] | select(.number == 145) | [.synchronize_events[].run_id] | any(. == 7461) | not'
check "drops opened and synchronize notify events overlapping a pre-range closed same-branch PR" jqpre '(.prs[] | select(.number == 158) | [.synchronize_events[].run_id]) as $ids | ($ids | index(7470) == null) and ($ids | index(7471) == null)'
check "keeps the first in-period verify opening-ambiguous when overlapping notify is ambiguous" jqpre '(.prs[] | select(.number == 158) | .synchronize_events | map(.run_id)) == [6470] and (.prs[] | select(.number == 158) | .synchronize_events[0].opening_ambiguous == true)'
check "drops runs outside every open window on a shared branch" jqok '[.prs[].synchronize_events[].run_id] | index(6304) == null'
check "drops a same-branch run whose head repository does not match the PR repo" jqok '[.prs[].synchronize_events[].run_id] | index(6308) == null'
check "ignores pull request links to a PR not yet open at the run time" jqok '(.prs[] | select(.number == 144) | [.synchronize_events[].run_id] | any(. == 6301 or . == 6302) | not) and (.prs[] | select(.number == 143) | [.synchronize_events[].run_id] | all(. != 6303))'
check "keeps rapid B C B pushes within the notify dedupe window" jqok '.prs[] | select(.number == 148) | .synchronize_events | map(.run_id) == [7410,6411,6412]'
check "does not double count pushes when cross-head evidence shares one second" jqok '.prs[] | select(.number == 159) | .synchronize_events | map(.run_id) == [7590,7591]'
check "keeps both exact notify pushes without inferred duplicates when cross-head records share one second" jqok '.prs[] | select(.number == 159) | .synchronize_events | length == 2 and all(.[]; .source == "notify-workflow-run")'
check "keeps the final return-to-B verify when the same-second echo is dropped" jqok '.prs[] | select(.number == 160) | .synchronize_events | map(.run_id) == [7690,7691,6691]'
check "emits the surviving return-to-B push as a verify transition" jqok '.prs[] | select(.number == 160) | .synchronize_events[2] | .run_id == 6691 and .source == "verify-workflow-run" and (.opening_ambiguous | not)'
check "keeps the final return-to-B verify when one notify faces two time-separated verifies" jqok '.prs[] | select(.number == 161) | .synchronize_events | map(.run_id) == [6791,7791,6792]'
check "emits the time-separated return-to-B push as a verify transition" jqok '.prs[] | select(.number == 161) | .synchronize_events[2] | .run_id == 6792 and .source == "verify-workflow-run" and (.opening_ambiguous | not)'
check "drops a verify run sharing one second with the same push notify" jqok '.prs[] | select(.number == 162) | .synchronize_events | map(.run_id) == [7890]'
check "keeps the separated return-to-B verify when a same-second echo is the nearest candidate" jqok '.prs[] | select(.number == 163) | .synchronize_events | map(.run_id) == [6991,7991,6993]'
check "emits the coexisting return-to-B push as a verify transition" jqok '.prs[] | select(.number == 163) | .synchronize_events[2] | .run_id == 6993 and .source == "verify-workflow-run" and (.opening_ambiguous | not)'
check "keeps the final C verify when the absorbed echo extends past a same-second C" jqok '.prs[] | select(.number == 164) | .synchronize_events | map(.run_id) == [6940,6941,7941,6944]'
check "emits the final return-to-C push as a verify transition" jqok '.prs[] | select(.number == 164) | .synchronize_events[3] | .run_id == 6944 and .source == "verify-workflow-run" and (.opening_ambiguous | not)'
check "keeps one C push when all interleaving evidence shares endpoint seconds" jqok '.prs[] | select(.number == 165) | .synchronize_events | map(.run_id) == [6950,7951]'
check "keeps exactly one verify-sourced push when all interleaving evidence shares endpoint seconds" jqok '.prs[] | select(.number == 165) | [.synchronize_events[] | select(.source == "verify-workflow-run")] | length == 1'
check "keeps the strictly separated return-to-C verify when the duplicate echo is dropped" jqok '.prs[] | select(.number == 166) | .synchronize_events | map(.run_id) == [6960,6961,6963]'
check "emits the final return-to-C push as a verify transition without a notify" jqok '.prs[] | select(.number == 166) | .synchronize_events[2] | .run_id == 6963 and .source == "verify-workflow-run" and (.opening_ambiguous | not)'
check "keeps the return-to-C verify separated from the creation push by a notify" jqok '.prs[] | select(.number == 167) | .synchronize_events | map(.run_id) == [7971,6972]'
check "emits the creation-separated return-to-C push as a verify transition" jqok '.prs[] | select(.number == 167) | .synchronize_events[1] | .run_id == 6972 and .source == "verify-workflow-run" and (.opening_ambiguous | not)'
check "keeps the strictly separated final same-head verify when cluster positions tie" jqok '(.prs[] | select(.number == 168) | .synchronize_events) as $e | ($e | map(.run_id)) == [6980,6981,6984] and ($e[-1] | .occurred_at == "2026-11-10T10:00:02Z" and .source == "verify-workflow-run")'
check "keeps the strictly separated final same-head verify when a notify absorbs the evidence" jqok '(.prs[] | select(.number == 169) | .synchronize_events) as $e | ($e | map(.run_id)) == [6900,7992,6903] and ($e[-1] | .occurred_at == "2026-11-10T10:00:02Z" and .source == "verify-workflow-run")'
check "does not emit verifies indistinguishable from the creation push" jqok '.prs[] | select(.number == 170) | .synchronize_events | map(.run_id) == [6911]'
check "does not repeat a notified return with a later same-head verify" jqok '.prs[] | select(.number == 171) | .synchronize_events | map(.run_id) == [6921,6922,7934]'
check "does not repeat a notified return to the creation head" jqok '.prs[] | select(.number == 172) | .synchronize_events | map(.run_id) == [6931,7936]'
check "does not repeat a notified return when the absorbed echo postdates the separator" jqok '.prs[] | select(.number == 173) | .synchronize_events | map(.run_id) == [6831,6832,7832]'
check "does not repeat a notified creation-head return when the absorbed echo postdates the separator" jqok '.prs[] | select(.number == 174) | .synchronize_events | map(.run_id) == [6842,7842]'
check "does not repeat a notified return when the separator is a notify" jqok '.prs[] | select(.number == 175) | .synchronize_events | map(.run_id) == [6851,7851,7852]'
check "keeps an unrecorded return when the absorbed echo shares the separator second" jqok '.prs[] | select(.number == 176) | .synchronize_events | map(.run_id) == [6861,6862,7861,6864]'
check "keeps a verify-only push back to an earlier head when notify shows a sha change in between" jqok '.prs[] | select(.number == 153) | .synchronize_events | map(.run_id) == [7421,7422,6431]'
check "drops a notify run whose head repository does not match the PR repo" jqok '.prs[] | select(.number == 153) | .synchronize_events | map(.run_id) | index(7499) == null'
check "drops an opened notify run whose head repository does not match the PR repo" jqok '.prs[] | select(.number == 149) | .synchronize_events | map(.run_id) == [6420,6421] and .[0].opening_ambiguous == true and .[0].head_sha == ("x" * 39 + "x1")'
check "drops an opened notify run from another branch in the same repository" jqok '.prs[] | select(.number == 149) | .synchronize_events[0].opening_ambiguous == true and .synchronize_events[0].head_sha == ("x" * 39 + "x1")'
check "drops a synchronize notify run from another branch in the same repository" jqok '.prs[] | select(.number == 153) | .synchronize_events | map(.run_id) | index(7498) == null'
check "keeps a verify-only transition after a confirmed notify push without opening ambiguity" jqok '.prs[] | select(.number == 156) | .synchronize_events | map(.run_id) == [7451,6460] and (.[1] | has("opening_ambiguous") | not)'
check "keeps a push returning to the creation head when a preceding notify moved the head" jqok '.prs[] | select(.number == 154) | .synchronize_events | map(.run_id) == [7431,6440]'
check "does not dedupe a verify run across an intervening notify with a different sha" jqok '.prs[] | select(.number == 155) | .synchronize_events | map(.run_id) == [7441,7442,6450]'
check "does not treat a fast first push within two minutes as the opening run" jqok '.prs[] | select(.number == 149) | .synchronize_events | map(.run_id) == [6420,6421] and .[0].opening_ambiguous == true and .[0].head_sha == ("x" * 39 + "x1")'
check "includes a PR created in the range without reviews or QA" jqok '.prs[] | select(.number == 150) | .rounds == [] and .created_at == "2026-11-17T09:00:00Z"'
check "selects a pre-period PR only through an in-period review" jqok '([.prs[] | select(.number == 289)][0]) as $pr | $pr.created_at == "2026-10-20T09:00:00Z" and $pr.synchronize_events == [] and $pr.qa_verdicts == [] and ($pr.rounds | length == 1) and ($pr.rounds[0].reviews | length == 1) and $pr.rounds[0].reviews[0].in_period == true'
check "selects a pre-period PR only through in-period QA" jqok '([.prs[] | select(.number == 290)][0]) as $pr | $pr.created_at == "2026-10-20T09:00:00Z" and $pr.synchronize_events == [] and $pr.rounds == [] and ($pr.qa_verdicts | length == 1) and $pr.qa_verdicts[0].in_period == true'
check "selects a pre-period PR only through an in-period push" jqok '([.prs[] | select(.number == 291)][0]) as $pr | $pr.created_at == "2026-10-20T09:00:00Z" and $pr.rounds == [] and $pr.qa_verdicts == [] and ($pr.synchronize_events | length == 1) and $pr.synchronize_events[0].in_period == true'
check "keeps the extraction schema version at 3" jqok '.schema_version == 3'
check "keeps a push returning to an earlier head (B C B) with overlapping verify runs" jqok '.prs[] | select(.number == 145) | .synchronize_events | map(.run_id) == [7401,6403,6404]'
check "excludes only the verify run overlapping the exact notify event" jqok '(.prs[] | select(.number == 145) | [.synchronize_events[].run_id] | index(6402) == null) and (.prs[] | select(.number == 145) | .synchronize_events[0].source == "notify-workflow-run" and .synchronize_events[1].source == "verify-workflow-run" and .synchronize_events[2].source == "verify-workflow-run")'
check "uses the exact notify opened head to skip a late opening-head run" jqok '.prs[] | select(.number == 146) | .synchronize_events | map(.run_id) == [6502]'
check "marks the first head opening-ambiguous when the creation head is unknown" jqok '.prs[] | select(.number == 147) | .synchronize_events[0].opening_ambiguous == true and .synchronize_events[0].run_id == 6601 and (.synchronize_events[1] | has("opening_ambiguous") | not)'
check "extracts review-request delegation comments tied to heads" jqok '([.prs[] | select(.number == 123)][0]).review_requests | length == 1 and .[0].head_sha == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" and .[0].occurred_at == "2026-11-10T11:05:00Z" and .[0].agent == "codex" and .[0].comment_id == 807 and .[0].in_period == true'
check "ignores review-request-shaped comments by other authors or malformed bodies" jqok '[.prs[].review_requests[]] | length == 1'
check "reports workflow run fetch status" jqok '.workflow_runs == {"verify.yml":"ok","notify-grokbot.yml":"ok"}'
check "marks the first head opening-ambiguous when no opening run is near creation" jqok '.prs[] | select(.number == 125) | .synchronize_events | map(.head_sha) == ["eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","ffffffffffffffffffffffffffffffffffffffff"] and .[0].opening_ambiguous == true and (.[1] | has("opening_ambiguous") | not)'
check "counts the review rounds" jqok '([.prs[] | select(.number == 123)][0]).round_count == 3 and (([.prs[] | select(.number == 123)][0]).rounds | map(.round) == [1,2,3])'
check "uses round summaries for the main round assignment" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].round_assignment == "summary-interval" and ([.prs[] | select(.number == 123)][0]).rounds[1].reviews[0].round_assignment == "summary-interval"'
check "extracts must-fix nit and separate-issue findings" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings | map(.kind) == ["must-fix","must-fix","separate-issue","nit"]'
check "does not extract dash-written none markers as findings" jqok '([.prs[] | select(.number == 123)][0]).rounds[1].reviews[0].findings == []'
check "extracts finding location text and review link" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[0] | .location == "scripts/foo.sh:12" and .text == "抽出スクリプトが無い。直し方: scripts/review-extract を足す" and .review_url == "https://github.com/hatai/Pelway/pull/123#pullrequestreview-501"'
check "marks the withdrawal in a later round" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[0].resolution.withdrawn == true and ([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[0].resolution.evidence[0].type == "withdrawn" and (([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[0].resolution.evidence[0].submitted_at | length) > 0'
check "marks the accepted rebuttal in a later round" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[1].resolution.rebuttal_accepted == true and ([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[1].resolution.evidence[0].type == "rebuttal_accepted"'
check "does not resolve unrelated findings" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[2].resolution.withdrawn == false and ([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[2].resolution.rebuttal_accepted == false'
check "reads the valid QA pass and ignores edited or non-QA comments" jqok '([.prs[] | select(.number == 123)][0]).qa.verdict == "pass" and ([.prs[] | select(.number == 123)][0]).qa.sha == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" and ([.prs[] | select(.number == 123)][0]).qa.run == "https://github.com/hatai/Pelway/actions/runs/12345"'
check "marks reviews and QA in the requested period" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].in_period == true and ([.prs[] | select(.number == 123)][0]).qa.in_period == true'
check "keeps valid QA verdict history and in-period round count" jqok '(([.prs[] | select(.number == 123)][0]).qa_verdicts | length == 1) and ([.prs[] | select(.number == 123)][0]).in_period_round_count == 3 and ([.prs[] | select(.number == 125)][0]).in_period_round_count == 2'
check "fills missing reviewer fields with unknown" jqok '([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].reviewer == {"agent":"unknown","model":"unknown","effort":"unknown"} and ([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].run_id == null'
check "fills a missing review link and reports missing QA as none" jqok '([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].url == "https://github.com/hatai/Pelway/pull/125#pullrequestreview-701" and ([.prs[] | select(.number == 125)][0]).qa.verdict == "none"'
check "infers a head round when round summaries are missing" jqok '([.prs[] | select(.number == 125)][0]).round_count == 2 and ([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].round_assignment == "inferred-head"'
check "includes a PR with only a QA verdict in the range" jqok '([.prs[] | select(.number == 126)][0]).number == 126 and ([.prs[] | select(.number == 126)][0]).qa.verdict == "fail" and (([.prs[] | select(.number == 126)][0]).rounds | length == 0)'
check "uses after-last-summary and ignores edited summaries" jqok '([.prs[] | select(.number == 127)][0]).number == 127 and ([.prs[] | select(.number == 127)][0]).rounds[1].reviews[0].round_assignment == "after-last-summary" and ([.prs[] | select(.number == 127)][0]).round_count == 2'
check "keeps reviews of the same head in one round" jqok '([.prs[] | select(.number == 127)][0]).rounds[0].reviews | map(.id) == [900,901]'
check "reads legacy escaped-newline review bodies" jqok '([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].verdict == "approve" and ([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].findings[0].location == "scripts/legacy.sh:1" and (([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].findings[0].text | contains("旧形式の指摘😀"))'
check "keeps lone surrogates as literal escapes" jqok '([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].findings[0].text | endswith("\\ud83d")'
check "does not resolve declarations of unknown reviewers" jqok '([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].findings[0].resolution.withdrawn == false and ([.prs[] | select(.number == 125)][0]).rounds[0].reviews[0].findings[0].resolution.rebuttal_accepted == false'
check "keeps a duplicated PR row once in the output" jqok '[.prs[].number] | map(select(. == 126)) | length == 1'
check "folds same-head reviews across summary intervals into one round" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews | map(.id) == [501,504]'
check "keeps a resolution when the same location is found again later" jqok '([.prs[] | select(.number == 123)][0]).rounds[2].reviews[0].findings[0].location == "scripts/foo.sh:12" and ([.prs[] | select(.number == 123)][0]).rounds[2].reviews[0].findings[0].resolution.withdrawn == false and ([.prs[] | select(.number == 123)][0]).rounds[0].reviews[0].findings[0].resolution.withdrawn == true'
check "ignores a late same-round review in resolution matching" jqok '([.prs[] | select(.number == 123)][0]).rounds[0].reviews[1].id == 504 and ([.prs[] | select(.number == 123)][0]).rounds[0].reviews[1].findings[0].location == "scripts/foo.sh:12" and ([.prs[] | select(.number == 123)][0]).rounds[0].reviews[1].findings[0].resolution.withdrawn == false and ([.prs[] | select(.number == 123)][0]).rounds[0].reviews[1].findings[0].resolution.rebuttal_accepted == false'
check "reads formal withdrawal ledger and strips the remaining marker" jqok '([.prs[] | select(.number == 129)][0]).number == 129 and ([.prs[] | select(.number == 129)][0]).rounds[0].reviews[0].findings[0].resolution.rebuttal_accepted == true and ([.prs[] | select(.number == 129)][0]).rounds[0].reviews[0].findings[0].resolution.withdrawn == false and ([.prs[] | select(.number == 129)][0]).rounds[0].reviews[0].findings[1].location == "scripts/led.sh:9"'
check "does not double count transcribed ledger entries" jqok '[([.prs[] | select(.number == 129)][0]).rounds[0].reviews[0].findings[0].resolution.evidence[] | select(.type == "rebuttal_accepted")] | length == 1'
check "attributes same-round transcription only to the withdrawing agent with one evidence" jqok '([.prs[] | select(.number == 130)][0]).rounds[0].reviews[0].findings[0].resolution.withdrawn == true and ([([.prs[] | select(.number == 130)][0]).rounds[0].reviews[0].findings[0].resolution.evidence[] | select(.type == "withdrawn")] | length == 1) and ([.prs[] | select(.number == 130)][0]).rounds[0].reviews[1].findings[0].resolution.withdrawn == false'
check "leaves resolution undetermined when the first appearance mismatches the claimed round" jqok '([.prs[] | select(.number == 130)][0]).rounds[0].reviews[1].findings[1].resolution.withdrawn == false'
check "collapses continued findings to the original and skips nits in ledger matching" jqok '([.prs[] | select(.number == 131)][0]).rounds[0].reviews[0].findings[0].resolution.withdrawn == true and ([.prs[] | select(.number == 131)][0]).rounds[0].reviews[0].findings[3].resolution.withdrawn == false'
check "scopes ledger parsing to the withdrawal section" jqok '([.prs[] | select(.number == 131)][0]).rounds[0].reviews[0].findings[1].resolution.withdrawn == false'
check "reads the reason from the prescribed parenthesis only" jqok '([.prs[] | select(.number == 131)][0]).rounds[0].reviews[0].findings[2].resolution.withdrawn == true and ([.prs[] | select(.number == 131)][0]).rounds[0].reviews[0].findings[2].resolution.rebuttal_accepted == false'
check "counts distinct findings at one location once each" jqok '([.prs[] | select(.number == 130)][0]).rounds[0].reviews[0].findings[1].resolution.withdrawn == true and ([.prs[] | select(.number == 130)][0]).rounds[0].reviews[1].findings[2].resolution.withdrawn == true'
check "does not resolve when earlier candidates are ambiguous" jqok '([.prs[] | select(.number == 128)][0]).number == 128 and ([([.prs[] | select(.number == 128)][0]).rounds[0].reviews[0].findings[].resolution.withdrawn] == [false,false])'
check "collects only merged bug investigation report PRs in the range" jqok '.bug_investigations | map(.number) == [135,141,142] and .[0].report_path == "docs/worklogs/bugs/legacy-assignment-rows/report.md" and .[0].linked_issue == 710 and .[0].merged_at == "2026-11-17T13:00:00Z"'
check "keeps the report body at merge time" jqok '.bug_investigations[0].report_body == "merge-time report body 0000000000000000000000000000000000000087"'
check "detects an unmarked PR by the added report file" jqok '.bug_investigations[2].number == 142 and (.bug_investigations[2].report_paths | index("docs/worklogs/bugs/unmarked-report/report.md") != null) and (.bug_investigations[2].report_paths | length == 2) and (.bug_investigations[2].report_bodies["docs/worklogs/bugs/second-report/report.md"] | contains("merge-time report body"))'
check "keeps the investigation body and link for classification" jqok '.bug_investigations[0].url == "https://github.com/hatai/Pelway/pull/135" and (.bug_investigations[0].body | contains("Part of #710"))'
check "extracts outcome schema and merged denominator" jqok '.schema_version == 3 and .outcomes.merged_pr_count == 43 and .outcomes.fix_forward_window_days == 3 and .outcomes.counting == "llm-judged-remediation-events-in-period"'
check "exposes a manual Japanese rollback as a revert candidate with a cause hint" jqok '.outcomes.candidates[] | select(.pr == 251) | .candidate_type == "revert" and .candidate_cause_prs == [250] and .attribution_hint == "explicit-reference"'
check "exposes an unattributed rollback title as a candidate" jqok '.outcomes.candidates[] | select(.pr == 264) | .candidate_type == "revert" and .candidate_cause_prs == [] and .attribution_hint == "unattributed"'
check "keeps rewind prevention as a judge candidate" jqok '.outcomes.candidates[] | select(.pr == 267) | .candidate_type == "revert" and .candidate_cause_prs == []'
check "keeps status restoration as a judge candidate" jqok '.outcomes.candidates[] | select(.pr == 269) | .candidate_type == "revert" and .candidate_cause_prs == []'
check "exposes a GitHub standard revert as a candidate" jqok '.outcomes.candidates[] | select(.pr == 252) | .candidate_type == "revert" and .candidate_cause_prs == [253] and .attribution_hint == "standard-revert"'
check "exposes a named fix-forward candidate" jqok '.outcomes.candidates[] | select(.pr == 254) | .candidate_type == "fix_forward" and .candidate_cause_prs == [255] and .attribution_hint == "named-reference"'
check "keeps a body-only causal fix as a candidate" jqok '.outcomes.candidates[] | select(.pr == 282) | .candidate_type == "fix_forward" and .candidate_cause_prs == [258] and .attribution_hint == "named-reference"'
check "exposes a same-files fix-forward estimate candidate" jqok '.outcomes.candidates[] | select(.pr == 257) | .candidate_type == "fix_forward" and .candidate_cause_prs == [258] and .attribution_hint == "same-files-estimate" and (.shared_files | index("scripts/fallback.sh") != null) and (.shared_files | index("scripts/common.sh") == null)'
check "keeps external fixes as judge candidates and resolves out-of-window explicit causes" jqok '(.outcomes.candidates[] | select(.pr == 256) | .candidate_type == "fix_forward" and .candidate_cause_prs == [] and .attribution_hint == "unattributed") and (.outcomes.candidates[] | select(.pr == 262) | .candidate_type == "fix_forward" and .candidate_cause_prs == [261] and .attribution_hint == "named-reference") and (.outcomes.candidates[] | select(.pr == 272) | .candidate_type == "fix_forward" and .candidate_cause_prs == [261] and .attribution_hint == "named-reference")'
check "keeps noncausal and documentation fix titles as judge candidates but not branch-only matches" jqok '([.outcomes.candidates[].pr] | index(265) == null) and (.outcomes.candidates[] | select(.pr == 266) | .candidate_type == "fix_forward" and .candidate_cause_prs == [] and .attribution_hint == "unattributed") and (.outcomes.candidates[] | select(.pr == 268) | .candidate_type == "fix_forward" and .candidate_cause_prs == [] and .attribution_hint == "unattributed")'
check "does not raise failure documentation as a candidate" jqok '[.outcomes.candidates[].pr] | index(270) == null'
check "does not raise the noun fix-forward as a candidate" jqok '[.outcomes.candidates[].pr] | index(271) == null'
check "does not use a worklog-only overlap as a cause hint" jqok '.outcomes.candidates[] | select(.pr == 275) | .candidate_type == "fix_forward" and .candidate_cause_prs == [] and .attribution_hint == "unattributed" and .shared_files == []'
check "does not use one weak file overlap as a cause hint" jqok '.outcomes.candidates[] | select(.pr == 277) | .candidate_type == "fix_forward" and .candidate_cause_prs == [] and .attribution_hint == "unattributed" and .shared_files == []'
check "excludes outcome candidates outside the extraction period" jqok '[.outcomes.candidates[].pr] | index(263) == null'

check "exposes outcome rows as candidates rather than counted events" jqok '.outcomes.candidate_extraction == "broad-signals-not-counted" and (.outcomes.candidates | type == "array") and (.outcomes | has("events") | not)'
check "keeps unresolved standard reverts as candidates without local causes" jqok '.outcomes.candidates[] | select(.pr == 279) | .candidate_type == "revert" and .candidate_cause_prs == []'
check "exposes an English revert title as a candidate" jqok '.outcomes.candidates[] | select(.pr == 281) | .candidate_type == "revert" and .candidate_cause_prs == []'
check "does not resolve cross-repository references as local causes" jqok '.outcomes.candidates[] | select(.pr == 280) | .candidate_type == "revert" and .candidate_cause_prs == []'
check "does not resolve decorated cross-repository rollback or fix references" jqok '(.outcomes.candidates[] | select(.pr == 283) | .candidate_type == "revert" and .candidate_cause_prs == []) and (.outcomes.candidates[] | select(.pr == 284) | .candidate_type == "revert" and .candidate_cause_prs == []) and (.outcomes.candidates[] | select(.pr == 285) | .candidate_type == "fix_forward" and .candidate_cause_prs == [])'
check "resolves a standard revert only to the verified target despite same-title and in-quote references" jqok '.outcomes.candidates[] | select(.pr == 286) | .candidate_type == "revert" and .candidate_cause_prs == [259]'
check "does not resolve a same-title collision by title alone" jqok '.outcomes.candidates[] | select(.pr == 287) | .candidate_type == "revert" and .candidate_cause_prs == []'
check "resolves a same-title match only among PRs merged before the revert" jqok '.outcomes.candidates[] | select(.pr == 288) | .candidate_type == "revert" and .candidate_cause_prs == [258]'
check "emits stable replay case identifiers once per cause" jqok '.outcomes.replay_case_candidates | map(.id) == ["outcome-revert-pr-250", "outcome-fix-forward-pr-255", "outcome-revert-pr-253", "outcome-revert-pr-258", "outcome-fix-forward-pr-258", "outcome-fix-forward-pr-261", "outcome-revert-pr-259"]'
cp "$ROOT/out.json" "$ROOT/out-first.json"
run_extract "$ROOT/out-second.json"
check "same input produces byte-identical output" cmp -s "$ROOT/out-first.json" "$ROOT/out-second.json"
( FIXTURE_REVERSED=1; run_extract "$ROOT/out-reversed.json" )
check "input ordering does not change the output" cmp -s "$ROOT/out-first.json" "$ROOT/out-reversed.json"
cp -R "$FIXTURE" "$ROOT/window-fixture"
FIXTURE="$ROOT/window-fixture" python3 - <<'PY'
import json, os, pathlib
root = pathlib.Path(os.environ["FIXTURE"])
def write(name, value): (root / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
pulls = json.loads((root / "pulls.json").read_text(encoding="utf-8"))
pulls.extend([
    {"number": 900, "html_url": "https://github.com/hatai/Pelway/pull/900", "updated_at": "2026-10-31T23:00:00Z", "state": "closed", "body": "", "merged_at": "2026-10-31T23:00:00Z", "title": "境界前の表示を変える", "merge_commit_sha": "9" * 40, "labels": []},
    {"number": 901, "html_url": "https://github.com/hatai/Pelway/pull/901", "updated_at": "2026-11-01T00:30:00Z", "state": "closed", "body": "", "merged_at": "2026-11-01T00:30:00Z", "title": "境界の表示の失敗を直す", "merge_commit_sha": "8" * 40, "labels": []},
])
write("pulls.json", pulls)
for number in (122, 900, 901):
    write(f"reviews-{number}.json", [])
    write(f"comments-{number}.json", [])
    write(f"timeline-{number}.json", [])
    if number != 122: write(f"files-{number}.json", [{"filename": "scripts/window.sh", "status": "modified"}])
PY
run_window_extract() {
  (cd "$ROOT" && PATH="$FAKE/bin:$PATH" FIXTURE="$ROOT/window-fixture" python3 -I "$FAKE/scripts/review-extract" --start "$1" --end "$2") >"$3" 2>"$ROOT/window-stderr"
}
run_window_extract 2026-10-31 2026-11-01 "$ROOT/window-wide.json"
run_window_extract 2026-11-01 2026-11-01 "$ROOT/window-narrow.json"
check "same-files cause lookup does not depend on the extraction start" bash -c 'test "$(jq -c ".outcomes.candidates[] | select(.pr == 901) | {cause:.candidate_cause_prs,hint:.attribution_hint,files:.shared_files}" "$1")" = "$(jq -c ".outcomes.candidates[] | select(.pr == 901) | {cause:.candidate_cause_prs,hint:.attribution_hint,files:.shared_files}" "$2")" && jq -e ".outcomes.candidates[] | select(.pr == 901) | .candidate_cause_prs == [900] and .attribution_hint == \"same-files-estimate\"" "$2" >/dev/null' _ "$ROOT/window-wide.json" "$ROOT/window-narrow.json"
python3 -I "$FAKE/scripts/review-extract" --start 2026-11-30 --end 2026-11-01 >"$ROOT/bad-out" 2>"$ROOT/bad-err"
rc=$?
check "end before start is rejected with exit 2" test "$rc" -eq 2
check "usage is printed for bad dates" grep -q '^usage:' "$ROOT/bad-err"
( FIXTURE_OVERFLOW=1; run_extract "$ROOT/out-overflow.json" )
rc=$?
check "a day over the workflow run cap fails the extraction" test "$rc" -eq 1
check "the cap failure names the truncation" grep -q 'truncates workflow runs' "$ROOT/stderr"
( FIXTURE_WF404=verify; run_extract "$ROOT/out-404.json" )
rc=$?
check "a missing verify workflow does not stop the extraction" test "$rc" -eq 0
check "the missing workflow is marked not-found while others stay ok" jq -e '.workflow_runs["verify.yml"] == "not-found" and .workflow_runs["notify-grokbot.yml"] == "ok"' "$ROOT/out-404.json" >/dev/null
check "extraction without verify history keeps exact notify events and reviews" jq -e '([.prs[] | select(.number == 123)][0]) as $pr | ($pr.synchronize_events | map(.run_id)) == [7004] and ($pr.rounds | length) == 3' "$ROOT/out-404.json" >/dev/null
( FIXTURE_WF500=verify; run_extract "$ROOT/out-500.json" )
rc=$?
check "a workflow fetch failure stays fatal" test "$rc" -eq 1
if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo ok
