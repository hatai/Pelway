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

# section <file> <開始の見出し> — 見出しから次の ## の見出しまでの行を標準出力に出す。
section() {
  awk -v start="$2" '
    index($0, start) == 1 { in_sec = 1; next }
    in_sec && /^## / { exit }
    in_sec { print }
  ' "$1"
}

# lines_with <file> <pattern...> — どの pattern にも当たる行だけを残す。
lines_with() {
  local file="$1"
  shift
  local p
  for p in "$@"; do
    grep -F -- "$p" "$file" || return
  done
}

# pressure — 「9. 片付け」の節のうち、ディスクの逼迫のブロック（見出しの行から最後の項まで）。
# ブロックの外にある同じ語（settle の条件の「消す worktree」など）を拾わないように、範囲を絞る。
scratch="$(mktemp)"
trap 'rm -f "$scratch"' EXIT
section "$RUNBOOK" '## 9. 片付け' | sed -n '/^ディスクの逼迫/,/その Issue にコメントする$/p' >"$scratch"
S="$scratch"
[ -s "$S" ] || failures+=("pressure_block: 「9. 片付け」にディスクの逼迫のブロックが無い")

# ディスクの逼迫の定義。
check define_pressure "$S" \
  '逼迫の定義: `df -h ~/.t3/worktrees/Pelway` の Avail（空き容量）が 100GB 以下'

# T3 のスレッドとして動く指揮役は毎回の巡回で空き容量を見る。クラウドの Grok Bot は df を実行できない。
check patrol_df "$S" \
  'T3 のスレッドとして動いている指揮役は毎回の巡回で空き容量を確認する' \
  'クラウドの Grok Bot は `df` を実行できないので、`No space left on device` の報告だけをきっかけにする'

# きっかけは 2 つ。
check triggers "$S" \
  'きっかけは 2 つある' \
  '1 つ目は空き容量がしきい値を下回ること' \
  '2 つ目は実装スレッドの報告または PR 本文に `No space left on device` があること'

# 指揮役は worktree を消さない。dry-run と削除は人間がホストで行う。
check human_runs "$S" \
  '指揮役は worktree を消さない' \
  'dry-run と削除は人間がホストで行う'

# 人間がホストで行う手順。
check human_steps "$S" \
  '`mise run agent-worktree-prune -- --dry-run` で一覧を見る' \
  '作業中の Issue（`agent:working` が付いた open の Issue）の worktree が「消す worktree」に入っていないことを確かめる' \
  '`mise run agent-worktree-prune -- --yes` を実行する' \
  '`--auto` は使わない'

# 指揮役の依頼の形。
check request_shape "$S" \
  '「判断待ち」の「hatai 待ち」に 1 行載せる' \
  'worktree パスの一覧（`t3_worktree_list` で調べたもの）を報告に添える' \
  '空き容量がしきい値を下回っている間は載せ続け、上回ったら外す' \
  '「7. エスカレーションと停滞」のエスカレーション手順 3 と同じ方法で部屋に 1 行知らせる'

# 実行後の報告。
check after_run "$S" \
  '「消した worktree の件数」と「残した worktree の件数」を伝える' \
  '`df` で使用率を実測し' \
  '一覧にあった作業中の worktree が残っていることを確かめる' \
  '結果を巡回記録と次回の「8. まとめ」の「人間の判断待ち」に書く' \
  '`No space left on device` が出た Issue があれば、その Issue にコメントする'

# 変更前からある文（Grok Bot は消さない、毎時のデーモンが消す、残りは人間）が同じ意味で残っている。
# ここだけは節全体を見る。
section "$RUNBOOK" '## 9. 片付け' >"$scratch"
check keep_meaning "$S" \
  '- Grok Bot はスレッドと worktree を消さない' \
  'pitchfork のデーモン `agent-worktree-prune` が毎時消す' \
  '残ったものは人間が `mise run agent-worktree-prune` で整理する'

# 定期巡回の箇条書きから「9. 片付け」の空き容量の確認への参照。
section "$RUNBOOK" '### 指揮役の定期巡回（スケジュール起床）' | grep -E '^- ' >"$scratch"
lines_with "$S" '「9. 片付け」' '空き容量' >"$scratch.tmp" || failures+=("patrol_reference: 定期巡回の箇条書きに「9. 片付け」の空き容量の確認への参照が無い")
rm -f "$scratch.tmp"

# 仕様の入口A の項 8（worktree の片付け）から runbook「9. 片付け」への参照。項 8 の行だけを調べる。
grep -E '^8\. 終わった worktree は' "$SPEC" >"$scratch"
[ -s "$S" ] || failures+=("spec_item8: agent-team.md の入口A に項 8（終わった worktree）が無い")
lines_with "$S" '`docs/agents/grokbot-runbook.md` の「9. 片付け」' >"$scratch.tmp" || failures+=("spec_reference: 項 8 に runbook の「9. 片付け」への参照句が無い")
rm -f "$scratch.tmp"

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "disk-pressure-docs: ok"
