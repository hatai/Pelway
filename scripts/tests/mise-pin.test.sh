#!/usr/bin/env bash
# workflow が固定する mise 本体の版の検査（Issue #904）。 mise は 2026.11.5 では HTTP 618（release の download URL のキャッシュ済み 302 の JWT 失効）を成功扱いし、エラーページをダウンロードとして保存していた（jdx/mise #16284）。v2026.12.0 が これをリトライする（jdx/mise #16283）。そのため:
#   - jdx/mise-action を使う step には .with.version があり、workflow 内でも workflow 間でも、v2026.12.0 以降のただ一つの版であること（テキストの行集めでは step と対応付かず、 env や別 action の version で埋め合わせられるため、yq で step に対応付けて検査する）
#   - 各 Setup mise ステップの直後に Assert mise version があり、同じ版を検証すること （順序と数を job ごとの step 列で検査する。ファイル全体の総数だと job 間の相殺を、 件数の一致だけだと順序の崩れを検出できない）。Assert を置く設計にしていない mise-bump.yml はファイル名で例外にする
#   - Assert の run は `bash scripts/assert-mise-version.sh <YYYY.M.P>` の 1 コマンドだけであること。比較はスクリプト内で版の項目の完全一致で行い（grep の部分一致では 2026.12.1 と 2026.12.10 が当たる）、run 全体を厳密な形に照合するため、不一致でも 正常終了する追加の処理を紛れ込ませられない
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()
MIN_MAJOR=2026 MIN_MINOR=12
ver_ge() {
  local a="$1" b="$2"
  if [[ "${a%%.*}" -gt "${b%%.*}" ]]; then return 0; fi
  [[ "${a%%.*}" -eq "${b%%.*}" && "${a#*.}" -ge "${b#*.}" ]]
}; ASSERT_EXEMPT="mise-bump.yml"
# setup_versions <file>: 式の共通部分。mise-action の step の .with.version を 1 step につき 1 行の base64 で出す（with が無い・version が無い step は MISSING、 空文字列の step は EMPTY。空文字列のまま @base64 に通すと出力が空行になり、抽出の read と workflow 間比較の集計の両方をすり抜けるため、欠損と同じく sentinel にする）。 yq で parse するのは、テキストの行集めだと env や別 action の version: で件数を埋め合わせられるため。base64 は、リテラルブロックなど複数行の値を 1 つの値のまま 検査するため（改行で分けると、各行が形式に合う複数行の値が有効な pin に見える。Action に渡るのは改行を含む 1 つの値で、版としては無効）。 文字列でない値（数値など）は @base64 が落ちる前に BADTYPE:<値> にする。Action 名の大文字・小文字は GitHub が同一 Action として解決するため（actions.lock の 照合も小文字に揃える）、対象判定と抽出はどちらも downcase で揃えて照合する。 アンカー・エイリアス（uses: *a）も GitHub は参照先を解決して実行するため、explode(.) で解決してから照合する（未解決のままでは参照先が検査をすり抜ける）。 step の探索は直下の step と parallel の中を列挙する（直下だけだと parallel の中の uses が 対象判定と版抽出の両方から漏れ、`..` だと env や Action 入力の同名キーを誤認する）。GitHub Actions は parallel 内の step を並列に実行するため、 parallel の中にある Setup・Assert は順序を保証できず別の違反にする。
setup_versions() {
  yq -r 'explode(.) | (..) |= (if tag == "!!map" then (to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) else . end) | .jobs[].steps[]? | (., .parallel[]?) | select((.uses? // "") | downcase | test("^jdx/mise-action/?@")) | (.with.version // "MISSING") | if tag == "!!str" then (if . == "" then "EMPTY" else . end) else "BADTYPE:" + tostring end | @base64' "$1"
}; check_file() {
  local f="$1" base found=0 njobs i jname v pin="" uniq a raw b64
  local versions=(); base="$(basename "$f")"
  njobs="$(yq 'explode(.) | (..) |= (if tag == "!!map" then (to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) else . end) | .jobs | length' "$f")"; for ((i = 0; i < njobs; i++)); do
    jname="$(yq -r "explode(.) | (..) |= (if tag == \"!!map\" then (to_entries | map({\"key\": (.key | downcase), \"value\": .value}) | from_entries) else . end) | .jobs | to_entries[$i] | .key" "$f")"
    if ! raw="$(yq -r 'explode(.) | (..) |= (if tag == "!!map" then (to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) else . end) | .jobs | to_entries['"$i"'] | .value.steps[]? | (., .parallel[]?) | select((.uses? // "") | downcase | test("^jdx/mise-action/?@")) | (.with.version // "MISSING") | if tag == "!!str" then (if . == "" then "EMPTY" else . end) else "BADTYPE:" + tostring end | @base64' "$f")"; then
      printf '%s: job %s で .with.version の抽出に失敗した\n' "$f" "$jname"
      found=1
    elif [[ -n "$raw" ]]; then
      while IFS= read -r b64; do
        v="$(printf '%s' "$b64" | base64 -d)"
        if [[ "$v" == "MISSING" || "$v" == "EMPTY" ]]; then printf '%s: job %s の mise-action の .with.version が無いか空\n' "$f" "$jname"; found=1; continue; fi
        if [[ "$v" == "BADTYPE:"* ]]; then printf '%s: job %s の mise-action の .with.version が文字列でない（%s）\n' "$f" "$jname" "${v#BADTYPE:}"; found=1; continue; fi
        if [[ ! "$v" =~ ^v?[0-9]{4}\.[0-9]+\.[0-9]+$ ]]; then printf '%s: job %s の mise-action の .with.version が YYYY.M.P 形式でない（%s）\n' "$f" "$jname" "$v"; found=1; continue; fi
        versions+=("${v#v}")
      done <<< "$raw"; fi
    # Assert は Setup の直後になければならない。step 列を S（mise-action）・A（Assert）・-（その他）に写し、SA の対を除いた残りに S・A があれば違反（順序の崩れと数の不一致の両方を検出する。 ファイル全体の総数だと job 間の相殺を、件数の一致だけだと順序の崩れを検出できない）。
    local seq rest; if ! seq="$(yq -r "explode(.) | (..) |= (if tag == \"!!map\" then (to_entries | map({\"key\": (.key | downcase), \"value\": .value}) | from_entries) else . end) | [.jobs | to_entries[$i] | .value.steps[]? | if ((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) then \"S\" elif .name == \"Assert mise version\" then \"A\" else \"-\" end] | join(\"\")" "$f")"; then printf '%s: job %s で step 列の抽出に失敗した\n' "$f" "$jname"; found=1; continue; fi; rest="${seq//SA/}"
    if [[ "$rest" =~ A || ( " $ASSERT_EXEMPT " != *" $base "* && "$rest" =~ S ) ]]; then printf '%s: job %s で Setup mise の直後に Assert mise version が無いか、数が合わない（step 列: %s）\n' "$f" "$jname" "$seq"; found=1; fi
  done
  if [[ "${#versions[@]}" -gt 0 ]]; then
    uniq="$(printf '%s\n' "${versions[@]}" | sort -u)"; if [[ "$(printf '%s\n' "$uniq" | grep -c .)" -gt 1 ]]; then printf '%s: mise-action の .with.version が 1 つの YYYY.M.P ではない（%s）\n' "$f" "$(printf '%s ' "${versions[@]}")"; return 1; fi
    pin="$uniq"
    if ! ver_ge "${pin%.*}" "$MIN_MAJOR.$MIN_MINOR"; then printf '%s: mise %s は v%s.%s.0 未満（HTTP 618 をリトライしない）\n' "$f" "$pin" "$MIN_MAJOR" "$MIN_MINOR"; found=1; fi
  fi
  # Assert step は名前で特定し、実効性を検査する。`.run` に文字列が含まれるだけでは、`|| true` で握り潰す・echo やコメントに書く・`if: false` や continue-on-error で 無効化する配置を検出できない（nightly は PR チェックで実際の Assert が走らないため、 この静的検査が唯一の防衛）。違反の判定は yq の中でタグとして出し、区切り文字や欠損マーカーと値の 衝突で読み違えないようにする。`//` は false を既定値に置き換えるため、キーの有無は has(.) で調べる。 静的検査の範囲は YAML の env キーまで。先行 step が GITHUB_ENV・GITHUB_PATH に書く実行時の環境変更は追えないため信頼する。許す job の if は workflow と job にひも付ける: ドラフト抑止は nightly 以外、coverage の main/dispatch 限定は verify.yml の coverage job だけ（hk-all に別の workflow の条件を付けて定期実行から外すことを防ぐ）。
  local j na2 tags expected=""; [[ -z "$pin" ]] || expected="bash scripts/assert-mise-version.sh ${pin}"
  if ! tags="$(BASE="$base" yq -r 'explode(.) | (..) |= (if tag == "!!map" then (to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) else . end) | [if (((.defaults.run // {}) | has("shell")) or ((.defaults.run // {}) | has("working-directory"))) then "WDEF" else "" end, if ([.jobs[].steps[]? | (., .parallel[]?) | select(.name? == "Assert mise version")] | length) > 0 then "NASRT" else "" end, if (strenv(BASE) == "nightly.yml" and (((.on // {}) | type) != "!!map" or ([.on.schedule[]? | select((.cron? // "") | test("^([0-5]?[0-9](-[0-5]?[0-9])?|\\*)(/[0-9]+)?(,([0-5]?[0-9](-[0-5]?[0-9])?|\\*)(/[0-9]+)?)* +((2[0-3]|1?[0-9])(-(2[0-3]|1?[0-9]))?|\\*)(/[0-9]+)?(,((2[0-3]|1?[0-9])(-(2[0-3]|1?[0-9]))?|\\*)(/[0-9]+)?)* +\\* +\\* +\\* *$"))] | length) == 0)) then "NOSCHED" else "" end, if ((([.jobs[].steps[]? | select(((.uses // "") | downcase | test("^jdx/mise-action/?@")) or .name == "Assert mise version")] | length) > 0) and ([.env // {} | to_entries[]? | select(((.key | test("^(cargo_incremental|cargo_profile_dev_debug|cargo_profile_test_debug|cargo_target_dir|cargo_http_multiplexing|cargo_net_retry|mise_rust_mr_boxington)$")) or (.key == "mise_env" and .value == "security" and strenv(BASE) == "security-scan.yml")) | not)] | length) > 0) then "WENV" else "" end] | join(" ")' "$f")"; then printf '%s: 検査のための parse に失敗した\n' "$f"; found=1; fi
  if [[ "$tags" =~ WDEF ]]; then printf '%s: workflow の defaults.run が Assert の実行方法を変えうる\n' "$f"; found=1; fi
  if [[ "$tags" =~ WENV ]]; then printf '%s: workflow の env に承認されていない変数（BASH_ENV・LD_* 等）がある\n' "$f"; found=1; fi; if [[ -z "$pin" && "$tags" =~ NASRT ]]; then printf '%s: Setup（固定バージョン）に対応しない Assert mise version がある\n' "$f"; found=1; fi; if [[ "$tags" =~ NOSCHED ]]; then printf '%s: nightly の毎日の定期起動（schedule の cron）が無い\n' "$f"; found=1; fi
  for ((i = 0; i < njobs; i++)); do
    jname="$(yq -r "explode(.) | (..) |= (if tag == \"!!map\" then (to_entries | map({\"key\": (.key | downcase), \"value\": .value}) | from_entries) else . end) | .jobs | to_entries[$i] | .key" "$f")"
    # job 側も見る。continue-on-error で失敗の許容、defaults.run で実行方法の変更、if・needs で起動条件の変更、 env.BASH_ENV で起動環境の変更、parallel・background で順序保証の喪失。step を無効化しなくても 版の不一致で workflow が落ちなくなる（Assert の run は pin と同じ版を渡す共通スクリプトの 1 コマンドに完全一致で照合する。shell・working-directory・env も実行方法・起動環境を変えられる）。
    if ! tags="$(BASE="$base" yq -r "explode(.) | (..) |= (if tag == \"!!map\" then (to_entries | map({\"key\": (.key | downcase), \"value\": .value}) | from_entries) else . end) | .jobs | to_entries[$i] | .key as \$k | .value | [([.steps[]? | select(.name == \"Assert mise version\")] | length), if (.\"continue-on-error\" != null and .\"continue-on-error\" != false) then \"JCOE\" else \"\" end, if (has(\"if\") and (((.[\"if\"] | type) != \"!!str\") or ((.[\"if\"] | tostring) | if . == \"github.event_name != 'pull_request' || github.event.pull_request.draft == false\" then (strenv(BASE) == \"nightly.yml\") elif . == \"github.ref == 'refs/heads/main' && (github.event_name == 'push' || github.event_name == 'workflow_dispatch')\" then (strenv(BASE) != \"verify.yml\" or \$k != \"coverage\") else true end))) then \"JIF\" else \"\" end, if (((.defaults.run // {}) | has(\"shell\")) or ((.defaults.run // {}) | has(\"working-directory\"))) then \"JDEF\" else \"\" end, if has(\"needs\") then \"JNEEDS\" else \"\" end, if ([.steps[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) and (.\"continue-on-error\" != null and .\"continue-on-error\" != false))] | length > 0) then \"SCOE\" else \"\" end, if ([.steps[]? | (., .parallel[]?) | select(((.uses? // \"\") | downcase | test(\"^jdx/mise-action/?@\")) or (.name? == \"Assert mise version\"))] | length) > 0 then \"PINJOB\" else \"\" end, if ((([.steps[]? | (., .parallel[]?) | select(((.uses? // \"\") | downcase | test(\"^jdx/mise-action/?@\")) or (.name? == \"Assert mise version\"))] | length) > 0) and has(\"container\")) then \"JCTNR\" else \"\" end, if ((([.steps[]? | (., .parallel[]?) | select(((.uses? // \"\") | downcase | test(\"^jdx/mise-action/?@\")) or (.name? == \"Assert mise version\"))] | length) > 0) and ([(((.env // {}) | keys[]?), (((.container // {}).env // {}) | keys[]?)) | select(((test(\"^(cargo_incremental|cargo_profile_dev_debug|cargo_profile_test_debug|cargo_target_dir|cargo_http_multiplexing|cargo_net_retry|mise_rust_mr_boxington)$\")) or (strenv(BASE) == \"mise-bump.yml\" and test(\"^(bump_branch|gh_token)$\"))) | not)] | length) > 0) then \"JENV\" else \"\" end, if ([.steps[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) and has(\"if\"))] | length > 0) then \"SIF\" else \"\" end, if (strenv(BASE) == \"nightly.yml\" and \$k == \"hk-all\" and ([.steps[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) and (((.with // {}) | has(\"install\")) and .with.install != true))] | length > 0)) then \"HKINST\" else \"\" end, if (strenv(BASE) == \"nightly.yml\" and \$k == \"hk-all\" and ([.steps[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) and (.with.install_args != \"--locked\" or (.with.bootstrap != false and .with.bootstrap != null) or .with.cache != false))] | length > 0)) then \"HKARGS\" else \"\" end, if (strenv(BASE) == \"nightly.yml\" and \$k == \"hk-all\" and ([.steps[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) and (((.with // {}) | (has(\"working_directory\") or has(\"install_dir\") or has(\"mise_dir\") or has(\"mise_toml\") or has(\"tool_versions\") or has(\"mise_env\") or has(\"plugins\")))))] | length > 0)) then \"HKCFG\" else \"\" end, if ([.steps[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\"))) | select(has(\"env\"))] | length > 0) then \"SENV\" else \"\" end, if ([.steps[]? | select(has(\"parallel\")) | .parallel[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) or .name == \"Assert mise version\")] | length > 0) then \"JPAR\" else \"\" end, if ([.steps[]? | select(((.uses // \"\") | downcase | test(\"^jdx/mise-action/?@\")) or .name == \"Assert mise version\") | select(has(\"background\"))] | length > 0) then \"JBG\" else \"\" end] | join(\" \")" "$f")"; then printf '%s: job %s の検査のための parse に失敗した\n' "$f" "$jname"; found=1; continue; fi
    na2="${tags%% *}"; tags="${tags#* }"
    if [[ "$tags" =~ PINJOB && "$tags" =~ JCOE|SCOE ]]; then printf '%s: job %s が continue-on-error で失敗を許容する\n' "$f" "$jname"; found=1; fi
    if [[ "$tags" =~ PINJOB && "$tags" =~ JIF ]]; then printf '%s: job %s が if で起動条件を変える\n' "$f" "$jname"; found=1; fi
    if [[ "$tags" =~ PINJOB && "$tags" =~ JDEF ]]; then printf '%s: job %s の defaults.run が Assert の実行方法を変えうる\n' "$f" "$jname"; found=1; fi
    if [[ "$tags" =~ PINJOB && "$tags" =~ JNEEDS ]]; then printf '%s: job %s が needs で起動を依存させる\n' "$f" "$jname"; found=1; fi
    if [[ "$tags" =~ JENV ]]; then printf '%s: job %s の env に承認されていない変数（BASH_ENV・LD_* 等）がある\n' "$f" "$jname"; found=1; fi; if [[ "$tags" =~ JCTNR ]]; then printf '%s: job %s が container で実行環境を変えうる\n' "$f" "$jname"; found=1; fi
    if [[ "$tags" =~ SENV ]]; then printf '%s: job %s の Setup mise に env キーがある\n' "$f" "$jname"; found=1; fi; if [[ "$tags" =~ SIF ]]; then printf '%s: job %s の Setup mise が if で導入を飛ばしうる\n' "$f" "$jname"; found=1; fi
    if [[ "$tags" =~ JPAR|JBG ]]; then printf '%s: job %s が parallel・background で Setup・Assert の順序保証を無くす\n' "$f" "$jname"; found=1; fi
    if [[ "$tags" =~ HKINST|HKARGS|HKCFG ]]; then printf '%s: job %s（hk-all）の Setup が起動条件やツール導入の指定を変えうる\n' "$f" "$jname"; found=1; fi
    for ((j = 0; j < na2; j++)); do
      if ! tags="$(EXPECTED="$expected" yq -r "explode(.) | (..) |= (if tag == \"!!map\" then (to_entries | map({\"key\": (.key | downcase), \"value\": .value}) | from_entries) else . end) | [.jobs | to_entries[$i] | .value.steps[]? | select(.name == \"Assert mise version\")] | .[$j] | [if has(\"if\") then \"AIF\" else \"\" end, if (.\"continue-on-error\" != null and .\"continue-on-error\" != false) then \"ACOE\" else \"\" end, if ((strenv(EXPECTED) | length) > 0 and .run != strenv(EXPECTED)) then \"ARUN\" else \"\" end, if (has(\"shell\") and .shell != \"bash\") then \"ASHELL\" else \"\" end, if (has(\"working-directory\") and (((.[\"working-directory\"] | type) != \"!!str\") or (.[\"working-directory\"] != \".\" and .[\"working-directory\"] != \"\${{ github.workspace }}\"))) then \"AWD\" else \"\" end, if has(\"env\") then \"ABASHENV\" else \"\" end] | join(\" \")" "$f")"; then printf '%s: job %s の Assert の検査のための parse に失敗した\n' "$f" "$jname"; found=1; continue; fi
      if [[ "$tags" =~ AIF ]]; then printf '%s: job %s の Assert mise version に if があり、無効化しうる\n' "$f" "$jname"; found=1; fi
      if [[ "$tags" =~ ACOE ]]; then printf '%s: job %s の Assert mise version が continue-on-error で無効化されている\n' "$f" "$jname"; found=1; fi
      if [[ "$tags" =~ ARUN ]]; then printf '%s: job %s の Assert mise version の run が厳密な形でない\n' "$f" "$jname"; found=1; fi
      if [[ "$tags" =~ ASHELL ]]; then printf '%s: job %s の Assert mise version が shell で別の実行方法になる\n' "$f" "$jname"; found=1; fi
      if [[ "$tags" =~ AWD ]]; then printf '%s: job %s の Assert mise version が working-directory で repo 外を実行しうる\n' "$f" "$jname"; found=1; fi
      if [[ "$tags" =~ ABASHENV ]]; then printf '%s: job %s の Assert mise version に env キーがある\n' "$f" "$jname"; found=1; fi
    done; done; return "$found"
}; check_tree() {
  local dir="$1" f out rc n=0 found=0 pair pairs="" distinct nuses sv b64
  for f in "$dir"/*.yml "$dir"/*.yaml; do
    [[ -f "$f" ]] || continue
    if ! nuses="$(yq 'explode(.) | (..) |= (if tag == "!!map" then (to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) else . end) | [.jobs[].steps[]? | (., .parallel[]?) | select(((.uses? // "") | downcase | test("^jdx/mise-action/?@")) or (.name? == "Assert mise version"))] | length' "$f" 2>/dev/null)"; then printf '%s: YAML として parse できない\n' "$f"; found=1; continue; fi
    [[ "$nuses" -gt 0 ]] || continue
    n=$((n + 1))
    out="$(check_file "$f")"
    rc=$?
    if [[ "$rc" -ne 0 ]]; then printf '%s\n' "$out"; found=1; fi
    if ! sv="$(setup_versions "$f")"; then printf '%s: .with.version の抽出に失敗した\n' "$f"; found=1; continue; fi
    while IFS= read -r b64; do
      [[ -n "$b64" ]] || continue
      pair="$(printf '%s' "$b64" | base64 -d)"
      if [[ "$pair" =~ ^v?[0-9]{4}\.[0-9]+\.[0-9]+$ ]]; then pairs+="${pair#v} $f"$'\n'; fi
    done <<< "$sv"; done
  if [[ "$n" -eq 0 ]]; then printf '%s: mise-action を使う workflow が無い\n' "$dir"; return 2; fi
  distinct="$(printf '%s' "$pairs" | awk '{print $1}' | sort -u | grep -c .)"
  if [[ "$distinct" -gt 1 ]]; then printf 'mise の版が workflow 間で食い違う: %s\n' "$(printf '%s' "$pairs" | sort -u | tr '\n' ' ' | sed 's/ $//')"; found=1; fi
  return "$found"
}; work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ok_job() { local v="$1"
  cat <<EOF
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v${v}
      - name: Assert mise version
        run: bash scripts/assert-mise-version.sh ${v}
EOF
}; mise_setup() { cat <<EOF
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
EOF
  if [[ $# -gt 0 ]]; then cat <<EOF
        with:
          version: ${1}
EOF
  fi
}
mise_assert() { cat <<EOF
      - name: Assert mise version
        run: ${1}
EOF
}; job_head() { printf 'jobs:\n  %s:\n    steps:\n' "$1"; }
job_next() { printf '  %s:\n    steps:\n' "$1"; }
sa() { cat >"$1" <<EOF
jobs:
  a:
    steps:
      - name: Setup mise (official action)
        uses: jdx/mise-action@v5.3.0
        with:
          version: v2026.12.0
      - name: Assert mise version
${3:-}        run: ${2}
EOF
}
expect_bad() { local out rc; out="$(check_file "$1")"; rc=$?; if [[ "$rc" != 1 || "$out" != *"$2"* ]]; then failures+=("$3（rc=$rc, out=$out）"); fi
}; mkdir -p "$work"/{good,bad}
ok_job 2026.12.0 >"$work/good/new.yml"; printf '      - name: noop\n        run: echo hi\n        env:\n          NAME: Assert mise version\n          USES: jdx/mise-action@v5.3.0\n' >>"$work/good/new.yml"
ok_job 2027.1.3 >"$work/good/later.yml"
{ job_head a; printf '      - uses: actions/checkout@v7.0.1\n'; } >"$work/good/no-action.yml"
{ job_head bump; mise_setup v2026.12.0; } >"$work/good/mise-bump.yml"
{ job_head a; printf '      - uses: JDX/Mise-Action@v5.3.0\n        with:\n          version: v2026.12.0\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/good/case.yml"
{ printf 'jobs:\n  a:\n    if: github.event_name != '"'"'pull_request'"'"' || github.event.pull_request.draft == false\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/good/job-if.yml"
{ printf 'jobs:\n  a:\n    continue-on-error: false\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/good/job-coe-false.yml"
out="$(check_file "$work/good/new.yml"; check_file "$work/good/later.yml"; check_file "$work/good/no-action.yml"; check_file "$work/good/case.yml"; check_file "$work/good/job-if.yml"; check_file "$work/good/job-coe-false.yml")"; if [[ -n "$out" ]]; then failures+=("v2026.12.0 以降の固定と、mise-action を使わない workflow が失敗する: $out"); fi
cp "$work/good/new.yml" "$work/good/q\"f.yml"; out="$(check_file "$work/good/q\"f.yml")"; rc=$?; if [[ "$rc" != 0 || -n "$out" ]]; then failures+=("二重引用符を含むファイル名の検査が異常（rc=$rc, out=$out）"); fi
out="$(check_file "$work/good/mise-bump.yml")"; rc=$?; if [[ "$rc" != 0 || -n "$out" ]]; then failures+=("例外の mise-bump.yml（Assert 無し）が失敗する（rc=$rc, out=$out）"); fi
ok_job 2026.11.5 >"$work/bad/old.yml"; expect_bad "$work/bad/old.yml" 'は v2026.12.0 未満' "v2026.11.5 の固定で失敗しない"
sa "$work/bad/assert.yml" 'bash scripts/assert-mise-version.sh 2026.11.5'; expect_bad "$work/bad/assert.yml" 'run が厳密な形でない' "version: と Assert のずれで失敗しない"
{ job_head a; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; job_next b; mise_setup v2026.11.5; mise_assert 'bash scripts/assert-mise-version.sh 2026.11.5'; } >"$work/bad/two.yml"; expect_bad "$work/bad/two.yml" '1 つの YYYY.M.P ではない' "版が 2 つある workflow で一意性の違反が出ない"
{ job_head a; mise_setup; } >"$work/bad/nopin.yml"; expect_bad "$work/bad/nopin.yml" '.with.version が無い' "mise-action に .with.version が無い workflow で失敗しない"
{ job_head a; mise_setup; printf '        env:\n          version: v2026.12.0\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/env-decoy.yml"; expect_bad "$work/bad/env-decoy.yml" '.with.version が無い' "env の version で埋め合わせる囮で失敗しない"
{ job_head a; mise_setup; printf '        with:\n          version: |\n            v2026.12.0\n            v2026.12.0\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/multiline-pin.yml"; expect_bad "$work/bad/multiline-pin.yml" 'YYYY.M.P 形式でない' "複数行の .with.version で失敗しない"
{ job_head a; mise_setup v2026.12.0; mise_setup 2026; } >"$work/bad/numeric-pin.yml"; expect_bad "$work/bad/numeric-pin.yml" '文字列でない' "数値の .with.version と正しい pin の混在で失敗しない"
{ job_head a; mise_setup 2026; } >"$work/bad/numeric-only.yml"; expect_bad "$work/bad/numeric-only.yml" '文字列でない' "版が数値だけの workflow で失敗しない"
{ job_head a; mise_setup v2026.12.0; mise_setup '""'; } >"$work/bad/empty-pin.yml"; expect_bad "$work/bad/empty-pin.yml" 'が無いか空' "空文字列の .with.version と正しい pin の混在で失敗しない"
{ job_head a; mise_setup '""'; } >"$work/bad/empty-only.yml"; expect_bad "$work/bad/empty-only.yml" 'が無いか空' "版が空文字列だけの workflow で失敗しない"
sa "$work/bad/assert-form.yml" 'bash scripts/assert-mise-version.sh v2026.12.0'; expect_bad "$work/bad/assert-form.yml" 'run が厳密な形でない' "Assert の引数に v 付きの版を渡す形で失敗しない"
{ job_head a; mise_setup v2026.12.0; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/count.yml"; expect_bad "$work/bad/count.yml" '直後に Assert mise version が無いか、数が合わない' "Setup と Assert の数の不一致で失敗しない"
{ job_head a; mise_setup v2026.12.0; job_next b; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/offset.yml"; expect_bad "$work/bad/offset.yml" '直後に Assert mise version が無いか、数が合わない' "job 間で相殺した Assert で失敗しない"
{ job_head a; mise_setup v2026.12.0; printf '      - uses: actions/checkout@v7.0.1\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/order.yml"; expect_bad "$work/bad/order.yml" '直後に Assert mise version が無いか、数が合わない' "Setup と Assert の間に別 step があっても失敗しない"
{ job_head a; printf '      - uses: jdx/mise-action@v5.3.0\n'; } >"$work/bad/inline-nopin.yml"; expect_bad "$work/bad/inline-nopin.yml" '.with.version が無い' "1 行書きの uses で pin 無しが違反にならない"
{ job_head a; printf '      - uses: JDX/mise-action@v5.3.0\n'; } >"$work/bad/case-nopin.yml"; expect_bad "$work/bad/case-nopin.yml" '.with.version が無い' "大文字表記の mise-action で pin 無しが違反にならない"
{ printf 'x-mise: &mise jdx/mise-action@v5.3.0\n'; job_head a; printf '      - uses: *mise\n'; } >"$work/bad/alias-nopin.yml"; expect_bad "$work/bad/alias-nopin.yml" '.with.version が無い' "エイリアス参照の mise-action で pin 無しが違反にならない"
{ job_head a; mise_setup v2026.12.0; mise_setup; } >"$work/bad/mixed-pin.yml"; expect_bad "$work/bad/mixed-pin.yml" '.with.version が無い' "片方だけ pin がある混在で失敗しない"
{ job_head a; mise_setup v2026.12.0; mise_setup latest; } >"$work/bad/latest-pin.yml"; expect_bad "$work/bad/latest-pin.yml" 'YYYY.M.P 形式でない（latest）' "latest を pin した混在で失敗しない"
sa "$work/bad/assert-form-x.yml" 'mise --version | grep -q "2026\.12\.0" || { echo "::error::mise version mismatch"; exit 1; }'; expect_bad "$work/bad/assert-form-x.yml" 'run が厳密な形でない' "旧形式（grep の部分一致）の Assert で失敗しない"
sa "$work/bad/assert-or-true.yml" 'bash scripts/assert-mise-version.sh 2026.12.0 || true'; expect_bad "$work/bad/assert-or-true.yml" 'run が厳密な形でない' "|| true の Assert で失敗しない"
sa "$work/bad/assert-trailing.yml" 'bash scripts/assert-mise-version.sh 2026.12.0; echo done'; expect_bad "$work/bad/assert-trailing.yml" 'run が厳密な形でない' "末尾に処理を足した Assert で失敗しない"
sa "$work/bad/assert-prefix.yml" 'echo start && bash scripts/assert-mise-version.sh 2026.12.0'; expect_bad "$work/bad/assert-prefix.yml" 'run が厳密な形でない' "先頭に処理を足した Assert で失敗しない"
sa "$work/bad/assert-echo.yml" 'echo "bash scripts/assert-mise-version.sh 2026.12.0"'; expect_bad "$work/bad/assert-echo.yml" 'run が厳密な形でない' "echo だけの Assert で失敗しない"
sa "$work/bad/assert-if-false.yml" 'bash scripts/assert-mise-version.sh 2026.12.0' $'        if: false\n'; expect_bad "$work/bad/assert-if-false.yml" 'if があり、無効化しうる' "if: false の Assert で失敗しない"
sa "$work/bad/assert-coe.yml" 'bash scripts/assert-mise-version.sh 2026.12.0' $'        continue-on-error: true\n'; expect_bad "$work/bad/assert-coe.yml" 'continue-on-error で無効化されている' "continue-on-error の Assert で失敗しない"
{ printf 'jobs:\n  a:\n    continue-on-error: true\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/job-coe.yml"; expect_bad "$work/bad/job-coe.yml" '失敗を許容する' "job 側の continue-on-error で失敗しない"
sa "$work/bad/assert-shell.yml" 'bash scripts/assert-mise-version.sh 2026.12.0' $'        shell: bash -n {0}\n'; expect_bad "$work/bad/assert-shell.yml" '別の実行方法になる' "shell で実行しない Assert で失敗しない"
sa "$work/bad/assert-wd.yml" 'bash scripts/assert-mise-version.sh 2026.12.0' $'        working-directory: /tmp\n'; expect_bad "$work/bad/assert-wd.yml" 'repo 外を実行しうる' "repo 外を実行する Assert で失敗しない"
{ printf 'defaults:\n  run:\n    shell: bash -n {0}\n'; job_head a; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/defaults-shell.yml"; expect_bad "$work/bad/defaults-shell.yml" 'defaults.run が Assert の実行方法を変えうる' "workflow の defaults.run で失敗しない"
{ printf 'jobs:\n  a:\n    defaults:\n      run:\n        working-directory: /tmp\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/job-defaults.yml"; expect_bad "$work/bad/job-defaults.yml" 'defaults.run が Assert の実行方法を変えうる' "job の defaults.run で失敗しない"
{ printf 'jobs:\n  a:\n    if: github.event_name != '"'"'schedule'"'"'\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/job-if.yml"; expect_bad "$work/bad/job-if.yml" '起動条件を変える' "Assert job の if で失敗しない"
{ printf 'jobs:\n  a:\n    if: false\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/job-if-false.yml"; expect_bad "$work/bad/job-if-false.yml" '起動条件を変える' "if: false の job で失敗しない"
{ printf 'jobs:\n  a:\n    needs: b\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; printf '  b:\n    steps: []\n'; } >"$work/bad/job-needs.yml"; expect_bad "$work/bad/job-needs.yml" '起動を依存させる' "job の needs で失敗しない"
{ printf 'env:\n  BASH_ENV: /tmp/x.sh\n'; job_head a; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/env-bashenv.yml"; expect_bad "$work/bad/env-bashenv.yml" 'BASH_ENV' "env.BASH_ENV で失敗しない"
{ job_head a; mise_setup v2026.12.0; printf '      - name: grp\n        parallel:\n          - name: Assert mise version\n            run: bash scripts/assert-mise-version.sh 2026.12.0\n'; } >"$work/bad/parallel.yml"; expect_bad "$work/bad/parallel.yml" '順序保証を無くす' "parallel の中の Assert で失敗しない"
{ printf 'jobs:\n  a:\n    steps:\n      - name: Setup mise (official action)\n        uses: jdx/mise-action/@v5.3.0\n        with:\n          version: v2026.11.5\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.11.5'; } >"$work/bad/slash-old.yml"; expect_bad "$work/bad/slash-old.yml" 'は v2026.12.0 未満' "末尾スラッシュの uses で失敗しない"
sa "$work/bad/background.yml" 'bash scripts/assert-mise-version.sh 2026.12.0' $'        background: true\n'; expect_bad "$work/bad/background.yml" '順序保証を無くす' "background の Assert で失敗しない"
{ job_head a; mise_setup v2026.12.0; printf '        continue-on-error: true\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/setup-coe.yml"; expect_bad "$work/bad/setup-coe.yml" '失敗を許容する' "Setup の continue-on-error で失敗しない"
mkdir -p "$work/bad"/{nif,noinst,narg,nboot}
{ printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n      - name: Setup mise (official action)\n        if: false\n        uses: jdx/mise-action@v5.3.0\n        with:\n          version: v2026.12.0\n          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/nif/nightly.yml"; expect_bad "$work/bad/nif/nightly.yml" 'if で導入を飛ばしうる' "hk-all の Setup の if で失敗しない"
{ printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n          install: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/noinst/nightly.yml"; expect_bad "$work/bad/noinst/nightly.yml" 'ツール導入の指定を変えうる' "hk-all の Setup の install: false で失敗しない"
{ printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n      - name: Setup mise (official action)\n        uses: jdx/mise-action@v5.3.0\n        with:\n          version: v2026.12.0\n          install_args: --locked hk\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/narg/nightly.yml"; expect_bad "$work/bad/narg/nightly.yml" 'ツール導入の指定を変えうる' "hk-all の Setup の install_args 絞り込みで失敗しない"
{ printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n      - name: Setup mise (official action)\n        uses: jdx/mise-action@v5.3.0\n        with:\n          version: v2026.12.0\n          install_args: --locked\n          cache: false\n          bootstrap: true\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/nboot/nightly.yml"; expect_bad "$work/bad/nboot/nightly.yml" 'ツール導入の指定を変えうる' "hk-all の Setup の bootstrap: true で失敗しない"
for inp in working_directory install_dir mise_dir mise_toml tool_versions mise_env plugins; do mkdir -p "$work/bad/cfg-$inp"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n          %s: x\n' "$inp"; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/cfg-$inp/nightly.yml"; expect_bad "$work/bad/cfg-$inp/nightly.yml" 'ツール導入の指定を変えうる' "hk-all の Setup の $inp で失敗しない"; done
n=0; for kv in 'Install: false' 'WORKING_DIRECTORY: x' 'BOOTSTRAP: true'; do n=$((n+1)); mkdir -p "$work/bad/casekv$n"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n          %s\n' "$kv"; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/casekv$n/nightly.yml"; expect_bad "$work/bad/casekv$n/nightly.yml" 'ツール導入の指定を変えうる' "hk-all の Setup の $kv で失敗しない"; done
mkdir -p "$work/bad/menv-step"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n        env:\n          MISE_NO_CONFIG: "1"\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/menv-step/nightly.yml"; expect_bad "$work/bad/menv-step/nightly.yml" 'env キー' "hk-all の Setup の env で失敗しない"
mkdir -p "$work/bad/menv-job"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    env:\n      MISE_CONFIG_DIR: x\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/menv-job/nightly.yml"; expect_bad "$work/bad/menv-job/nightly.yml" '承認されていない変数' "hk-all の job env で失敗しない"
mkdir -p "$work/bad/menv-wf"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'env:\n  MISE_SYSTEM_CONFIG_FILE: x\njobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/menv-wf/nightly.yml"; expect_bad "$work/bad/menv-wf/nightly.yml" '承認されていない変数' "hk-all の workflow env で失敗しない"
mkdir -p "$work/bad/cache-true"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: true\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/cache-true/nightly.yml"; expect_bad "$work/bad/cache-true/nightly.yml" 'ツール導入の指定を変えうる' "hk-all の Setup の cache: true で失敗しない"
mkdir -p "$work/bad/cache-none"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/cache-none/nightly.yml"; expect_bad "$work/bad/cache-none/nightly.yml" 'ツール導入の指定を変えうる' "hk-all の Setup の cache 省略で失敗しない"
sa "$work/bad/assert-shellopts.yml" 'bash scripts/assert-mise-version.sh 2026.12.0' $'        env:\n          SHELLOPTS: noexec\n'; expect_bad "$work/bad/assert-shellopts.yml" 'env キー' "Assert の env.SHELLOPTS で失敗しない"
{ printf 'jobs:\n  a:\n    env:\n      BASHOPTS: expand_aliases\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/job-bashopts.yml"; expect_bad "$work/bad/job-bashopts.yml" 'BASH_ENV' "job env の BASHOPTS で失敗しない"
{ printf 'env:\n  ENV: /tmp/x.sh\n'; job_head a; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/wf-env.yml"; expect_bad "$work/bad/wf-env.yml" 'BASH_ENV' "workflow env の ENV で失敗しない"
mkdir -p "$work/bad/xenv-step"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n        env:\n          XDG_CONFIG_HOME: x\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/xenv-step/nightly.yml"; expect_bad "$work/bad/xenv-step/nightly.yml" 'env キー' "hk-all の Setup の XDG_CONFIG_HOME で失敗しない"
mkdir -p "$work/bad/xenv-job"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'jobs:\n  hk-all:\n    env:\n      XDG_DATA_HOME: x\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/xenv-job/nightly.yml"; expect_bad "$work/bad/xenv-job/nightly.yml" '承認されていない変数' "hk-all の job env の XDG_DATA_HOME で失敗しない"
mkdir -p "$work/bad/xenv-wf"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * *"\n  workflow_dispatch: {}\n'; printf 'env:\n  PATH: /tmp\njobs:\n  hk-all:\n    steps:\n'; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/xenv-wf/nightly.yml"; expect_bad "$work/bad/xenv-wf/nightly.yml" '承認されていない変数' "hk-all の workflow env の PATH で失敗しない"
mkdir -p "$work/bad/exempt-env"; { printf 'jobs:\n  bump:\n    steps:\n'; mise_setup v2026.12.0; printf '        env:\n          FOO: x\n'; } >"$work/bad/exempt-env/mise-bump.yml"; expect_bad "$work/bad/exempt-env/mise-bump.yml" 'env キー' "Assert 免除ファイルの Setup env で失敗しない"
mkdir -p "$work/bad/bump-env"; { printf 'jobs:\n  bump:\n    env:\n      LD_PRELOAD: x\n    steps:\n'; mise_setup v2026.12.0; } >"$work/bad/bump-env/mise-bump.yml"; expect_bad "$work/bad/bump-env/mise-bump.yml" '承認されていない変数' "Assert 免除ファイルの job env で失敗しない"
mkdir -p "$work/bad/bump-coe"; { printf 'jobs:\n  bump:\n    steps:\n'; mise_setup v2026.12.0; printf '        continue-on-error: true\n'; } >"$work/bad/bump-coe/mise-bump.yml"; expect_bad "$work/bad/bump-coe/mise-bump.yml" 'continue-on-error' "Assert 免除ファイルの Setup continue-on-error で失敗しない"
mkdir -p "$work/bad/nosched-ws"; { printf 'on:\n  schedule:\n    - cron: "   "\n'; job_head hk-all; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/nosched-ws/nightly.yml"; expect_bad "$work/bad/nosched-ws/nightly.yml" '定期起動' "nightly の空白 cron で失敗しない"
mkdir -p "$work/bad/nosched-weekly"; { printf 'on:\n  schedule:\n    - cron: "0 19 * * 1"\n'; job_head hk-all; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/nosched-weekly/nightly.yml"; expect_bad "$work/bad/nosched-weekly/nightly.yml" '定期起動' "nightly の週次 cron で失敗しない"
{ printf 'jobs:\n  a:\n    container:\n      image: ubuntu\n      env:\n        BASH_ENV: /tmp/x\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/cont-env.yml"; expect_bad "$work/bad/cont-env.yml" '承認されていない変数' "container.env の環境変数で失敗しない"
mkdir -p "$work/bad/nosched-range"; { printf 'on:\n  schedule:\n    - cron: "60 19 * * *"\n'; job_head hk-all; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/nosched-range/nightly.yml"; expect_bad "$work/bad/nosched-range/nightly.yml" '定期起動' "nightly の範囲外の cron で失敗しない"
{ printf 'jobs:\n  a:\n    container:\n      image: ubuntu\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/job-container.yml"; expect_bad "$work/bad/job-container.yml" 'container' "pin を持つ job の container で失敗しない"
mkdir -p "$work/bad/bump-xjob"; { printf 'jobs:\n  bump:\n    steps:\n'; mise_setup v2026.12.0; printf '  a:\n    steps:\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/bump-xjob/mise-bump.yml"; expect_bad "$work/bad/bump-xjob/mise-bump.yml" '直後に Assert' "Assert 免除ファイルの別 job の Assert で失敗しない"
mkdir -p "$work/bad/bump-rev"; { printf 'jobs:\n  bump:\n    steps:\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; mise_setup v2026.12.0; } >"$work/bad/bump-rev/mise-bump.yml"; expect_bad "$work/bad/bump-rev/mise-bump.yml" '直後に Assert' "Assert 免除ファイルの Setup 前の Assert で失敗しない"
mkdir -p "$work/bad/bump-if"; { printf 'jobs:\n  bump:\n    steps:\n'; mise_setup v2026.12.0; printf '        if: false\n'; } >"$work/bad/bump-if/mise-bump.yml"; expect_bad "$work/bad/bump-if/mise-bump.yml" 'if で導入を飛ばしうる' "Assert 免除ファイルの Setup if で失敗しない"
mkdir -p "$work/bad/nosched"; { printf 'on:\n  workflow_dispatch: {}\n'; job_head hk-all; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/nosched/nightly.yml"; expect_bad "$work/bad/nosched/nightly.yml" '定期起動' "nightly の schedule 削除で失敗しない"
mkdir -p "$work/bad/bump-assert"; { printf 'jobs:\n  bump:\n    steps:\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/bump-assert/mise-bump.yml"; expect_bad "$work/bad/bump-assert/mise-bump.yml" 'Setup' "Assert 免除ファイルの Setup 無し Assert で失敗しない"
mkdir -p "$work/bad/nosched-empty"; { printf 'on:\n  schedule: []\n'; job_head hk-all; mise_setup v2026.12.0; printf '          install_args: --locked\n          cache: false\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/nosched-empty/nightly.yml"; expect_bad "$work/bad/nosched-empty/nightly.yml" '定期起動' "nightly の空の schedule で失敗しない"
mkdir -p "$work/badtree-assertonly"; ok_job 2026.12.0 >"$work/badtree-assertonly/ok.yml"; { printf 'jobs:\n  a:\n    steps:\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/badtree-assertonly/assert-only.yml"
{ printf 'env:\n  MISE_ENV: security\njobs:\n  a:\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/mise-env-wf.yml"; expect_bad "$work/bad/mise-env-wf.yml" '承認されていない変数' "security-scan 以外の workflow env の MISE_ENV で失敗しない"
mkdir -p "$work/bad/mise-env-val"; { printf 'env:\n  MISE_ENV: staging\njobs:\n  a:\n    steps:\n'; mise_setup v2026.12.0; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/bad/mise-env-val/security-scan.yml"; expect_bad "$work/bad/mise-env-val/security-scan.yml" '承認されていない変数' "security-scan で security 以外の MISE_ENV で失敗しない"
mkdir -p "$work"/{badtree,badtree-inline,badtree-quoted,badtree-flow,badtree-empty,badtree-case,badtree-alias} "$work/mise-stub"; mise_stub="$work/mise-stub"
printf '#!/usr/bin/env bash\necho "2026.12.10 linux-x64 (2026-12-02)"\n' >"$mise_stub/mise"; chmod +x "$mise_stub/mise"
if PATH="$mise_stub:$PATH" bash "$ROOT/scripts/assert-mise-version.sh" 2026.12.1 >/dev/null 2>&1; then failures+=("assert-mise-version.sh が部分一致（pin 2026.12.1・出力 2026.12.10）で成功する"); fi; if ! PATH="$mise_stub:$PATH" bash "$ROOT/scripts/assert-mise-version.sh" 2026.12.10 >/dev/null 2>&1; then failures+=("assert-mise-version.sh が一致する版で失敗する"); fi; printf '#!/usr/bin/env bash\necho "2026.12.0 linux-x64 (2026-12-02)"\n' >"$mise_stub/mise"; if PATH="$mise_stub:$PATH" bash "$ROOT/scripts/assert-mise-version.sh" 2026.12.1 >/dev/null 2>&1; then failures+=("assert-mise-version.sh が版の不一致で成功する"); fi; printf '#!/usr/bin/env bash\necho "2026.12.0 linux-x64 (2026-12-02)"\nexit 1\n' >"$mise_stub/mise"; if PATH="$mise_stub:$PATH" bash "$ROOT/scripts/assert-mise-version.sh" 2026.12.0 >/dev/null 2>&1; then failures+=("assert-mise-version.sh が mise --version の失敗を握り潰す"); fi
mkdir -p "$work/goodtree"; ok_job 2026.12.0 >"$work/goodtree/a.yml"; { printf 'x-mise: &mise jdx/mise-action@v5.3.0\n'; job_head a; printf '      - uses: *mise\n        with:\n          version: v2026.12.0\n'; mise_assert 'bash scripts/assert-mise-version.sh 2026.12.0'; } >"$work/goodtree/b.yaml"
expect_tree() {
  local out rc; out="$(check_tree "$1")"; rc=$?; if [[ "$rc" != "$2" || "$out" != *"$3"* || ( -z "$3" && -n "$out" ) ]]; then failures+=("$4（rc=$rc, out=$out）"); fi
}; expect_tree "$work/goodtree" 0 "" "版の揃った workflow 群（*.yaml と 1 行書きを含む）で失敗する"; expect_tree "$work/badtree-assertonly" 1 '直後に Assert' "Assert だけの workflow がツリー検査で失敗しない"; { job_head a; printf '      - name: wrap\n        parallel:\n          - uses: jdx/mise-action@v5.3.0\n            with:\n              version: v2027.1.0\n'; } >"$work/badtree/p.yml"; expect_tree "$work/badtree" 1 "順序保証" "parallel 内の pin 違反がツリー検査で失敗しない"
ok_job 2026.12.0 >"$work/badtree/a.yml"; ok_job 2027.1.0 >"$work/badtree/b.yml"; expect_tree "$work/badtree" 1 "食い違う" "workflow 間の版の食い違いで失敗しない"
{ job_head a; printf '      - uses: jdx/mise-action@v5.3.0\n        with:\n          version: v2026.11.5\n'; } >"$work/badtree-inline/old.yml"; expect_tree "$work/badtree-inline" 1 "は v2026.12.0 未満" "1 行書きの uses の workflow がツリー検査で失敗しない"
{ job_head a; printf '      - name: Setup mise (official action)\n        uses: "jdx/mise-action@v5.3.0"\n'; } >"$work/badtree-quoted/q.yml"; expect_tree "$work/badtree-quoted" 1 ".with.version が無い" "引用符付きの uses の workflow がツリー検査で失敗しない"
{ job_head a; printf '      - {uses: "jdx/mise-action@v5.3.0"}\n'; } >"$work/badtree-flow/flow.yml"; expect_tree "$work/badtree-flow" 1 ".with.version が無い" "flow mapping の uses の workflow がツリー検査で失敗しない"
{ job_head a; printf '      - uses: jdx/mise-action@v5.3.0\n        with:\n          version: ""\n'; } >"$work/badtree-empty/empty.yml"; expect_tree "$work/badtree-empty" 1 'が無いか空' "空の .with.version の workflow がツリー検査で失敗しない"
{ job_head a; printf '      - uses: JDX/mise-action@v5.3.0\n'; } >"$work/badtree-case/case.yml"; expect_tree "$work/badtree-case" 1 'が無いか空' "大文字表記の mise-action の workflow がツリー検査で失敗しない"
{ printf 'x-mise: &mise jdx/mise-action@v5.3.0\n'; job_head a; printf '      - uses: *mise\n'; } >"$work/badtree-alias/alias.yml"; expect_tree "$work/badtree-alias" 1 'が無いか空' "エイリアス参照の mise-action の workflow がツリー検査で失敗しない"
out="$(check_tree "$ROOT/.github/workflows")"; rc=$?; if [[ "$rc" -ne 0 ]]; then failures+=("$(printf '%s\n' "$out" | sed -e "s#^/##")"); fi
hk="$(yq -r 'explode(.) | (..) |= (if tag == "!!map" then (to_entries | map({"key": (.key | downcase), "value": .value}) | from_entries) else . end) | [.jobs["hk-all"].steps[]? | if ((.uses // "") | downcase | test("^jdx/mise-action/?@")) then "S" elif .name == "Assert mise version" then "A" else "" end] | join("")' "$ROOT/.github/workflows/nightly.yml")"; if [[ ! "$hk" =~ S || ! "$hk" =~ A ]]; then failures+=("nightly の hk-all が Setup か Assert を直接持たない（step 列: $hk）"); fi
if ((${#failures[@]})); then printf 'FAIL %s\n' "${failures[@]}"; exit 1; fi; echo "PASS mise-pin"
