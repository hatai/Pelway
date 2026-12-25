#!/usr/bin/env bash
# mise run script-test の本体。テストの列挙を glob 収集で行い、テスト追加のたびに
# mise.toml の同一行を編集して衝突するのを防ぐ（Issue #342）。
# 収集対象（いずれもルートからの相対パス）:
#   - scripts/tests/*.test.sh
#   - .agents/skills/<name>/*.test.sh（スキル同梱テスト。.claude/skills/<name> は
#     .agents/skills/<name> への symlink なため、.agents 側だけを収集して二重実行を避ける）
#   - scripts/demo-check/selftest.sh（glob で拾えないため明示）
# 使い方: scripts/script-test.sh [--list] [--shard <m>/<n>] [--jobs <n>] [--only <path>]... [--only-from <file>] [<root>]
# 終了コード: 0 = 全テスト合格、1 = 失敗したテストあり、2 = 引数の誤りまたは収集不能
set -uo pipefail

usage_text="usage: $0 [--list] [--shard <m>/<n>] [--jobs <n>] [--only <path>]... [--only-from <file>] [<root>]"

usage() { echo "$usage_text" >&2; exit 2; }

help() {
  cat <<EOF
$usage_text

script-test タスクの本体。テストを収集して実行する。失敗しても残りのテストを
走らせ、最後に失敗をまとめて報告する。

収集対象:
  scripts/tests/*.test.sh          scripts/ のシェルスクリプトのテスト
  .agents/skills/<name>/*.test.sh  スキル同梱テスト
  scripts/demo-check/selftest.sh   demo-check の自己テスト（明示）

テストを追加するときは上記の置き場に *.test.sh を置くだけでよく、mise.toml の編集は不要。

options:
  --list            収集したテストの相対パスを 1 行 1 つで出力して終了する（実行しない）
  --shard <m>/<n>   収集したテストを n 個に分け、m 番目（1 以上 m 以下、m は n 以下）の
                    分だけを対象にする。分け方は、収集結果をバイト順に並べた一覧の
                    0 始点の行番号を n で割った余りが m - 1 になる行。
                    全シャードの和が一覧と等しく、シャード間で重ならない。
                    --list と併用したときはその分だけを出力する。
                    CI（verify ワークフロー）が script-test を複数ジョブで並列に
                    走らせるときに使う（Issue #1160）。
  -j, --jobs <n>    並列実行数（1 以上の整数。既定: PELWAY_SCRIPT_TEST_JOBS または 1）。
  --only <path>     実行対象を指定した相対パスだけに絞る（繰り返し指定可）。
                    収集対象外のパスが 1 つでもあれば 2 で終了し、テストは実行しない。
  --only-from <f>   実行対象を改行区切りのファイル f（- なら標準入力）から読む（空行は無視）。
  <root>            収集と実行のルート（既定: カレントディレクトリ）
  -h, --help        この使い方を標準出力に出して終了する

終了コード: 0 = 全テスト合格、1 = 失敗したテストあり、2 = 引数の誤りまたは収集不能
EOF
  exit 0
}

root=""
list_only=0
shard_m=""
shard_n=""
jobs=""
only_used=0
only_paths=()
while (($#)); do
  case "$1" in
    -h|--help) help ;;
    --list) list_only=1; shift ;;
    --shard)
      # 値は次の引数。<m>/<n> の m、n は先頭に 0 を持たない 1 以上の整数で、m は n 以下。
      # 2 回指定されたときも引数の誤りにする（root と同じ）。
      (($# >= 2)) || usage
      [[ -z "$shard_n" ]] || usage
      [[ "${2:-}" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] || usage
      shard_m="${BASH_REMATCH[1]}"
      shard_n="${BASH_REMATCH[2]}"
      ((shard_m <= shard_n)) || usage
      shift 2 ;;
    -j|--jobs)
      (($# >= 2)) || usage
      [[ -z "$jobs" ]] || usage
      [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || usage
      jobs="$2"
      shift 2 ;;
    --only)
      (($# >= 2)) || usage
      only_used=1
      only_paths+=("$2")
      shift 2 ;;
    --only-from)
      (($# >= 2)) || usage
      only_used=1
      [[ "$2" == "-" || -r "$2" ]] || { echo "script-test: --only-from ファイルを読めない: $2" >&2; exit 2; }
      while IFS= read -r line || [[ -n "$line" ]]; do [[ -z "$line" ]] || only_paths+=("$line"); done < <(if [[ "$2" == "-" ]]; then cat; else cat -- "$2"; fi)
      shift 2 ;;
    -*) usage ;;
    *) [[ -z "$root" ]] || usage; root="$1"; shift ;;
  esac
done

jobs="${jobs:-${PELWAY_SCRIPT_TEST_JOBS:-1}}"
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "script-test: jobs が不正: $jobs" >&2; exit 2; }

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
resolve_bun() {
  local p real
  if p="$(type -P bun 2>/dev/null)"; then
    real="$(readlink -f "$p" 2>/dev/null || true)"
    [[ -n "$real" && "${real##*/}" != mise && "${real##*/}" != mise.exe ]] && { printf '%s\n' "$p"; return 0; }
  fi
  command -v mise >/dev/null 2>&1 && (cd "$script_dir/.." && mise which bun 2>/dev/null) && return 0
  type -P bun 2>/dev/null
}

cd "${root:-.}" || { echo "script-test: ルート $root に移動できない" >&2; exit 2; }

# 収集したテストの相対パスを 1 行 1 つ、バイト順（LC_ALL=C）で出す。
# 実行順序に依存するテストは無い（テストはそれぞれ一時ディレクトリの中で閉じて動く。
# docs/agents/skill-helpers.md「テストの置き場と実行方法」）。並びは収集結果の
# 再現性のためにだけ決める。
collect() {
  local t
  local -a found=()
  shopt -s nullglob
  for t in scripts/tests/*.test.sh .agents/skills/*/*.test.sh; do
    found+=("$t")
  done
  shopt -u nullglob
  if [[ ! -f scripts/demo-check/selftest.sh ]]; then
    echo "script-test: scripts/demo-check/selftest.sh が無い（収集対象の置き場を確かめる）" >&2
    return 1
  fi
  found+=("scripts/demo-check/selftest.sh")
  ((${#found[@]})) || { echo "script-test: テストが 1 つも見つからない" >&2; return 1; }
  printf '%s\n' "${found[@]}" | LC_ALL=C sort
}

collected="$(collect)" || exit 2
mapfile -t tests <<<"$collected"

if ((only_used)); then
  declare -A collected_set=() wanted_set=()
  for t in "${tests[@]}"; do collected_set["$t"]=1; done
  for p in ${only_paths[@]+"${only_paths[@]}"}; do
    [[ -n "${collected_set[$p]:-}" ]] || { echo "script-test: 対象外のテストが指定されました: $p" >&2; exit 2; }
    wanted_set["$p"]=1
  done
  selected=()
  for t in "${tests[@]}"; do [[ -n "${wanted_set[$t]:-}" ]] && selected+=("$t"); done
  tests=(${selected[@]+"${selected[@]}"})
fi

# --shard <m>/<n>: バイト順に並べた一覧の 0 始点の行番号を n で割った余りが m - 1 の行だけを残す。
# どのシャードでも同じ一覧から選ぶため、全シャードの和が一覧と等しく、シャード間で重ならない
# （scripts/tests/script-test.test.sh）。選ぶ行が無いシャード（行数より n が大きい）は 0 件になる。
if [[ -n "$shard_n" ]]; then
  selected=()
  for i in "${!tests[@]}"; do
    ((i % shard_n == shard_m - 1)) && selected+=("${tests[i]}")
  done
  tests=(${selected[@]+"${selected[@]}"})
fi

if ((list_only)); then
  # 選ぶ行が無いシャードでは何も出さない（printf は引数が無いときも改行を 1 つ出すため）。
  ((${#tests[@]})) && printf '%s\n' "${tests[@]}"
  exit 0
fi

# 集計の行には、シャードを指定したときはそのシャードを添える（CI のログでどのジョブの
# 集計か分けるため）。指定しないときの形は従来どおり。
shard_note=""
[[ -z "$shard_n" ]] || shard_note=" (shard $shard_m/$shard_n)"

if ((${#tests[@]} == 0)); then
  printf 'script-test: 0 tests ok%s\n' "$shard_note"
  exit 0
fi

# root は権限の無いファイルやディレクトリにも書けるため、「書けないとき」を確かめるテストが失敗する。
# root で呼ばれたら（クラウドの作業環境など）、自分を uid 1000 に見せるユーザー名前空間の中で走らせる。
# 作業ツリーの持ち主も root であることが前提。持ち主は同じ uid 1000 に見えるので、読み書きはそのままでき、chmod は効く。
run=()
if ((EUID == 0)); then
  run=(unshare --user --map-user=1000 --map-group=1000 --)
  if ! "${run[@]}" true 2>/dev/null; then
    echo "script-test: ユーザー名前空間を作れないため root のまま実行します（権限を確かめるテストは失敗します）" >&2
    run=()
  fi
fi

if ((jobs > 1 && ${#tests[@]} > 1)); then
  bun_bin="$(resolve_bun)" || { echo "script-test: bun が見つかりません" >&2; exit 2; }
  printf '%s\0' "${tests[@]}" | ${run[@]+"${run[@]}"} "$bun_bin" -e '
const jobs = Number(Bun.argv[1]), note = Bun.argv[2] ?? "";
const tests = (await new Response(Bun.stdin.stream()).text()).split("\0").filter(Boolean);
const failed = new Set();
const times = [];
let next = 0;
async function worker() {
  while (next < tests.length) {
    const t = tests[next++];
    const t0 = performance.now();
    const p = Bun.spawn(["bash", "-c", "exec bash \"$1\" 2>&1", "_", t], { stdout: "pipe" });
    const [out, rc] = await Promise.all([new Response(p.stdout).text(), p.exited]);
    process.stdout.write(`=== ${t} ===\n${out}${out && !out.endsWith("\n") ? "\n" : ""}`);
    times.push([Math.round((performance.now() - t0) / 1000), t]);
    if (rc !== 0) { failed.add(t); process.stderr.write(`FAIL ${t}\n`); }
  }
}
await Promise.all(Array.from({ length: Math.min(jobs, tests.length) }, worker));
// 並列では出力が終わった順に並び、ログの時刻から所要時間を読めないため、遅いものを出す。
times.sort((a, b) => b[0] - a[0]);
console.log("script-test: slowest" + note + "\n" + times.slice(0, 5).map(([s, t]) => `  ${s}s ${t}\n`).join("").trimEnd());
if (failed.size) {
  const ord = tests.filter((t) => failed.has(t));
  process.stderr.write(`script-test: ${ord.length}/${tests.length} failed${note}\n` + ord.map((t) => `  ${t}\n`).join(""));
  process.exit(1);
}
console.log(`script-test: ${tests.length} tests ok${note}`);
' "$jobs" "$shard_note"
  exit $?
fi

failures=()
for t in "${tests[@]}"; do
  echo "=== $t ==="
  if ! ${run[@]+"${run[@]}"} bash "$t"; then
    echo "FAIL $t" >&2
    failures+=("$t")
  fi
done

if ((${#failures[@]})); then
  printf 'script-test: %s/%s failed%s\n' "${#failures[@]}" "${#tests[@]}" "$shard_note" >&2
  printf '  %s\n' "${failures[@]}" >&2
  exit 1
fi
printf 'script-test: %s tests ok%s\n' "${#tests[@]}" "$shard_note"
