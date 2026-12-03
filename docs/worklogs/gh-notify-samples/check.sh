#!/usr/bin/env bash
# notify-grokbot.yml の「送る/送らない」判定と payload 組立をローカルで確認する
# （curl は実行しない）。
#
# このディレクトリの見本 payload（github.event 相当・架空値）ごとに、workflow と
# 同じ判定・同じ env 名・同じ jq の組み立てを実行し、次を確かめる:
#   1. ゲート判定: 送るべきイベントは "send"、送らないイベント（fork 由来）は
#      "skip" になること。synchronize で同じ head sha の送信済み run がある
#      （dedup.duplicate=true 相当）ときも "skip" になること
#   2. 送るイベントの JSON: キーが指示の 14 個だけであること
#   3. タイトル・本文等のテキスト（*-MUST-NOT-APPEAR マーカー）が混入していないこと
#   4. イベントごとの期待値（urgency・null の扱い、run_url の切り替え等）が合っていること
#   5. workflow 自体が issue_comment trigger を持たず、4 つの trigger と
#      concurrency（synchronize は同じ PR・同じ head sha、それ以外は run ごと、
#      cancel-in-progress: false）を保ち、notify job が GitHub-hosted runner 限定で、
#      pull_request の types が opened / ready_for_review / synchronize / closed であり、
#      Send step が dedup 条件（steps.dedup.outputs.duplicate == 'true'）を参照すること
#
# 使い方: bash docs/worklogs/gh-notify-samples/check.sh
set -euo pipefail

samples_dir="$(cd "$(dirname "$0")" && pwd)"

# ランナーの既定 env 相当（架空値。見本 payload と同じリポジトリ）。
export GITHUB_SERVER_URL="https://github.com"
export GITHUB_REPOSITORY="example-org/pelway"
export GITHUB_RUN_ID="123456789"

# webhook payload に許されるキーはこの 14 個だけ。
expected_keys="action,actor,conclusion,event,head_branch,head_sha,merged,occurred_at,pr_number,repo,run_url,schema,urgency,workflow_name"

# --- workflow "Send notification" step の urgency 判定と jq 部分の逐語コピー（ここから） ---
build_payload() {
  # digest（まとめにだけ反映）: verify の成功・Approve のレビュー・
  # PR への push（synchronize）。それ以外は immediate。
  urgency="immediate"
  if { [ "$EVENT" = workflow_run ] && [ "${CONCLUSION:-}" = success ]; } \
    || { [ "$EVENT" = pull_request_review ] && [ "${REVIEW_STATE:-}" = approved ]; } \
    || { [ "$EVENT" = pull_request ] && [ "${ACTION:-}" = synchronize ]; }; then
    urgency="digest"
  fi

  jq -n \
    --arg schema "pelway.github-notify/v2" \
    --arg urgency "$urgency" \
    --arg repo "$REPO" \
    --arg event "$EVENT" \
    --arg action "${ACTION:-}" \
    --argjson pr_number "${PR_NUMBER:-null}" \
    --arg head_branch "${HEAD_BRANCH:-}" \
    --arg head_sha "${HEAD_SHA:-}" \
    --argjson merged "${MERGED:-null}" \
    --arg conclusion "${CONCLUSION:-}" \
    --arg workflow_name "${WORKFLOW_NAME:-}" \
    --arg run_url "${RUN_URL:-$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID}" \
    --arg actor "${ACTOR:-}" \
    --arg occurred_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{
      schema: $schema,
      urgency: $urgency,
      repo: $repo,
      event: $event,
      action: (if $action == "" then null else $action end),
      pr_number: $pr_number,
      head_branch: (if $head_branch == "" then null else $head_branch end),
      head_sha: (if $head_sha == "" then null else $head_sha end),
      merged: $merged,
      conclusion: (if $conclusion == "" then null else $conclusion end),
      workflow_name: (if $workflow_name == "" then null else $workflow_name end),
      run_url: $run_url,
      actor: (if $actor == "" then null else $actor end),
      occurred_at: $occurred_at
    }'
}
# --- 逐語コピー（ここまで） ---

# --- workflow のゲート判定と同じ対応で "send" / "skip" を返す ---
# 対応関係（いずれも run: への ${{ }} 書き込みなし・if:/env 相当の再現）:
#   1. gate step     : pull_request / pull_request_review / workflow_run は
#                      HEAD_REPO（= pull_request.head.repo.full_name または
#                      workflow_run.head_repository.full_name）が
#                      GITHUB_REPOSITORY と違えば fork として送らない
#   2. COMMENT_ALLOWED(job env 式) + Send step if: pull_request_review は
#                      投稿者の author_association が OWNER / MEMBER /
#                      COLLABORATOR のいずれかのときだけ送る
#                      （ボット例外なし）
#   3. dedup（Check duplicate notification step + Send step if）:
#                      synchronize で、同じ PR・同じ head sha を送った過去
#                      run があるときは送らない（第3引数 dup=true で再現）。
#                      dedup は過去 run の送信を step 名 "Record delivery" で
#                      照合するため、workflow の Record delivery step 名を変えるときは
#                      dedup step の照合文字列も合わせること
gate_decision() {
  local ev="$1" event_name="$2" dup="${3:-false}"
  local head_repo assoc action
  local should_send=true comment_allowed=true dedup_ok=true

  # gate step の fork 判定（HEAD_REPO != GITHUB_REPOSITORY）
  head_repo="$(jq -r '.pull_request.head.repo.full_name // .workflow_run.head_repository.full_name // empty' <<<"$ev")"
  case "$event_name" in
    pull_request|pull_request_review|workflow_run)
      if [ "$head_repo" != "$GITHUB_REPOSITORY" ]; then
        should_send=false
      fi
      ;;
  esac

  # COMMENT_ALLOWED 式の pull_request_review 投稿者判定
  # （author_association が OWNER / MEMBER / COLLABORATOR のいずれかのみ）
  case "$event_name" in
    pull_request_review)
      assoc="$(jq -r '.review.author_association // empty' <<<"$ev")"
      case "$assoc" in
        OWNER|MEMBER|COLLABORATOR) ;;
        *) comment_allowed=false ;;
      esac
      ;;
  esac

  # Send step の dedup 条件（Check duplicate notification step の出力に相当）:
  #   synchronize で、同じ PR・同じ head sha を送った過去 run がある
  #   （dup=true に相当）は送らない。synchronize 以外の action は dedup を
  #   参照しない（workflow は dedup step を synchronize でだけ動かす）
  action="$(jq -r '.action // empty' <<<"$ev")"
  if [ "$action" = synchronize ] && [ "$dup" = true ]; then
    dedup_ok=false
  fi

  if [ "$should_send" = true ] && [ "$comment_allowed" = true ] && [ "$dedup_ok" = true ]; then
    echo send
  else
    echo skip
  fi
}

check_gate() {
  local file="$1" event_name="$2" want="$3" dup="${4:-false}" got
  got="$(gate_decision "$(cat "$samples_dir/$file")" "$event_name" "$dup")"
  if [ "$got" != "$want" ]; then
    echo "FAIL $file: gate decision is $got, want $want"
    return 1
  fi
  echo "PASS $file (gate: $want)"
}

# workflow の env: 式と同じ対応で github.event payload から env 値を用意する。
#   REPO         <- github.repository                          (= GITHUB_REPOSITORY)
#   EVENT        <- event_name=='workflow_dispatch' ? 'test' : event_name
#   ACTION       <- github.event.action
#   PR_NUMBER    <- pull_request.number || workflow_run.pull_requests[0].number
#   HEAD_BRANCH  <- pull_request.head.ref  || workflow_run.head_branch
#   HEAD_SHA     <- pull_request.head.sha  || workflow_run.head_sha
#   MERGED       <- pull_request.merged（無ければ ""、あれば "true"/"false" 文字列）
#   CONCLUSION   <- workflow_run.conclusion
#   WORKFLOW_NAME<- workflow_run.name
#   RUN_URL      <- workflow_run.html_url
#   REVIEW_STATE <- github.event.review.state
#   ACTOR        <- github.actor（= sender.login）
load_env_from_event() {
  local ev="$1" event_name="$2"
  REPO="$GITHUB_REPOSITORY"
  if [ "$event_name" = "workflow_dispatch" ]; then
    EVENT="test"
  else
    EVENT="$event_name"
  fi
  ACTION="$(jq -r '.action // empty' <<<"$ev")"
  PR_NUMBER="$(jq -r '.pull_request.number // .workflow_run.pull_requests[0].number // empty' <<<"$ev")"
  HEAD_BRANCH="$(jq -r '.pull_request.head.ref // .workflow_run.head_branch // empty' <<<"$ev")"
  HEAD_SHA="$(jq -r '.pull_request.head.sha // .workflow_run.head_sha // empty' <<<"$ev")"
  MERGED="$(jq -r 'if .pull_request.merged == null then "" else (.pull_request.merged | tostring) end' <<<"$ev")"
  CONCLUSION="$(jq -r '.workflow_run.conclusion // empty' <<<"$ev")"
  WORKFLOW_NAME="$(jq -r '.workflow_run.name // empty' <<<"$ev")"
  RUN_URL="$(jq -r '.workflow_run.html_url // empty' <<<"$ev")"
  REVIEW_STATE="$(jq -r '.review.state // empty' <<<"$ev")"
  ACTOR="$(jq -r '.sender.login // empty' <<<"$ev")"
  export REPO EVENT ACTION PR_NUMBER HEAD_BRANCH HEAD_SHA MERGED CONCLUSION WORKFLOW_NAME RUN_URL REVIEW_STATE ACTOR
}

run_sample() {
  local file="$1" event_name="$2"
  shift 2
  local ev payload keys kv key want got
  ev="$(cat "$samples_dir/$file")"
  load_env_from_event "$ev" "$event_name"
  payload="$(build_payload)"

  # 1) キーが 14 個だけ
  keys="$(jq -r 'keys | join(",")' <<<"$payload")"
  if [ "$keys" != "$expected_keys" ]; then
    echo "FAIL $file: keys are [$keys]"
    return 1
  fi
  # 2) ペイロード本文（タイトル・本文・ラベル等）の混入なし
  if grep -q 'MUST-NOT-APPEAR' <<<"$payload"; then
    echo "FAIL $file: sensitive payload text leaked into the notification"
    return 1
  fi
  # 3-1) 共通の固定値
  if ! jq -e '.schema == "pelway.github-notify/v2"' <<<"$payload" >/dev/null; then
    echo "FAIL $file: wrong schema"
    return 1
  fi
  if ! jq -e '.occurred_at | test("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$")' <<<"$payload" >/dev/null; then
    echo "FAIL $file: occurred_at is not an ISO-8601 UTC timestamp"
    return 1
  fi
  # 3-2) イベントごとの期待値（null も "null" 文字列で比較）
  for kv in "$@"; do
    key="${kv%%=*}"
    want="${kv#*=}"
    got="$(jq -r --arg k "$key" '.[$k] | if . == null then "null" else tostring end' <<<"$payload")"
    if [ "$got" != "$want" ]; then
      echo "FAIL $file: $key is ${got}, want ${want}"
      return 1
    fi
  done
  echo "PASS $file (payload)"
}

main() {
  local failures=0
  local own_run_url="https://github.com/example-org/pelway/actions/runs/123456789"
  local workflow_file="$samples_dir/../../../.github/workflows/notify-grokbot.yml"

  # --- workflow 自体の検査: issue_comment trigger を持たないこと、4 つの
  #     trigger 宣言が残っていること、concurrency の実値が固定の条件式で
  #     cancel-in-progress: false であること、Send step が dedup 条件を参照すること ---
  if grep -n 'issue_comment' "$workflow_file"; then
    echo "FAIL notify-grokbot.yml still contains issue_comment"
    failures=$((failures + 1))
  elif ! python3 - "$workflow_file" <<'PYWORKFLOW'
import re
import sys
from pathlib import Path

lines = Path(sys.argv[1]).read_text().splitlines()

def block(start_key, end_key):
    start = lines.index(start_key + ":")
    end = lines.index(end_key + ":", start + 1)
    return lines[start:end]

def entries(section, key):
    try:
        sec = next(i for i, line in enumerate(lines) if re.match(r"^  " + re.escape(section) + r":(?:\s*#.*)?$", line))
    except StopIteration:
        return []
    sec_end = next((i for i in range(sec + 1, len(lines)) if re.match(r"^  [a-z_]+:$", lines[i])), len(lines))
    try:
        start = next(i for i in range(sec + 1, sec_end) if lines[i] == "    " + key + ":")
    except StopIteration:
        return []
    out = []
    for line in lines[start + 1:sec_end]:
        if not line.startswith("      - "):
            break
        out.append(line[len("      - "):].split("#", 1)[0].strip())
    return out

on_lines = block("on", "permissions")
on_code = [line for line in on_lines if line.strip() and not line.lstrip().startswith("#")]
expected_on_code = [
    "on:",
    "  pull_request:",
    "    types:",
    "      - opened",
    "      - ready_for_review",
    "      - synchronize",
    "      - closed",
    "  pull_request_review:",
    "    types:",
    "      - submitted",
    "  workflow_run: # jactionlint ignore=dangerous-triggers",
    "    workflows:",
    "      - verify",
    "      - nightly",
    "    types:",
    "      - completed",
    "  workflow_dispatch:",
]
job_code = lines[lines.index("jobs:"):]
job_concurrency = any(re.match(r"^\s+[\"']?concurrency[\"']?\s*:", line) for line in job_code)
try:
    notify_start = lines.index("  notify:")
    notify_end = next((i for i in range(notify_start + 1, len(lines)) if re.match(r"^  [a-z_]+:$", lines[i])), len(lines))
    notify_lines = lines[notify_start:notify_end]
    steps_line = notify_lines.index("    steps:")
    step_names = [i for i in range(steps_line + 1, len(notify_lines)) if re.match(r"^      - name: ", notify_lines[i])]
    notify_github_hosted_only = bool(step_names) and not any(
        line.startswith("    if: runner.environment") for line in notify_lines[:steps_line]
    ) and all(
        any(
            line.startswith("        if: runner.environment == 'github-hosted'")
            for line in notify_lines[start:(step_names[pos + 1] if pos + 1 < len(step_names) else len(notify_lines))]
        )
        for pos, start in enumerate(step_names)
    )
except ValueError:
    notify_github_hosted_only = False
concurrency = "\n".join(block("concurrency", "jobs")).rstrip()
expected_concurrency = "\n".join([
    "concurrency:",
    "  group: ${{ github.event.action == 'synchronize' && format('notify-{0}-{1}', github.event.pull_request.number, github.event.pull_request.head.sha) || github.run_id }}",
    "  cancel-in-progress: false",
])
ok = (
    on_code == expected_on_code
    and notify_github_hosted_only
    and not job_concurrency
    and concurrency == expected_concurrency
)
sys.exit(0 if ok else 1)
PYWORKFLOW
  then
    echo "FAIL notify-grokbot.yml: triggers, runner scope, or workflow-level concurrency do not match the pinned declarations"
    failures=$((failures + 1))
  elif awk '/^jobs:/ {in_jobs=1} in_jobs && /^    concurrency:/ {found=1} END {exit found ? 0 : 1}' "$workflow_file"; then
    echo "FAIL notify-grokbot.yml: job-level concurrency remains"
    failures=$((failures + 1))
  elif ! grep -qF "steps.dedup.outputs.duplicate == 'true'" "$workflow_file"; then
    echo "FAIL notify-grokbot.yml: Send step does not reference the dedup gate (steps.dedup.outputs.duplicate)"
    failures=$((failures + 1))
  else
    echo "PASS notify-grokbot.yml (no issue_comment / pinned triggers, runner scope, and workflow-level concurrency / dedup gate wired)"
  fi
  # pull_request の types 一覧（`  pull_request:` ブロック内の `- <type>` 行だけ
  # 取り、末尾コメントを除いてソート済みのカンマ区切りにする）。
  pr_types="$(awk '
    /^  pull_request:$/ { in_pr = 1; next }
    in_pr && /^  [a-z_]+:/ { in_pr = 0 }
    in_pr && /^ *- / {
      line = $0
      sub(/^ *- */, "", line)
      sub(/ *#.*$/, "", line)
      sub(/ *$/, "", line)
      print line
    }
  ' "$workflow_file" | sort | paste -sd, -)"
  if [ "$pr_types" != "closed,opened,ready_for_review,synchronize" ]; then
    echo "FAIL notify-grokbot.yml: pull_request types are [$pr_types], want [closed,opened,ready_for_review,synchronize]"
    failures=$((failures + 1))
  else
    echo "PASS notify-grokbot.yml (pull_request types: opened/ready_for_review/synchronize/closed)"
  fi

  # --- ゲート判定: 11件。8件は送る、3件（fork×2・dedup した synchronize）は
  #     送らない ---
  check_gate pull_request.opened.json pull_request send || failures=$((failures + 1))
  check_gate pull_request.ready_for_review.json pull_request send || failures=$((failures + 1))
  check_gate pull_request.synchronize.json pull_request send || failures=$((failures + 1))
  # 同じ head sha を送った過去 run がある（dup=true 相当）synchronize は送らない。
  # opened は dedup を参照しないため、dup=true でも送る。
  check_gate pull_request.synchronize.json pull_request skip true || failures=$((failures + 1))
  check_gate pull_request.opened.json pull_request send true || failures=$((failures + 1))
  check_gate pull_request.closed-merged.json pull_request send || failures=$((failures + 1))
  check_gate pull_request_review.submitted.json pull_request_review send || failures=$((failures + 1))
  check_gate workflow_run.completed.json workflow_run send || failures=$((failures + 1))
  check_gate workflow_dispatch.json workflow_dispatch send || failures=$((failures + 1))
  check_gate pull_request.opened-fork.json pull_request skip || failures=$((failures + 1))
  check_gate workflow_run.completed-fork.json workflow_run skip || failures=$((failures + 1))

  # --- payload 組立（送る判定になる7サンプルのみ。送らない2件は workflow でも
  #     Send step の if: が false になり jq までは来ない） ---
  run_sample pull_request.opened.json pull_request \
    'event=pull_request' 'action=opened' 'urgency=immediate' 'pr_number=42' \
    'head_branch=feature/demo' \
    'head_sha=1111111111111111111111111111111111111111' \
    'merged=false' 'conclusion=null' 'workflow_name=null' \
    "run_url=$own_run_url" 'actor=example-user' || failures=$((failures + 1))
  run_sample pull_request.ready_for_review.json pull_request \
    'event=pull_request' 'action=ready_for_review' 'urgency=immediate' \
    'pr_number=44' 'head_branch=feature/demo' \
    'head_sha=7777777777777777777777777777777777777777' \
    'merged=false' 'conclusion=null' 'workflow_name=null' \
    "run_url=$own_run_url" 'actor=example-user' || failures=$((failures + 1))
  run_sample pull_request.synchronize.json pull_request \
    'event=pull_request' 'action=synchronize' 'urgency=digest' 'pr_number=42' \
    'head_branch=feature/demo' \
    'head_sha=8888888888888888888888888888888888888888' \
    'merged=false' 'conclusion=null' 'workflow_name=null' \
    "run_url=$own_run_url" 'actor=pelway-dev[bot]' || failures=$((failures + 1))
  run_sample pull_request.closed-merged.json pull_request \
    'event=pull_request' 'action=closed' 'urgency=immediate' 'pr_number=42' \
    'head_branch=feature/demo' \
    'head_sha=3333333333333333333333333333333333333333' \
    'merged=true' 'conclusion=null' 'workflow_name=null' \
    "run_url=$own_run_url" 'actor=example-user' || failures=$((failures + 1))
  run_sample pull_request_review.submitted.json pull_request_review \
    'event=pull_request_review' 'action=submitted' 'urgency=digest' 'pr_number=42' \
    'head_branch=feature/demo' \
    'head_sha=1111111111111111111111111111111111111111' \
    'merged=false' 'conclusion=null' 'workflow_name=null' \
    "run_url=$own_run_url" 'actor=example-reviewer' || failures=$((failures + 1))
  run_sample workflow_run.completed.json workflow_run \
    'event=workflow_run' 'action=completed' 'urgency=digest' 'pr_number=42' \
    'head_branch=feature/demo' \
    'head_sha=4444444444444444444444444444444444444444' \
    'merged=null' 'conclusion=success' 'workflow_name=verify' \
    'run_url=https://github.com/example-org/pelway/actions/runs/9999999999' \
    'actor=example-user' || failures=$((failures + 1))
  run_sample workflow_dispatch.json workflow_dispatch \
    'event=test' 'action=null' 'urgency=immediate' 'pr_number=null' \
    'head_branch=null' 'head_sha=null' \
    'merged=null' 'conclusion=null' 'workflow_name=null' \
    "run_url=$own_run_url" 'actor=example-admin' || failures=$((failures + 1))

  # --- workflow から抽出した dedup / Send / Record delivery の実行テスト。
  #     偽 gh・偽 curl・偽 sleep・偽 date は notify_harness.py が用意する ---
  if ! python3 "$samples_dir/notify_harness.py" run-tests; then
    failures=$((failures + 1))
  fi

  if [ "$failures" -ne 0 ]; then
    echo "$failures check(s) FAILED"
    exit 1
  fi
  echo "all checks passed (workflow static + 11 gate decisions + 7 payload assemblies + extracted-step behavior)"
}

main "$@"
