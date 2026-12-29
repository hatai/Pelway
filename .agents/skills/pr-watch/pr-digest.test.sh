#!/usr/bin/env bash
# .agents/skills/pr-watch/pr-digest のテスト。
# agent-gh をモックに置き換え、固定 JSON への応答でダイジェストの出力と終了コードを確かめる。
# 一時ディレクトリ（git リポジトリの外）で動かすので、手元 checkout との同期検査は常にスキップされる。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIGEST="$HERE/pr-digest"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

# ---- agent-gh のモック -----------------------------------------------------
# `dev <gh の引数...>` を受け、$PR_DIGEST_FIXTURE のファイルから応答する。
# --jq が付いた呼び出しは、その式をモック内で jq に通してから返す（gh と同じ扱い）。
# `pr view` と `check-runs` は呼び出し回数を数え、<名前>-<N>.json があれば N 回目の
# 応答として使う（ポーリングのシーケンスと head の移動の再現用）。
mkdir -p "$ROOT/bin"
cat >"$ROOT/bin/agent-gh" <<'MOCK'
#!/usr/bin/env bash
set -uo pipefail
[ "${1:-}" = dev ] || { echo "mock: role must be dev" >&2; exit 2; }
shift
fix="${PR_DIGEST_FIXTURE:?}"
all="$*"

jq_expr=""
prev=""
for a in "$@"; do
  [ "$prev" = "--jq" ] && jq_expr="$a"
  prev="$a"
done

emit() {
  if [ -n "$jq_expr" ]; then jq -r "$jq_expr" <"$1" || exit 1
  else cat "$1" || exit 1; fi
}
# author_association の無い応答は OWNER の書き込みとして返す（書き手で除く試験だけが値を書く）。
emit_authored() { jq 'map({author_association: "OWNER"} + .)' <"$1" || exit 1; }
nth() { # nth <ベース名>: N 回目のファイル。無ければ番号の近いもの、最後はベース名を繰り返す
  local base="$1" n f i
  touch "$fix/.$base"
  echo x >>"$fix/.$base"
  n=$(wc -l <"$fix/.$base")
  f="$fix/$base.json"
  for ((i = n; i >= 1; i--)); do
    if [ -f "$fix/$base-$i.json" ]; then f="$fix/$base-$i.json"; break; fi
  done
  printf '%s' "$f"
}

case "$all" in
  "repo view"*) printf 'hatai/Pelway\n'; exit 0 ;;
  "api graphql"*isRequired*)
    # 必須チェックの問い合わせ。required.json が無ければ失敗を返す（読めない環境の再現）。
    [ -f "$fix/required.json" ] || { echo "mock: graphql forbidden" >&2; exit 1; }
    emit "$fix/required.json"; exit 0 ;;
  "api graphql"*)
    # viewer ファイルがあれば、その login で見る。
    jq -n --arg me "$(cat "$fix/viewer" 2>/dev/null || echo 'pelway-dev[bot]')" \
      '{data: {viewer: {login: $me}}}' >"$fix/.viewer.json"
    emit "$fix/.viewer.json"; exit 0 ;;
esac

if [[ "$all" == "pr view"* ]]; then
  # 新しい gh は pr view のたびに標準エラーへ hint を出す。digest に混ざらないことを確かめる。
  echo "hint: if you need to wait for this pull request, use gh event listen" >&2
  if [[ "$all" == *"--json number"* ]]; then printf '217\n'; exit 0; fi
  emit "$(nth pr-view)"; exit 0
fi
if [[ "$all" == "run view"* ]]; then
  printf '%s\n' "${XDG_CACHE_HOME:-}" >"$fix/.log-cache"
  if [ -f "$fix/log-error.txt" ]; then cat "$fix/log-error.txt" >&2; exit 1; fi
  cat "$fix/log.txt" 2>/dev/null || exit 1
  exit 0
fi
if [[ "$all" == api* ]]; then
  if [[ "$all" == *"/replies"* ]]; then
    printf '%s\n' "$all" >>"${REPLY_CALLS:?}"
    printf '{"id":999}\n' >"$fix/.reply.json"
    emit "$fix/.reply.json"; exit 0
  fi
  if [[ "$all" == *"pulls/comments/"* ]]; then
    printf '{"pull_request_url":"https://api.github.com/repos/hatai/Pelway/pulls/217"}\n' >"$fix/.prurl.json"
    emit "$fix/.prurl.json"; exit 0
  fi
  if [[ "$all" == *"check-runs"* ]]; then
    emit "$(nth check-runs)"; exit 0
  fi
  case "$all" in
    *"/status"*)             emit "$fix/status.json"; exit 0 ;;
    *"pulls/"*"/comments"*)  emit_authored "$fix/inline.json"; exit 0 ;;
    *"issues/"*"/comments"*) emit_authored "$fix/conversation.json"; exit 0 ;;
    *"issues/"*"/timeline"*) emit "$fix/timeline.json"; exit 0 ;;
    *"pulls/"*"/reviews"*)   emit_authored "$fix/reviews.json"; exit 0 ;;
    *"actions/jobs/"*)       emit "$fix/jobs.json"; exit 0 ;;
  esac
  echo "mock: unhandled api call: $all" >&2; exit 2
fi
echo "mock: unhandled: $all" >&2; exit 2
MOCK
chmod +x "$ROOT/bin/agent-gh"

# ---- テストの部品 -----------------------------------------------------------

new_fixture() { # new_fixture <name> -> 名前を出力し、基本ファイル（空コメント・PR メタ）を置く
  local name="$1" fix="$ROOT/fx/$1"
  mkdir -p "$fix"
  cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"OPEN","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"APPROVED","createdAt":"2026-01-02T00:00:00Z","isDraft":false}
EOF
  echo '[]' >"$fix/inline.json"
  echo '[]' >"$fix/conversation.json"
  echo '[]' >"$fix/reviews.json"
  echo '[]' >"$fix/timeline.json"
  echo "$fix"
}

check_run() { # check_run <name> <status> <conclusion> [url-suffix]
  printf '{"name":"%s","status":"%s","conclusion":"%s","html_url":"https://github.com/hatai/Pelway/actions/runs/1/job/%s"}\n' \
    "$1" "$2" "$3" "${4:-10}"
}

run_digest() { # run_digest <fixture> [pr-digest の引数...] -> 出力は $out、終了コードは $rc
  local fix="$1"; shift
  out="$(cd "$ROOT" && \
    PR_DIGEST_GH="bash $ROOT/bin/agent-gh dev" \
    PR_DIGEST_FIXTURE="$fix" \
    PR_DIGEST_SEEN_DIR="$fix/seen" \
    PR_DIGEST_POLL=1 PR_DIGEST_DEADLINE=10 \
    bash "$DIGEST" "$@" 2>&1)"
  rc=$?
}

expect_rc() { # expect_rc <name> <want-rc>
  [ "$rc" = "$2" ] || failures+=("$1: exit $rc, want $2")
}
expect_has() { # expect_has <name> <substring>
  grep -qF -- "$2" <<<"$out" || failures+=("$1: output missing '$2'")
}
expect_lacks() { # expect_lacks <name> <substring>
  ! grep -qF -- "$2" <<<"$out" || failures+=("$1: output should not contain '$2'")
}

# ---- 1. green: 全チェック完走・成功、未回答の指摘なし ------------------------

fix="$(new_fixture green)"
{ check_run "mise run verify" completed success 10
  check_run "static (hk / fnox / pitchfork)" completed success 11
} | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[{"context":"pr-size","state":"success","description":"+12 / -0"}]}' >"$fix/status.json"
run_digest "$fix"
expect_rc green 0
expect_has green "VERDICT green"
expect_has green "checks 2 success"
expect_lacks green "STATUS"

# ---- 2. failures: check run の失敗に失敗ステップを添える ----------------------

fix="$(new_fixture failures)"
{ check_run "mise run verify" completed failure 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/jobs.json" <<'EOF'
{"steps":[{"number":1,"name":"Setup","conclusion":"success"},{"number":2,"name":"Verify (mise run verify)","conclusion":"failure"},{"number":3,"name":"Report","conclusion":"skipped"}]}
EOF
run_digest "$fix"
expect_rc failures 10
expect_has failures "FAIL mise run verify [failure]"
expect_has failures 'step "Verify (mise run verify)" failure'
expect_has failures "(later steps skipped)"
expect_has failures "VERDICT failures"

# ---- 3. status_failure: 旧来の commit status の失敗も verdict に届ぶ ----------

fix="$(new_fixture status_failure)"
{ check_run "static (hk / fnox / pitchfork)" completed success 11; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[{"context":"pr-size","state":"failure","description":"+900 / -0"}]}' >"$fix/status.json"
run_digest "$fix"
expect_rc status_failure 10
expect_has status_failure "STATUS pr-size failure"
expect_has status_failure "VERDICT failures"

# ---- 4. pending: まだ走っているチェック --------------------------------------

fix="$(new_fixture pending)"
cat >"$fix/check-runs.json" <<'EOF'
{"check_runs":[{"name":"mise run verify","status":"in_progress","conclusion":null,
  "html_url":"https://github.com/hatai/Pelway/actions/runs/1/job/10"}]}
EOF
echo '{"statuses":[]}' >"$fix/status.json"
run_digest "$fix"
expect_rc pending 12
expect_has pending "checks 1 pending"
expect_has pending "VERDICT pending"

# ---- 5. open_inline: 未返信のインラインレビューコメント ------------------------

fix="$(new_fixture open_inline)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/inline.json" <<'EOF'
[{"id":501,"in_reply_to_id":null,"user":{"login":"pelway-review[bot]","type":"Bot"},
  "path":"src/lib.rs","line":42,"created_at":"2026-01-02T00:00:00Z","updated_at":"2026-01-02T00:00:00Z",
  "body":"must-fix: テストが失敗している"}]
EOF
run_digest "$fix"
expect_rc open_inline 11
expect_has open_inline "[501] pelway-review[bot] src/lib.rs:42"
expect_has open_inline "must-fix: テストが失敗している"
expect_has open_inline "VERDICT open-comments"

# ---- 6. replied_not_open: 自分の返信済みなら open に数えない -------------------

fix="$(new_fixture replied_not_open)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/inline.json" <<'EOF'
[{"id":501,"in_reply_to_id":null,"user":{"login":"pelway-review[bot]","type":"Bot"},
  "path":"src/lib.rs","line":42,"created_at":"2026-01-02T00:00:00Z","updated_at":"2026-01-02T00:00:00Z",
  "body":"must-fix: テストが失敗している"},
 {"id":502,"in_reply_to_id":501,"user":{"login":"pelway-dev[bot]","type":"Bot"},
  "path":"src/lib.rs","line":42,"created_at":"2026-01-03T00:00:00Z","updated_at":"2026-01-03T00:00:00Z",
  "body":"修正して push しました"}]
EOF
run_digest "$fix"
expect_rc replied_not_open 0
expect_has replied_not_open "VERDICT green"

# ---- 7. open_conversation: 会話コメントは permalink を引用した返信で処理済みになる

fix="$(new_fixture open_conversation)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/conversation.json" <<'EOF'
[{"id":601,"user":{"login":"hatai","type":"User"},
  "created_at":"2026-01-02T00:00:00Z","updated_at":"2026-01-02T00:00:00Z",
  "html_url":"https://github.com/hatai/Pelway/pull/217#issuecomment-601",
  "body":"分割案を確認してほしい"}]
EOF
run_digest "$fix"
expect_rc open_conversation 11
expect_has open_conversation "(conversation)"
expect_has open_conversation "VERDICT open-comments"

# conversation_permalink: 自分が後から permalink を引用していれば open に数えない
fix="$(new_fixture conversation_permalink)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/conversation.json" <<'EOF'
[{"id":601,"user":{"login":"hatai","type":"User"},
  "created_at":"2026-01-02T00:00:00Z","updated_at":"2026-01-02T00:00:00Z",
  "html_url":"https://github.com/hatai/Pelway/pull/217#issuecomment-601",
  "body":"確認をよろしく"},
 {"id":602,"user":{"login":"pelway-dev[bot]","type":"Bot"},
  "created_at":"2026-01-03T00:00:00Z","updated_at":"2026-01-03T00:00:00Z",
  "html_url":"https://github.com/hatai/Pelway/pull/217#issuecomment-602",
  "body":"対応しました https://github.com/hatai/Pelway/pull/217#issuecomment-601"}]
EOF
run_digest "$fix"
expect_rc conversation_permalink 0
expect_has conversation_permalink "VERDICT green"

# ---- 8. open_review_summary: 行コメントなしの Request changes も読む ----------

fix="$(new_fixture open_review_summary)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"OPEN","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"CHANGES_REQUESTED","createdAt":"2026-01-02T00:00:00Z","isDraft":false}
EOF
cat >"$fix/reviews.json" <<'EOF'
[{"id":701,"user":{"login":"pelway-review[bot]","type":"Bot"},"state":"CHANGES_REQUESTED",
  "submitted_at":"2026-01-02T00:00:00Z","body":"must-fix が 2 件ある"}]
EOF
run_digest "$fix"
expect_rc open_review_summary 11
expect_has open_review_summary "REVIEW changes requested"
expect_has open_review_summary "(review CHANGES_REQUESTED · 同じ担当の次のレビューまで開いたまま)"
expect_has open_review_summary "must-fix が 2 件ある"
expect_has open_review_summary "VERDICT open-comments"

# ---- 9. closed: 閉じた PR はそれ以上読まない ---------------------------------

fix="$(new_fixture closed)"
cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"MERGED","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"APPROVED"}
EOF
run_digest "$fix"
expect_rc closed 0
expect_has closed "VERDICT MERGED"

# ---- 10. head_moved: 観察中に head が動いたら out-of-sync ---------------------

fix="$(new_fixture head_moved)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
echo '{"headRefOid":"fff999"}' >"$fix/pr-view-2.json"
run_digest "$fix"
expect_rc head_moved 20
expect_has head_moved "VERDICT out-of-sync (head moved during this observation)"

# ---- 11. api_error: API の失敗は決して green に見えない ----------------------

fix="$(new_fixture api_error)"
rm "$fix/pr-view.json"  # どの応答も取れない
run_digest "$fix"
expect_rc api_error 1

# ---- 12. reply: 返信は replies エンドポイントに投稿される --------------------

fix="$(new_fixture reply)"
export REPLY_CALLS="$fix/reply-calls"
: >"$REPLY_CALLS"
run_digest "$fix" --reply 501 "修正して push しました"
expect_rc reply 0
expect_has reply "replied 999"
grep -qF 'pulls/217/comments/501/replies' "$REPLY_CALLS" \
  || failures+=("reply: POST went to the wrong endpoint: $(cat "$REPLY_CALLS")")
grep -qF 'body=修正して push しました' "$REPLY_CALLS" \
  || failures+=("reply: body missing in POST: $(cat "$REPLY_CALLS")")
unset REPLY_CALLS

# ---- 13. watch_settles: --watch は全チェック terminal なら 1 ポーリングで抜ける

fix="$(new_fixture watch_settles)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
run_digest "$fix" --watch
expect_rc watch_settles 0
expect_has watch_settles "VERDICT green"

# ---- 14. watch_wakes: --watch は走行中→新失敗の変化で起こす -------------------

fix="$(new_fixture watch_wakes)"
cat >"$fix/check-runs-1.json" <<'EOF'
{"check_runs":[{"name":"mise run verify","status":"in_progress","conclusion":null,
  "html_url":"https://github.com/hatai/Pelway/actions/runs/1/job/10"}]}
EOF
{ check_run "mise run verify" completed failure 10; } | jq -s '{check_runs: .}' >"$fix/check-runs-2.json"
echo '{"statuses":[]}' >"$fix/status.json"
run_digest "$fix" --watch
expect_rc watch_wakes 10
expect_has watch_wakes "VERDICT failures"

# ---- 15. review_wait_created: Draft でなかった PR は作成時刻が起点 --------------
# review-wait の経過は PR_DIGEST_NOW で現在時刻を固定して確かめる。

fix="$(new_fixture review_wait_created)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"OPEN","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"","createdAt":"2026-01-01T00:00:00Z","isDraft":false}
EOF
echo '[]' >"$fix/timeline.json"
PR_DIGEST_NOW="2026-01-02T06:00:00Z"; export PR_DIGEST_NOW
run_digest "$fix"
unset PR_DIGEST_NOW
expect_rc review_wait_created 0
expect_has review_wait_created "review-wait 30h (since 2026-01-01T00:00:00Z)"

# ---- 16. review_wait_ready: Draft だった PR は最初の ready_for_review が起点 ---

fix="$(new_fixture review_wait_ready)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"OPEN","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"","createdAt":"2026-01-01T00:00:00Z","isDraft":false}
EOF
cat >"$fix/timeline.json" <<'EOF'
[{"event":"review_requested","created_at":"2026-01-01T00:00:00Z"},
 {"event":"ready_for_review","created_at":"2026-01-02T02:00:00Z"}]
EOF
PR_DIGEST_NOW="2026-01-03T00:00:00Z"; export PR_DIGEST_NOW
run_digest "$fix"
unset PR_DIGEST_NOW
expect_rc review_wait_ready 0
expect_has review_wait_ready "review-wait 22h (since 2026-01-02T02:00:00Z)"

# ---- 17. review_wait_sticks: 再割当・再 Draft でも起点は最初の ready ----------

fix="$(new_fixture review_wait_sticks)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"OPEN","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"","createdAt":"2026-01-01T00:00:00Z","isDraft":false}
EOF
cat >"$fix/timeline.json" <<'EOF'
[{"event":"ready_for_review","created_at":"2026-01-02T02:00:00Z"},
 {"event":"ready_for_review","created_at":"2026-01-02T10:00:00Z"},
 {"event":"review_requested","created_at":"2026-01-02T22:00:00Z"}]
EOF
PR_DIGEST_NOW="2026-01-03T00:00:00Z"; export PR_DIGEST_NOW
run_digest "$fix"
unset PR_DIGEST_NOW
expect_rc review_wait_sticks 0
expect_has review_wait_sticks "review-wait 22h (since 2026-01-02T02:00:00Z)"

# ---- 18. review_wait_draft: 今も Draft の PR は経過を出さない ------------------

fix="$(new_fixture review_wait_draft)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"OPEN","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"","createdAt":"2026-01-01T00:00:00Z","isDraft":true}
EOF
echo '[]' >"$fix/timeline.json"
run_digest "$fix"
expect_rc review_wait_draft 0
expect_lacks review_wait_draft "review-wait"

# ---- 19. review_wait_minutes: 1 時間未満は分で出す -----------------------------

fix="$(new_fixture review_wait_minutes)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/pr-view.json" <<'EOF'
{"headRefOid":"abc123def","state":"OPEN","mergeable":"MERGEABLE","headRefName":"agent/217-example","reviewDecision":"","createdAt":"2026-01-02T23:30:00Z","isDraft":false}
EOF
echo '[]' >"$fix/timeline.json"
PR_DIGEST_NOW="2026-01-03T00:00:00Z"; export PR_DIGEST_NOW
run_digest "$fix"
unset PR_DIGEST_NOW
expect_rc review_wait_minutes 0
expect_has review_wait_minutes "review-wait 30m (since 2026-01-02T23:30:00Z)"

required_ctx() { # required_ctx <name> <status> <conclusion> <isRequired>
  printf '{"__typename":"CheckRun","name":"%s","status":"%s","conclusion":%s,"isRequired":%s}\n' \
    "$1" "$2" "$3" "$4"
}
required_json() { # 標準入力の context 群を GraphQL の応答の形に包む
  jq -s '{data:{repository:{pullRequest:{commits:{nodes:[{commit:{statusCheckRollup:{contexts:{nodes:.}}}}]}}}}}'
}

# ---- 20. header_head: 見出し行に head の SHA を出す ----------------------------

fix="$(new_fixture header_head)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
run_digest "$fix"
expect_rc header_head 0
expect_has header_head "PR 217 · agent/217-example · head abc123de · OPEN"

# ---- 21. octocov_noise: octocov のレポートは返信待ちに数えず件数だけ出す --------

fix="$(new_fixture octocov_noise)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/conversation.json" <<'EOF'
[{"id":71,"user":{"login":"github-actions[bot]","type":"Bot"},"created_at":"2026-01-02T00:00:00Z","updated_at":"2026-01-02T00:05:00Z","html_url":"https://github.com/hatai/Pelway/pull/217#issuecomment-71","body":"## Code Metrics Report\n| main (e6ca15f) | #217 (25dd814) |\nReported by [octocov](https://github.com/k1LoW/octocov)\n<!-- octocov -->"}]
EOF
run_digest "$fix"
expect_rc octocov_noise 0
expect_has octocov_noise "1 conversation (1 noise)"
expect_has octocov_noise "0 が返信待ち"
expect_lacks octocov_noise "25dd814"

# ---- 22. bot_not_noise: 目印の無い bot のコメントは指摘として残る ---------------

fix="$(new_fixture bot_not_noise)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/conversation.json" <<'EOF'
[{"id":72,"user":{"login":"trunk-io[bot]","type":"Bot"},"created_at":"2026-01-02T00:00:00Z","updated_at":"2026-01-02T00:00:00Z","html_url":"https://github.com/hatai/Pelway/pull/217#issuecomment-72","body":"This PR currently has a merge conflict. <!-- octocov -->"}]
EOF
run_digest "$fix"
expect_rc bot_not_noise 11
expect_has bot_not_noise "1 conversation (0 noise)"
expect_has bot_not_noise "merge conflict"

# ---- 23. required_pending: 必須が通り任意が走行中なら内訳に出す（VERDICT は pending）

fix="$(new_fixture required_pending)"
{ check_run "mise run verify" completed success 10
  check_run "Analyze (rust)" in_progress "" 11 | jq -c '.conclusion = null'
} | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
{ required_ctx "mise run verify" COMPLETED '"SUCCESS"' true
  required_ctx "Analyze (rust)" IN_PROGRESS null false
  printf '{"__typename":"StatusContext","context":"pr-size","state":"SUCCESS","isRequired":true}\n'
} | required_json >"$fix/required.json"
run_digest "$fix"
expect_rc required_pending 12
expect_has required_pending "required 2/2 pass · optional 1 pending"

# ---- 24. required_failing: 必須の失敗と走行中を名指しする ------------------------

fix="$(new_fixture required_failing)"
{ check_run "mise run verify" completed failure 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
echo '{"steps":[]}' >"$fix/jobs.json"
{ required_ctx "mise run verify" COMPLETED '"FAILURE"' true
  printf '{"__typename":"StatusContext","context":"pr-size","state":"PENDING","isRequired":true}\n'
} | required_json >"$fix/required.json"
run_digest "$fix"
expect_rc required_failing 10
expect_has required_failing "required 0/2 pass · fail: mise run verify · pending: pr-size"

# ---- 25. required_unknown: 必須の問い合わせが失敗しても digest は止めない ----------

fix="$(new_fixture required_unknown)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
run_digest "$fix"
expect_rc required_unknown 0
expect_has required_unknown "required unknown"
expect_has required_unknown "VERDICT green"

# ---- 26. logs_error: ログ取得の失敗は gh のエラーを添えて止まる -----------------

fix="$(new_fixture logs_error)"
echo 'failed to create cache dir: read-only file system' >"$fix/log-error.txt"
run_digest "$fix" --logs 123
expect_rc logs_error 1
expect_has logs_error "read-only file system"

# ---- 27. logs_cache: 既定のキャッシュに書けないときは書ける場所に替える ----------

fix="$(new_fixture logs_cache)"
printf 'job\tstep\t2026-01-02T00:00:00.0000000Z error: boom\n' >"$fix/log.txt"
mkdir -p "$fix/home/.cache"; chmod a-w "$fix/home/.cache"
HOME="$fix/home" XDG_CACHE_HOME="" run_digest "$fix" --logs 123
chmod u+w "$fix/home/.cache"
expect_rc logs_cache 0
expect_has logs_cache "error: boom"
grep -q "/gh-cache$" "$fix/.log-cache" 2>/dev/null ||
  failures+=("logs_cache: XDG_CACHE_HOME was not redirected ($(cat "$fix/.log-cache" 2>/dev/null))")

# ---- 28. no_gh_hint: gh の hint を digest に混ぜない ------------------------------

fix="$(new_fixture no_gh_hint)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
run_digest "$fix"
expect_rc no_gh_hint 0
expect_lacks no_gh_hint "hint:"

# ---- 29. checks_mixed_pending: 完了と走行中が混ざっても走行中を数える ------------

fix="$(new_fixture checks_mixed_pending)"
{ check_run "mise run verify" completed success 10
  check_run "Analyze (rust)" in_progress "" 11 | jq -c '.conclusion = null'
  check_run "octocov (coverage diff)" in_progress "" 12 | jq -c '.conclusion = null'
} | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
run_digest "$fix"
expect_rc checks_mixed_pending 12
expect_has checks_mixed_pending "checks 2 pending · 1 success"

# ---- 30. required_unregistered: まだ登録されていない必須チェックを pending と数える

fix="$(new_fixture required_unregistered)"
{ check_run "static (hk / fnox / pitchfork)" completed success 10
  check_run "test (cargo test)" in_progress "" 11 | jq -c '.conclusion = null'
} | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
{ printf '{"__typename":"StatusContext","context":"pr-size","state":"SUCCESS","isRequired":true}\n'
  required_ctx "test (cargo test)" IN_PROGRESS null false
} | required_json >"$fix/required.json"
run_digest "$fix"
expect_rc required_unregistered 12
expect_has required_unregistered "required 1/2 pass · pending: mise run verify (not registered) · optional 1 pending"
# ブランチのルールで必須でない pr-size も、REQUIRED に挙げた名前なら結果で数える。
{ required_ctx "mise run verify" COMPLETED '"SUCCESS"' true
  required_ctx "pr-size" COMPLETED '"SUCCESS"' false
} | required_json >"$fix/required.json"
run_digest "$fix"
expect_rc required_unregistered 12
expect_has required_named "required 2/2 pass"

# ---- 31. logs_mise_prefixed: 実際の gh のログの形（時刻は空白区切り）と、mise の
#          [タスク名] 接頭辞・色付きの行からエラー行を残す -----------------------------

fix="$(new_fixture logs_mise_prefixed)"
E=$'\e'
{ printf 'static\tVerify (mise run verify-static)\t2026-01-02T00:00:01.0000000Z %s[32m%s[2m[deny-check]%s[0m error[vulnerability]: Use-after-free in foo\n' "$E" "$E" "$E"
  printf 'static\tVerify (mise run verify-static)\t2026-01-02T00:00:02.0000000Z %s[36m[shellcheck]%s[0m In scripts/x.sh line 3:\n' "$E" "$E"
  printf 'static\tVerify (mise run verify-static)\t2026-01-02T00:00:03.0000000Z %s[36m[shellcheck]%s[0m      ^-- SC2086 (info): Double quote to prevent globbing\n' "$E" "$E"
  printf 'static\tVerify (mise run verify-static)\t2026-01-02T00:00:04.0000000Z %s[36m[ok]%s[0m Finished in 3.1ms\n' "$E" "$E"
  printf 'static\tVerify (mise run verify-static)\t2026-01-02T00:00:05.0000000Z %s[32m[deny-check]%s[0m %s[31mERROR%s[0m task failed\n' "$E" "$E" "$E" "$E"
  printf 'lint\tVerify (mise run verify-lint)\t2026-01-02T00:00:06.0000000Z [clippy] error[E0382]: borrow of moved value: `cfg`\n'
  printf 'static\tVerify (mise run verify-static)\t2026-01-02T00:00:07.0000000Z ##[error]Process completed with exit code 1.\n'
} >"$fix/log.txt"
run_digest "$fix" --logs 123
expect_rc logs_mise_prefixed 0
expect_has logs_mise_prefixed "[deny-check] error[vulnerability]: Use-after-free in foo"
expect_has logs_mise_prefixed "[shellcheck] In scripts/x.sh line 3:"
expect_has logs_mise_prefixed "SC2086"
expect_has logs_mise_prefixed "[deny-check] ERROR task failed"
expect_has logs_mise_prefixed "[clippy] error[E0382]: borrow of moved value"
expect_lacks logs_mise_prefixed "Finished in"
expect_lacks logs_mise_prefixed "2026-01-02T00"
expect_lacks logs_mise_prefixed "${E}["

# ---- 32〜35. shas 行: head・担当ごとの approve・QA の sha を 1 行で出す -------------
# 指示の前提に書き写す値（skill command-team の「手当て・引き継ぎの前の確認」）。

SH_HEAD=1111111111111111111111111111111111111111
SH_OLD=2222222222222222222222222222222222222222
SH_EDITED=3333333333333333333333333333333333333333

shas_fixture() { # shas_fixture <name>: チェックを緑にし、head を 40 桁にした fixture
  local fix; fix="$(new_fixture "$1")"
  { check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
  echo '{"statuses":[]}' >"$fix/status.json"
  jq --arg h "$SH_HEAD" '.headRefOid = $h' "$fix/pr-view.json" >"$fix/pr-view.new"
  mv "$fix/pr-view.new" "$fix/pr-view.json"
  echo "$fix"
}
review_json() { # review_json <id> <login> <state> <commit> <submitted_at> <body> -> 1 レビューの JSON
  jq -cn --argjson id "$1" --arg login "$2" --arg state "$3" --arg commit "$4" \
         --arg at "$5" --arg body "$6" '
    {id: $id, user: {login: $login, type: (if ($login | endswith("[bot]")) then "Bot" else "User" end)},
     state: $state, commit_id: $commit, submitted_at: $at, body: $body}'
}
qa_comment() { # qa_comment <id> <login> <type> <created_at> <updated_at> <sha> -> QA の合格コメントの JSON
  jq -cn --argjson id "$1" --arg login "$2" --arg type "$3" --arg c "$4" --arg u "$5" --arg sha "$6" '
    {id: $id, user: {login: $login, type: $type}, created_at: $c, updated_at: $u,
     html_url: ("https://github.com/hatai/Pelway/pull/217#issuecomment-\($id)"),
     body: ("QA: pass\nsha: " + $sha + "\nrun: https://github.com/hatai/Pelway/actions/runs/1\n\n- 必須チェック: pass")}'
}

# ---- 32. shas_line: head・担当ごとの最新の Approve・QA の合格の sha を 1 行で出す ------

fix="$(shas_fixture shas_line)"
{ review_json 801 "pelway-review[bot]" CHANGES_REQUESTED "$SH_OLD" "2026-01-02T00:00:00Z" "must-fix がある
Reviewer: agent=codex model=gpt-6.1-terra effort=medium run=1"
  review_json 802 "pelway-review[bot]" APPROVED "$SH_OLD" "2026-01-02T00:10:00Z" "Approve
Reviewer: agent=claude model=claude-opus-5-5 effort=high"
  review_json 803 "pelway-review[bot]" APPROVED "$SH_HEAD" "2026-01-02T01:00:00Z" "Approve
Reviewer: agent=codex model=gpt-6.1-terra effort=medium run=2"
} | jq -s . >"$fix/reviews.json"
qa_comment 804 "pelway-qa[bot]" Bot "2026-01-02T02:00:00Z" "2026-01-02T02:00:00Z" "$SH_HEAD" |
  jq -s . >"$fix/conversation.json"
run_digest "$fix"
expect_has shas_line "shas head=$SH_HEAD approve:codex=$SH_HEAD approve:claude=$SH_OLD approve:devin=none qa=$SH_HEAD"

# ---- 33. shas_qa_edited: 編集された QA の合格は数えず、未編集の最新の合格を出す ---------

fix="$(shas_fixture shas_qa_edited)"
{ qa_comment 811 "pelway-qa[bot]" Bot "2026-01-02T00:00:00Z" "2026-01-02T00:00:00Z" "$SH_OLD"
  qa_comment 812 "pelway-qa[bot]" Bot "2026-01-02T01:00:00Z" "2026-01-02T02:00:00Z" "$SH_EDITED"
} | jq -s . >"$fix/conversation.json"
run_digest "$fix"
expect_has shas_qa_edited "shas head=$SH_HEAD approve:codex=none approve:claude=none approve:devin=none qa=$SH_OLD"
expect_lacks shas_qa_edited "qa=$SH_EDITED"

# 編集されたものしか無ければ none（古い合格を sha の書き換えで現在の合格に見せない）
fix="$(shas_fixture shas_qa_edited_only)"
qa_comment 813 "pelway-qa[bot]" Bot "2026-01-02T00:00:00Z" "2026-01-02T02:00:00Z" "$SH_HEAD" |
  jq -s . >"$fix/conversation.json"
run_digest "$fix"
expect_has shas_qa_edited_only "qa=none"
expect_lacks shas_qa_edited_only "qa=$SH_HEAD"

# ---- 34. shas_qa_other_author: pelway-qa[bot] の Bot 以外が書いた QA: pass は数えない --

fix="$(shas_fixture shas_qa_other_author)"
{ qa_comment 821 hatai User "2026-01-02T00:00:00Z" "2026-01-02T00:00:00Z" "$SH_HEAD"
  qa_comment 822 "pelway-dev[bot]" Bot "2026-01-02T00:01:00Z" "2026-01-02T00:01:00Z" "$SH_HEAD"
  qa_comment 823 pelway-qa User "2026-01-02T00:02:00Z" "2026-01-02T00:02:00Z" "$SH_HEAD"
  qa_comment 824 "pelway-qa[bot]" User "2026-01-02T00:03:00Z" "2026-01-02T00:03:00Z" "$SH_HEAD"
} | jq -s . >"$fix/conversation.json"
run_digest "$fix"
expect_has shas_qa_other_author "shas head=$SH_HEAD approve:codex=none approve:claude=none approve:devin=none qa=none"

# ---- 35. shas_approve_dismissed: DISMISSED の Approve は数えない。担当は末尾行で区別する

fix="$(shas_fixture shas_approve_dismissed)"
{ review_json 831 "pelway-review[bot]" DISMISSED "$SH_OLD" "2026-01-02T00:00:00Z" "Approve
Reviewer: agent=codex model=gpt-6.1-terra effort=medium run=1"
  review_json 832 "pelway-review[bot]" APPROVED "$SH_HEAD" "2026-01-02T01:00:00Z" "Approve
Reviewer: agent=devin model=swe-2-high effort=unknown"
  review_json 833 "pelway-review[bot]" APPROVED "$SH_HEAD" "2026-01-02T01:10:00Z" "Approve
Reviewer: agent=glm model=glm-5.4 effort=unknown"
  review_json 834 "pelway-review[bot]" APPROVED "$SH_HEAD" "2026-01-02T01:20:00Z" "LGTM"
  review_json 835 hatai APPROVED "$SH_HEAD" "2026-01-02T01:30:00Z" "Approve"
} | jq -s . >"$fix/reviews.json"
run_digest "$fix"
expect_rc shas_approve_dismissed 0
expect_has shas_approve_dismissed "shas head=$SH_HEAD approve:codex=none approve:claude=none approve:devin=$SH_HEAD approve:glm=$SH_HEAD approve:unknown=$SH_HEAD qa=none"
expect_lacks shas_approve_dismissed "approve:hatai"

# ---- 36. shas_large_comments: コメントの多い PR でも shas 行を出す ----------------------
# レビューとコメントの JSON を jq の引数に渡すと、コメントが 128 KiB を超える PR で
# 「Argument list too long」になり行が出ない（PR #834 で発生）。

fix="$(shas_fixture shas_large_comments)"
{ for i in $(seq 1 200); do
    jq -cn --argjson id "$((9000 + i))" --arg at "2026-01-02T00:00:00Z" '
      {id: $id, user: {login: "someone", type: "User"}, created_at: $at, updated_at: $at,
       html_url: ("https://github.com/hatai/Pelway/pull/217#issuecomment-\($id)"),
       body: ("a" * 1000)}'
  done
  qa_comment 9400 "pelway-qa[bot]" Bot "2026-01-03T00:00:00Z" "2026-01-03T00:00:00Z" "$SH_HEAD"
} | jq -s . >"$fix/conversation.json"
run_digest "$fix"
expect_has shas_large_comments "shas head=$SH_HEAD approve:codex=none approve:claude=none approve:devin=none qa=$SH_HEAD"
expect_lacks shas_large_comments "Argument list too long"

# ---- 37. external_only: 書き込み権限の無い人の書き込みは URL だけを出す --------------------

external_at='"created_at":"2026-01-02T00:00:00Z","updated_at":"2026-01-02T00:00:00Z"'
external_url="https://github.com/hatai/Pelway/pull/217"
fix="$(new_fixture external_only)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
cat >"$fix/inline.json" <<EOF
[{"id":801,"in_reply_to_id":null,"user":{"login":"stranger","type":"User"},"author_association":"NONE",
  "path":"src/lib.rs","line":1,$external_at,"html_url":"$external_url#discussion_r801","body":"EXT-INLINE"}]
EOF
cat >"$fix/conversation.json" <<EOF
[{"id":802,"user":{"login":"stranger","type":"User"},"author_association":"NONE",
  $external_at,"html_url":"$external_url#issuecomment-802","body":"EXT-CONVO"}]
EOF
cat >"$fix/reviews.json" <<EOF
[{"id":803,"user":{"login":"stranger","type":"User"},"author_association":"NONE","state":"CHANGES_REQUESTED",
  "submitted_at":"2026-01-02T00:00:00Z","html_url":"$external_url#pullrequestreview-803","body":"EXT-REVIEW"}]
EOF
for mode in "" --all --watch; do
  name="external_only${mode:+ $mode}"
  run_digest "$fix" ${mode:+"$mode"}
  expect_rc "$name" 0
  expect_has "$name" "VERDICT green"
  expect_has "$name" "comments 0 inline · 0 conversation (0 noise) · 0 reviews · 0 が返信待ち"
  expect_has "$name" "external 3 件"
  expect_has "$name" "$external_url#discussion_r801"
  expect_has "$name" "$external_url#issuecomment-802"
  expect_has "$name" "$external_url#pullrequestreview-803"
  expect_lacks "$name" "EXT-"
  expect_lacks "$name" "stranger"
  [ ! -s "$fix/seen/hatai-Pelway-217" ] || failures+=("$name: 除いた書き込みが seen に入った")
done

# ---- 38. external_mixed: 共同開発者と bot の書き込みは今までどおり出す ---------------------

fix="$(new_fixture external_mixed)"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
jq -n --arg url "$external_url" '
  [["NONE", "User"], ["CONTRIBUTOR", "User"], ["NONE", "Bot"], ["MEMBER", "User"], ["COLLABORATOR", "User"]]
  | to_entries | map({id: (810 + .key), user: {login: "writer-\(.key)", type: .value[1]},
      author_association: .value[0], created_at: "2026-01-02T00:00:00Z", updated_at: "2026-01-02T00:00:00Z",
      html_url: "\($url)#issuecomment-\(810 + .key)", body: "BODY-\(.key)"})' >"$fix/conversation.json"
run_digest "$fix"
expect_rc external_mixed 11
expect_has external_mixed "external 2 件"
expect_has external_mixed "3 が返信待ち"
for i in 0 1; do expect_lacks external_mixed "BODY-$i"; done
for i in 2 3 4; do expect_has external_mixed "BODY-$i"; done

# ---- 39. own_side_bot: 人のアカウントで見ても、pelway-dev[bot] は実装側の書き手として扱う ----

bot_convo() { # bot_convo <id> <login> <type> <時刻の時> <本文>
  jq -n --argjson id "$1" --arg login "$2" --arg type "$3" --arg at "2026-01-02T$4:00:00Z" --arg body "$5" --arg url "$external_url" '
    {id: $id, user: {login: $login, type: $type}, author_association: "NONE", created_at: $at, updated_at: $at,
     html_url: "\($url)#issuecomment-\($id)", body: $body}'
}
fix="$(new_fixture own_side_bot)"
echo hatai >"$fix/viewer"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
{ bot_convo 821 "pelway-dev[bot]" Bot 00 "DEV-NOTE"
  bot_convo 822 "pelway-review[bot]" Bot 01 "REVIEW-RESULT"; } | jq -s . >"$fix/conversation.json"
run_digest "$fix"
expect_rc own_side_bot 11
expect_has own_side_bot "1 が返信待ち"
expect_has own_side_bot "REVIEW-RESULT"
expect_lacks own_side_bot "DEV-NOTE"

# pelway-dev[bot] が permalink を引用して返信すると閉じる。
bot_convo 823 "pelway-dev[bot]" Bot 02 "対応しました $external_url#issuecomment-822" |
  jq -s --slurpfile old "$fix/conversation.json" '$old[0] + .' >"$fix/next.json"
mv "$fix/next.json" "$fix/conversation.json"
run_digest "$fix"
expect_rc own_side_bot_reply 0
expect_has own_side_bot_reply "0 が返信待ち"

# ---- 40. own_side_bot_inline: インラインのスレッドでも pelway-dev[bot] を実装側の書き手として扱う ----

bot_inline() { # bot_inline <id> <返信先の id か null> <login> <時刻の時> <本文>
  jq -n --argjson id "$1" --argjson root "$2" --arg login "$3" --arg at "2026-01-02T$4:00:00Z" --arg body "$5" '
    {id: $id, in_reply_to_id: $root, user: {login: $login, type: "Bot"}, author_association: "NONE",
     path: "src/lib.rs", line: 42, created_at: $at, updated_at: $at, body: $body}'
}
fix="$(new_fixture own_side_bot_inline)"
echo hatai >"$fix/viewer"
{ check_run "mise run verify" completed success 10; } | jq -s '{check_runs: .}' >"$fix/check-runs.json"
echo '{"statuses":[]}' >"$fix/status.json"
{ bot_inline 841 null "pelway-review[bot]" 00 "ANSWERED-FINDING"
  bot_inline 842 841 "pelway-dev[bot]" 01 "対応しました"
  bot_inline 843 null "pelway-dev[bot]" 00 "DEV-THREAD"
  bot_inline 844 null "pelway-review[bot]" 00 "OPEN-FINDING"
  # レビュー担当の追記は、実装側の返信に数えない。
  bot_inline 845 844 "pelway-review[bot]" 01 "補足"; } | jq -s . >"$fix/inline.json"
run_digest "$fix"
expect_rc own_side_bot_inline 11
expect_has own_side_bot_inline "1 が返信待ち"
expect_has own_side_bot_inline "OPEN-FINDING"
expect_lacks own_side_bot_inline "ANSWERED-FINDING"
expect_lacks own_side_bot_inline "DEV-THREAD"

# ---- 41〜44. 同じアカウントが投稿したレビュー結果（1 行目が `<!-- ai-review `） --------------

review_body() { # review_body <fix の件数> <「この PR で直す」の節の中身>
  printf '<!-- ai-review round=1 fix=%s issue=1 skip=0 -->\n対象: `abc`\n\n## この PR で直す\n%s\n\n## 別の Issue\n- `b.rs:2` OTHER-ISSUE\n\nReviewer: agent=claude model=x\n' "$1" "$2"
}
own_review_fixture() { # own_review_fixture <name> <login> <type> <本文>: hatai で見る PR にレビュー結果を 1 件置く
  fix="$(new_fixture "$1")"
  echo hatai >"$fix/viewer"
  check_run "mise run verify" completed success 10 | jq -s '{check_runs: .}' >"$fix/check-runs.json"
  echo '{"statuses":[]}' >"$fix/status.json"
  bot_convo 851 "$2" "$3" 01 "$4" | jq -s 'map(.author_association = "OWNER")' >"$fix/conversation.json"
}
add_convo() { # add_convo <id> <時刻の時> <本文>: 同じアカウントの後続のコメントを足す
  bot_convo "$1" hatai User "$2" "$3" |
    jq -s --slurpfile old "$fix/conversation.json" '$old[0] + map(.author_association = "OWNER")' >"$fix/next.json"
  mv "$fix/next.json" "$fix/conversation.json"
}

# ---- 41. own_review_open: 「この PR で直す」があり、応答が無ければ返信待ちに出す ------------------

own_review_fixture own_review_open hatai User "$(review_body 1 '- (c) `a.rs:1` MUST-FIX')"
add_convo 852 02 "permalink の無い後続のコメント"
run_digest "$fix"
expect_rc own_review_open 11
expect_has own_review_open "1 が返信待ち"
expect_has own_review_open "MUST-FIX"
expect_has own_review_open "VERDICT open-comments"

# ---- 42. own_review_answered: permalink を含む後続のコメントで閉じ、後の編集で開き直る ----------

add_convo 853 03 "直しました $external_url#issuecomment-851"
run_digest "$fix"
expect_rc own_review_answered 0
expect_has own_review_answered "0 が返信待ち"
jq 'map(if .id == 851 then .updated_at = "2026-01-02T04:00:00Z" else . end)' "$fix/conversation.json" >"$fix/next.json"
mv "$fix/next.json" "$fix/conversation.json"
run_digest "$fix"
expect_rc own_review_edited 11

# ---- 43. review_no_fix: 「この PR で直す」が 0 件のレビュー結果は、だれの名義でも出さない ---------

for none in 'なし' '- なし' '- なし。1 回目の指摘は直っている'; do
  for author in "hatai User" "pelway-review[bot] Bot"; do
    name="review_no_fix ($author: $none)"
    own_review_fixture review_no_fix "${author% *}" "${author#* }" "$(review_body 0 "$none" | sed 's/$/\r/')"
    run_digest "$fix"
    expect_rc "$name" 0
    expect_has "$name" "0 が返信待ち"
  done
done
# レビューの結果として扱わない bot は、同じ形の本文でも隠さない。
own_review_fixture review_no_fix_other_bot "other-app[bot]" Bot "$(review_body 0 なし)"
run_digest "$fix"
expect_rc review_no_fix_other_bot 11

# ---- 44. own_review_mismatch: 0 件と読み切れないレビュー結果は隠さない --------------------------

own_review_fixture own_review_mismatch hatai User "$(review_body 0 '- (a) `a.rs:1` HIDDEN-FIX')"
run_digest "$fix"
expect_rc own_review_mismatch 11
own_review_fixture own_review_no_section hatai User '<!-- ai-review round=1 fix=2 issue=0 skip=0 -->'
run_digest "$fix"
expect_rc own_review_no_section 11
own_review_fixture own_review_zero_no_section hatai User '<!-- ai-review round=1 fix=0 issue=0 skip=0 -->'
run_digest "$fix"
expect_rc own_review_zero_no_section 11
own_review_fixture own_review_bad_heading hatai User "$(review_body 0 '- (a) `a.rs:1` HIDDEN-FIX' | sed 's/^## この PR で直す/## このPRで直す/')"
run_digest "$fix"
expect_rc own_review_bad_heading 11
own_review_fixture own_review_no_count hatai User '<!-- ai-review round=1 -->'
run_digest "$fix"
expect_rc own_review_no_count 11

# ---- 結果 -------------------------------------------------------------------

if [ "${#failures[@]}" -gt 0 ]; then
  printf 'pr-digest.test: %d failure(s)\n' "${#failures[@]}"
  printf '  - %s\n' "${failures[@]}"
  exit 1
fi
echo "pr-digest.test: ok"
