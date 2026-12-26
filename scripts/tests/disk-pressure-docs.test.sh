#!/usr/bin/env bash
# ディスクが逼迫したときに指揮役が検知して人間に依頼する手順（Issue #398）の文言を固定するテスト。
# 位置づけ: 文言が文書に存在することだけを確かめる決定的な検査（wording pin、存在の確認）であり、
# 手順の意味や整合性は評価しない（AGENTS.md「LLM judges」。意味の確認は PR 本文での引用と
# skill review-pr のレビューで行う）。文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RUNBOOK="$ROOT/docs/agents/grokbot-runbook.md"
SPEC="$ROOT/docs/superpowers/specs/agent-team.md"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF -- "$p" "$file"; then
      failures+=("$name: ${file#"$ROOT"/} に無い: $p")
    fi
  done
}

# section <name> <file> <開始の見出し> — 見出しから次の同位の見出しまでの行を標準出力に出す。
section() {
  awk -v start="$3" '
    index($0, start) == 1 { in_sec = 1; next }
    in_sec && /^#{1,2} / { exit }
    in_sec { print }
  ' "$2"
}

scratch="$(mktemp)"
trap 'rm -f "$scratch"' EXIT
section cleanup "$RUNBOOK" '## 9. 片付け' >"$scratch"
S="$scratch"

# ディスクの逼迫の定義。
check define_pressure "$S" \
  '`df -h ~/.t3/worktrees/Pelway` の Avail（空き容量）が 100GB 以下'

# T3 のスレッドとして動く指揮役は毎回の巡回で空き容量を見る。クラウドの Grok Bot は df を実行できない。
check patrol_df "$S" \
  'T3 のスレッドとして動いている指揮役は毎回の巡回で空き容量を確認する' \
  'クラウドの Grok Bot は `df` を実行できない'

# きっかけは 2 つ。
check triggers "$S" \
  '空き容量がしきい値を下回ること' \
  '`No space left on device`'

# 指揮役は worktree を消さない。dry-run と削除は人間がホストで行う。
check human_runs "$S" \
  '指揮役は worktree を消さない' \
  'dry-run と削除は人間がホストで行う'

# 人間がホストで行う手順。
check human_steps "$S" \
  'mise run agent-worktree-prune -- --dry-run' \
  '`agent:working` が付いた open の Issue' \
  '「消す worktree」に入っていないことを確かめる' \
  'mise run agent-worktree-prune -- --yes' \
  '`--auto` は使わない'

# 指揮役の依頼の形。
check request_shape "$S" \
  '「hatai 待ち」に 1 行' \
  '`t3_worktree_list`' \
  '空き容量がしきい値を下回っている間は載せ続け、上回ったら外す' \
  '「7. エスカレーションと停滞」のエスカレーション手順 3'

# 実行後の報告。
check after_run "$S" \
  '消した worktree の件数' \
  '残した worktree の件数' \
  '`df` で使用率を実測し' \
  '「8. まとめ」の「人間の判断待ち」' \
  '`No space left on device` が出た Issue があれば、その Issue にコメントする'

# 変更前からある文（Grok Bot は消さない、毎時のデーモンが消す、残りは人間）が同じ意味で残っている。
check keep_meaning "$S" \
  '- Grok Bot はスレッドと worktree を消さない' \
  'pitchfork のデーモン `agent-worktree-prune` が毎時消す' \
  '残ったものは人間が `mise run agent-worktree-prune` で整理する'

# 定期巡回の箇条書きから「9. 片付け」の空き容量の確認への参照。
patrol="$(section patrol "$RUNBOOK" '### 指揮役の定期巡回（スケジュール起床）')"
grep -F -- '「9. 片付け」' <<<"$patrol" | grep -qF -- '空き容量' || failures+=("patrol_reference: 定期巡回の箇条書きに「9. 片付け」の空き容量の確認への参照が無い")

# 仕様の入口A の worktree の項から runbook「9. 片付け」への参照。
check spec_reference "$SPEC" \
  '`docs/agents/grokbot-runbook.md` の「9. 片付け」'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "disk-pressure-docs: ok"
