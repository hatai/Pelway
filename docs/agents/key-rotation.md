# 鍵の作り直し（ローテーション）

漏れた疑いのある鍵や、チームを抜けた人が知っている鍵を新しくし、古い値を使えなくする手順。鍵に触る操作は、すべて人間が自分の端末と画面で行う（[human-actions.md](human-actions.md) の H40〜H42）。エージェントに値を渡さない。

## いつ作り直すか

| きっかけ | 作り直すもの |
|---|---|
| 値が漏れた疑いがある | 漏れた疑いのある値。age 鍵（`age.txt`）が漏れた疑いなら、その鍵で暗号化した値のすべてと age 鍵 |
| 人が抜けた | その人の App の秘密鍵と、その人が値を知っている webhook・リポジトリの Secret |
| PC を替えた・なくした | その PC に置いていた値のすべてと age 鍵 |
| 共通の webhook の持ち主が替わった | 共通の webhook と、それを登録したリポジトリの Secret |

- 共通の webhook とは、リポジトリの Secret（`GROKBOT_WEBHOOK_URL`・`GROKBOT_WEBHOOK_AUTH`）に登録した、全員の通知が届く 1 本のこと。持ち主は Grok Bot の構成の manifest（#740 で作る `docs/agents/grokbot/manifest.toml`）に login で書く。持ち主が替わったら、manifest を直し、必ず作り直す。
- 値は人の間で受け渡さない。App の秘密鍵は 1 人ずつ発行し、webhook は自分の Grok Bot のものを使う。

## 進める順番

- **漏れた疑いがあるとき**は、先に古い値を無効にする。その間に届かない通知は、指揮役の巡回が補う。
- **それ以外**は、新しい値で届くことを確かめてから、古い値を無効にする。
- どちらでも、古い値を無効にする前に、その値がまだ通ることを一度確かめる。打ち間違えた値も「拒否」になるので、先に通ることを見ておかないと、無効になったのか打ち間違いなのかを区別できない。
- 最後に「古い値は拒否され、新しい値は通る」の両方を確かめる。片方しか確かめられなかったら、終わったことにせず、確かめられなかったものを記録する。

記録に残すのは、日付・対象の名前・HTTP ステータス・件数だけにする。値・URL・鍵の一部は、Issue・PR・ログ・スクリーンショットのどこにも残さない。

## 確かめるための関数

作業する端末の bash で、リポジトリの checkout の中に移ってから貼って使う（`fnox` と `age-keygen` の版は `mise.toml` が決めるため、外では動かない）。以降のコマンドも同じ場所で打つ。値は引数の表示やシェルの履歴に残らず、出力は HTTP ステータスの 3 桁だけになる。`set -x` は使わない。

```bash
set +x

# webhook_status <URL> <Authorization の値全体>: テスト通知を 1 通送り、HTTP ステータスを出す
webhook_status() {
  local esc_url="${1//\\/\\\\}" esc_auth="${2//\\/\\\\}"
  printf 'url = "%s"\nheader = "Authorization: %s"\n' "${esc_url//\"/\\\"}" "${esc_auth//\"/\\\"}" |
    curl -q --silent --max-time 10 --output /dev/null --write-out '%{http_code}\n' \
      --header 'Content-Type: application/json' \
      --data '{"schema":"pelway.github-notify/v2","urgency":"digest","repo":"hatai/Pelway","event":"test","action":null,"pr_number":null,"head_branch":null,"head_sha":null,"merged":null,"conclusion":null,"workflow_name":null,"run_url":null,"actor":null,"occurred_at":null}' \
      --config -
}

# app_key_status <fnox 設定> <App ID の名前> <秘密鍵の名前>: その鍵で GitHub に App として認証し、HTTP ステータスを出す
app_key_status() {
  local id now body sig
  b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
  id="$(fnox -c "$1" get "$2")" || return 1
  now="$(date +%s)"
  body="$(printf '{"alg":"RS256","typ":"JWT"}' | b64url).$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' "$((now - 60))" "$((now + 300))" "$id" | b64url)"
  sig="$(printf '%s' "$body" | openssl dgst -sha256 -sign <(fnox -c "$1" get "$3") -binary | b64url)"
  [ -n "$sig" ] || { echo "署名できない（鍵を読めていない）" >&2; return 1; }
  printf 'header = "Authorization: Bearer %s.%s"\n' "$body" "$sig" |
    curl -q --silent --max-time 10 --output /dev/null --write-out '%{http_code}\n' --config - https://api.github.com/app
}

# keep_old <fnox 設定>: 設定を .bak に退避する。同じ端末で打ち直しても、最初の退避を上書きしない。
# 前の作り直しの .bak が残っているときは止まる
kept=" "
keep_old() {
  if [ -e "$1.bak" ]; then
    case "$kept" in *" $1 "*) echo "退避済み: $1.bak" >&2; return 0 ;; esac
    echo "この端末で作っていない退避がある。止める: $1.bak" >&2; return 1
  fi
  cp -p "$1" "$1.bak" && kept="$kept$1 "
}

# fnox_get_file <出力ファイル> <fnox 設定> <値の名前> [profile]: 値をバイトのままファイルに書く。
# fnox get は値の後ろに表示用の改行を 1 つ足すので、その 1 バイトだけを除く。値に入っている末尾の改行は残る
fnox_get_file() {
  local out="$1" cfg="$2" name="$3" profile="${4:-}"
  local profile_args=()
  [ -z "$profile" ] || profile_args=(-P "$profile")
  (
    raw=$(mktemp) || exit 1
    trap 'rm -f "$raw"' EXIT
    fnox -c "$cfg" "${profile_args[@]}" get "$name" </dev/null >"$raw" || exit 1
    size=$(wc -c <"$raw" | tr -d ' ')
    if [ "$size" -eq 0 ]; then
      : >"$out" || exit 1
    else
      last=$(tail -c 1 "$raw" | od -An -tx1 | tr -d ' \n')
      if [ "$last" = 0a ]; then
        head -c $((size - 1)) "$raw" >"$out" || exit 1
      else
        cp "$raw" "$out" || exit 1
      fi
    fi
  )
}

# repair_provider <fnox 設定> <provider> <値の名前> [profile]: provider を書かない値に provider を書き込む。
# 先に設定を .bak に退避し、読み出した値が空なら set を実行しない。書き込み後に同じ値が読めることを確かめる。
# 先に .bak があるときは、ほかの手順の退避かもしれないので変えない。確かめられたら、この実行で作った .bak を消す
repair_provider() {
  local cfg="$1" provider="$2" name="$3" profile="${4:-}" tmp value_file readback_file
  local profile_args=()
  [ -z "$profile" ] || profile_args=(-P "$profile")
  tmp=$(mktemp -d) || return 1
  value_file="$tmp/value"
  readback_file="$tmp/readback"
  if [ -e "$cfg.bak" ]; then
    echo "先に退避がある。ほかの手順の退避かもしれないので変えない: $cfg.bak" >&2
    rmdir "$tmp" 2>/dev/null
    return 1
  fi
  if ! keep_old "$cfg"; then
    rmdir "$tmp" 2>/dev/null
    return 1
  fi
  (
    trap 'rm -f "$value_file" "$readback_file"; rmdir "$tmp" 2>/dev/null' EXIT
    if ! fnox_get_file "$value_file" "$cfg" "$name" "$profile"; then
      echo "値を読めない。設定は変えていない: $cfg" >&2
      exit 1
    fi
    if [ ! -s "$value_file" ]; then
      echo "値が空なので上書きしない。退避を残す: $cfg.bak" >&2
      exit 1
    fi
    if ! fnox -c "$cfg" "${profile_args[@]}" set --provider "$provider" --from-file "$value_file" "$name" >/dev/null; then
      echo "provider を書き込めない。退避を残す: $cfg.bak" >&2
      exit 1
    fi
    if ! fnox_get_file "$readback_file" "$cfg" "$name" "$profile"; then
      echo "書き込み後に値を読めない。退避を残す: $cfg.bak" >&2
      exit 1
    fi
    if ! cmp -s "$value_file" "$readback_file"; then
      echo "書き込み後の値が違う。退避を残す: $cfg.bak" >&2
      exit 1
    fi
    rm -f "$cfg.bak"
  )
}

# new_config <fnox 設定> <provider> <age 鍵のファイル>: 値の無い設定を新しく作る。age 鍵は、無ければ作り、あればそれを使う。
# 使い回してよいのは、この PC で作った、漏れた疑いの無い age 鍵だけ。設定がすでにあるか、age 鍵として読めないファイルなら止まる
new_config() (
  umask 077
  [ ! -e "$1" ] || { echo "すでにある。止める: $1" >&2; exit 1; }
  mkdir -p "$(dirname "$1")" "$(dirname "$3")" || exit 1
  [ -e "$3" ] || age-keygen -o "$3" 2>/dev/null || { echo "age 鍵を作れない。止める: $3" >&2; exit 1; }
  pub="$(age-keygen -y "$3" 2>/dev/null)" && [ -n "$pub" ] || { echo "age 鍵として読めない。止める: $3" >&2; exit 1; }
  printf '[providers.%s]\ntype = "age"\nkey_file = "%s"\nrecipients = ["%s"]\n\n[secrets]\n' "$2" "$3" "$pub" >"$1"
)

# configs_using <age 鍵のファイル> [<探す場所>...]: その鍵で値を暗号化している設定のパスを出す。
# ~/.config と、今いる checkout の設定と、PELWAY_NOTIFY_FNOX_CONFIG は、いつも探す。
# その鍵の定義をほかの設定から受け継ぐ設定は、作り直しで移せないので、見つけたら名前を出して止まる。
# 止まるときも、止まった設定を除いた残りの一覧を stdout に出す。止まった設定は stderr に出し、終了コードは 1 のまま
configs_using() {
  local pub found names inherited blocked overlap f
  pub="$(age-keygen -y "$1")" && [ -n "$pub" ] || return 1
  shift
  for f in "$@"; do [ -e "$f" ] || { echo "探す場所が無い。止める: $f" >&2; return 1; }; done
  set -- ~/.config "$PWD"/{,.,.config/}fnox*.toml ${PELWAY_NOTIFY_FNOX_CONFIG:+"$PELWAY_NOTIFY_FNOX_CONFIG"} "$@"
  # 公開鍵は "…" でも '…' でも書ける。-D skip で、名前付きパイプを開けて待たない
  found="$(grep -RlIsE -D skip --exclude='*.bak' "[\"']$pub[\"']" "$@" | while IFS= read -r f; do readlink -f "$f"; done | sort -u)"
  # その鍵を定義している provider の名前。profile の中の表でも名前は拾うが、後の defined ではトップレベルの表だけを定義と数える
  names="$(printf '%s\n' "$found" | while IFS= read -r f; do
    [ -z "$f" ] || awk -v pub="$pub" '
      /^[ \t]*\[/ {
        raw = $0; sub(/^[ \t]*\[/, "", raw); sub(/\].*$/, "", raw); gsub(/^[ \t]+|[ \t]+$/, "", raw)
        in_provider = (raw ~ /(^|\.)providers\.[^.]+$/)
        name = raw; sub(/^.*providers\./, "", name)
      }
      in_provider && index($0, pub) { print name }
    ' "$f"
  done | sort -u | tr '\n' ' ')"
  # 次の 2 つの設定。1) 同じ名前の provider を使うのに、自分ではトップレベルに定義していない設定（recipients の無い表は定義と数えない。
  # merge = true だけの表は、ほかの設定の定義を借りるため）。2) provider を書かない値があり、default_provider も無い設定
  # （どの provider で復号するかが、この設定からは分からない）。値は `名前 = { value = … }` の行、トップレベルの
  # `secrets.<名前> = { value = … }` の行、`[secrets.<名前>]` の表で探す。引用符付き・ハイフン付きの鍵も対象
  inherited="$(grep -RlIsE -D skip --exclude='*.bak' 'secrets' "$@" | while IFS= read -r f; do
    f="$(readlink -f "$f")"
    awk -v names=" $names" '
      function close_table() { if (tval && !tprov) bare = 1; tval = tprov = 0 }
      function strip_comment(line,    i, c, q, out) {
        out = ""; q = ""
        for (i = 1; i <= length(line); i++) {
          c = substr(line, i, 1)
          if (q == "") {
            if (c == "\"" || c == "\047") q = c
            else if (c == "#") break
          } else if (q == "\"" && c == "\\") {
            out = out c substr(line, i + 1, 1); i++; continue
          } else if (c == q) q = ""
          out = out c
        }
        return out
      }
      function mask_strings(line,    i, c, q, out) {
        out = ""; q = ""
        for (i = 1; i <= length(line); i++) {
          c = substr(line, i, 1)
          if (q == "") {
            if (c == "\"" || c == "\047") q = c
            out = out c
          } else if (q == "\"" && c == "\\") {
            out = out "  "; i++
          } else {
            if (c == q) { q = ""; out = out c }
            else out = out " "
          }
        }
        return out
      }
      { line = strip_comment($0) }
      line ~ /^[ \t]*\[/ {
        close_table()
        raw = line; sub(/^[ \t]*\[/, "", raw); sub(/\].*$/, "", raw); gsub(/^[ \t]+|[ \t]+$/, "", raw)
        top_provider = (raw ~ /^providers\.[^.]+$/)
        table = raw
        if (top_provider) sub(/^providers\./, "", table); else table = ""
        next
      }
      { masked = mask_strings(line) }
      top_provider && line ~ /^[ \t]*recipients[ \t]*=/ { defined[table] = 1 }
      match(masked, /(^|[^A-Za-z_])(default_)?provider[ \t]*=[ \t]*["\047][^"\047]*/) {
        s = substr(line, RSTART, RLENGTH); name = s; sub(/^.*["\047]/, "", name); used[name] = 1
        if (index(s, "default_provider") && raw == "") has_default = 1
        if (raw ~ /(^|\.)secrets\./) tprov = 1
        next
      }
      # 値は `名前 = { value = "…" }` の行、トップレベルの `secrets.名前 = { value = "…" }` の行、
      # `[secrets.名前]` の表でも書ける。どれも provider が無ければ bare。TOML の鍵は引用符とハイフンを許す
      raw ~ /(^|\.)secrets$/ && masked ~ /^[ \t]*[^=]+=[ \t]*\{/ && masked ~ /value[ \t]*=/ { bare = 1 }
      raw == "" && masked ~ /^[ \t]*secrets\.[^=]+=[ \t]*\{/ && masked ~ /value[ \t]*=/ { bare = 1 }
      raw ~ /(^|\.)secrets\./ && masked ~ /^[ \t]*value[ \t]*=/ { tval = 1 }
      END {
        close_table()
        for (name in used) if (!(name in defined) && index(names, " " name " ")) exit 1
        if (bare && !has_default && names ~ /[^ ]/) exit 2
      }
    ' "$f"; case $? in 1) printf '%s\n' "$f" ;; 2) printf '@%s\n' "$f" ;; esac
  done | sort -u)"
  if [ -n "$inherited" ]; then
    printf '%s\n' "$inherited" | grep -v '^@' | sed 's/^/鍵の定義をほかの設定から受け継いでいる。止める: /' >&2
    printf '%s\n' "$inherited" | grep '^@' | sed 's/^@/provider を書かない値がある。どの鍵で暗号化したか分からない。止める: /' >&2
    blocked="$(printf '%s\n' "$inherited" | sed 's/^@//' | sort -u)"
    if [ -n "$found" ]; then
      overlap="$(comm -12 <(printf '%s\n' "$found") <(printf '%s\n' "$blocked"))"
      [ -z "$overlap" ] || printf '%s\n' "$overlap" | sed 's/^/この鍵も使っている。除いて進まない。直してから打ち直す: /' >&2
      printf '%s\n' "$found" | grep -vxFf <(printf '%s\n' "$blocked") || true
    fi
    return 1
  fi
  [ -z "$found" ] || printf '%s\n' "$found"
}

# movable <provider> <公開鍵> <fnox 設定>: renew_age_key が値を残らず移せる形か。provider・value・description だけの値を認める。
# 値は [secrets] の 1 行の形と [secrets.<名前>] の表で書ける。食い違いを避けるため、引用符付きの見出し、見出しの行末コメント、
# 余分な空白は認めない。ほかの属性（source・json_path・default など）は、fnox get の結果が元の値と違うことがあるので認めない
movable() {
  awk -v h="[providers.$1]" -v pub="\"$2\"" '
    function close_secret_table() {
      if (in_secret_table && (!st_provider || !st_value)) bad = 1
      in_secret_table = 0
    }
    { s = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", s); sub(/[ \t]*(#.*)?$/, "", s) }
    s == "" { next }
    s ~ /^[ \t]*\[/ {
      close_secret_table()
      secret_table = ($0 ~ /^\[secrets\.[A-Za-z_][A-Za-z0-9_]*\]$/)
      if ($0 ~ /^[ \t]*\[[ \t]*["\047]/ || ((index(s, "secrets") || index(s, "profiles")) && $0 != "[secrets]" && !secret_table)) bad = 1
      in_secrets = ($0 == "[secrets]")
      in_secret_table = secret_table
      if (in_secret_table) { st_provider = 0; st_value = 0 }
      in_provider = (s == h)
      next
    }
    index($0, pub) { if (in_provider) found = 1; else bad = 1 }
    in_provider && /key_file/ && s != "key_file = \"\"" { bad = 1 }
    in_secret_table {
      if (s !~ /^[ \t]*(provider|value|description)[ \t]*=[ \t]*""$/) bad = 1
      if (s ~ /^[ \t]*provider[ \t]*=/ && $0 !~ /^[ \t]*provider = "[^"]+"/) bad = 1
      if (s ~ /^[ \t]*provider[ \t]*=/) st_provider = 1
      if (s ~ /^[ \t]*value[ \t]*=/) st_value = 1
      next
    }
    in_secrets && (s !~ /^[A-Za-z_][A-Za-z0-9_]* *= \{ (provider|value|description) = ""(, (provider|value|description) = "")* \}$/ || s !~ / provider = ""/) { bad = 1 }
    !in_secrets && s ~ /^[ \t]*(secrets|profiles|import|""[ \t]*[.=])/ { bad = 1 }
    END { close_secret_table(); exit bad || !found }
  ' "$3"
}

# renew_age_key <provider> <age 鍵のファイル> <その鍵を使う fnox 設定>...: age 鍵を作り直し、渡した設定の値を新しい鍵で暗号化し直す。
# 古い設定と鍵は .bak に残り、.bak の設定は古い鍵で読める。値を移し終えるまで、元のファイルは変えない。途中で止まったら、作りかけは消える
renew_age_key() {
  local provider="$1" age="$2" cfg old names name_count provider_count
  shift 2
  [ "$#" -gt 0 ] || { echo "設定が渡されていない。止める" >&2; return 1; }
  [ -f "$age" ] && old="$(age-keygen -y "$age")" || { echo "age 鍵を読めない。止める: $age" >&2; return 1; }
  for cfg in "$@"; do
    if [ -e "$cfg.bak" ] || [ -e "$age.bak" ]; then echo "退避（.bak）が残っている。止める: $cfg" >&2; return 1; fi
    movable "$provider" "$old" "$cfg" || { echo "この鍵の設定ではないか、扱えない形。止める: $cfg" >&2; return 1; }
  done
  (
    umask 077
    made=("$age.new" "${@/%/.new}" "${@/%/.bak}") done=
    trap '[ -n "$done" ] || rm -f "${made[@]}"' EXIT
    rm -f "$age.new"
    age-keygen -o "$age.new" 2>/dev/null && new="$(age-keygen -y "$age.new")" || exit 1
    for cfg in "$@"; do
      sed "s|\"$old\"|\"$new\"|" "$cfg" >"$cfg.new" || exit 1
      names="$(awk -v p="provider = \"$provider\"" '
        function strip_comment(line,    i, c, q, out) {
          out = ""; q = ""
          for (i = 1; i <= length(line); i++) {
            c = substr(line, i, 1)
            if (q == "") {
              if (c == "\"" || c == "\047") q = c
              else if (c == "#") break
            } else if (q == "\"" && c == "\\") {
              out = out c substr(line, i + 1, 1); i++; continue
            } else if (c == q) q = ""
            out = out c
          }
          return out
        }
        /^\[/ {
          f = ($0 ~ /^\[secrets\]/)
          table_name = ""
          if ($0 ~ /^\[secrets\.[A-Za-z_][A-Za-z0-9_]*\]$/) {
            table_name = $0; sub(/^\[secrets\./, "", table_name); sub(/\].*$/, "", table_name)
          }
          next
        }
        { line = strip_comment($0) }
        line == "" { next }
        f && index(line, p) { sub(/ *=.*/, "", line); print line }
        table_name != "" && index(line, p) { print table_name }
      ' "$cfg")" || exit 1
      name_count="$(printf '%s\n' "$names" | awk 'NF { count++ } END { print count + 0 }')"
      # 取り出しが食い違っても鍵だけが替わらないように、secrets の見出し（引用符付き・コメント付きを含む）の下にある
      # この provider の印を広めに数え、取り出した値の数と違えば止める。コメントは数えないが、引用符の中の # はコメントではない
      provider_count="$(awk -v p="provider = \"$provider\"" '
        function strip_comment(line,    i, c, q, out) {
          out = ""; q = ""
          for (i = 1; i <= length(line); i++) {
            c = substr(line, i, 1)
            if (q == "") {
              if (c == "\"" || c == "\047") q = c
              else if (c == "#") break
            } else if (q == "\"" && c == "\\") {
              out = out c substr(line, i + 1, 1); i++; continue
            } else if (c == q) q = ""
            out = out c
          }
          return out
        }
        { line = strip_comment($0) }
        line == "" { next }
        line ~ /^[ \t]*\[/ {
          secret_area = (line ~ /^[ \t]*\[secrets([.]|\])/ || line ~ /^[ \t]*\["secrets/)
          next
        }
        secret_area && index(line, p) { count++ }
        END { print count + 0 }
      ' "$cfg")" || exit 1
      [ "$name_count" -eq "$provider_count" ] || { echo "移す値の数を確かめられない。元のファイルは変えていない: $cfg" >&2; exit 1; }
      if [ -n "$names" ]; then
        while read -r name; do
          value_file=$(mktemp) || exit 1
          made+=("$value_file")
          fnox_get_file "$value_file" "$cfg" "$name" &&
            fnox -c "$cfg.new" set --provider "$provider" --from-file "$value_file" "$name" >/dev/null &&
            rm -f "$value_file" ||
            { echo "$name を移せない。元のファイルは変えていない" >&2; exit 1; }
        done <<< "$names"
      fi
    done
    for cfg in "$@"; do
      awk -v h="[providers.$provider]" -v k="key_file = \"$age.bak\"" '/^\[/ { f = (index($0, h) == 1) } f && /^key_file = / { next } { print } /^\[/ && f { print k }' "$cfg" >"$cfg.bak" || exit 1
    done
    done=1
  ) || return 1
  mv "$age" "$age.bak" && mv "$age.new" "$age" && for cfg in "$@"; do mv "$cfg.new" "$cfg" || return 1; done
}
```

結果の読み方:

| 出力 | 意味 |
|---|---|
| 2xx | その値はまだ使える |
| 401・403・404・410 | 拒否された。古い値ならこれが正しい。ただし `app_key_status` で鍵の拒否を示すのは 401 だけで、404 は App ID の間違いを示す |
| `000`・429・5xx | 届いていないか、相手の一時的な不調。確かめたことにせず、やり直す |

**「扱えない形」「受け継いでいる」「provider を書かない値」と出て止まったとき**は、何も変わっていない。出た設定を次のように直してから、同じコマンドを打ち直す。

- 「扱えない形」: 先に `keep_old <設定>` で退避する。設定の中の値を、`( value_file=$(mktemp) && trap 'rm -f "$value_file"' EXIT && fnox_get_file "$value_file" <設定> <値の名前> && [ -s "$value_file" ] && fnox -c <設定> set --provider <名前> --from-file "$value_file" <値の名前> )` で登録し直し、`provider`・`value`・`description` のほかの属性を消す。値が空なら `set` は実行されない。そのときは設定を変えずに止まり、下の「provider を書かない値」の空のときの直し方に従う。登録し直せたら `fnox -c <設定> get <値の名前> >/dev/null` で読めることを確かめてから `<設定>.bak` を消す。属性が要る値は、その値だけ別の設定に分けて手で移す。公開鍵を一重引用符（`recipients = ['…']`）で書いていた設定も「扱えない形」で止まるので、二重引用符に書き直す。`[secrets]`・`[secrets.<値の名前>]` の見出しの行末コメントや余分な空白、引用符付きの見出し、`provider` の行の余分な空白も同じ止まり方になる。暗号文は変えずに、見出しを `[secrets]` または `[secrets.<値の名前>]`、`provider` の行を `provider = "<名前>"` の形に直す。見出しや空白だけを直したときは、`fnox -c <設定> list >/dev/null` で設定が読めることを確かめてから `<設定>.bak` を消す。
- 「受け継いでいる」:
  - 出た設定が checkout の `fnox.toml` のときは、その設定は共有しているので、値を `fnox.local.toml` に移す。`fnox.local.toml` は `.gitignore` 済みの個人用の上書きで、fnox は `fnox.toml` と一緒に読む（[dev-environment.md](../dev-environment.md)）。`fnox set` で `fnox.toml` に登録した値は、その行に `provider = "<名前>", value = "…"` が加わった形になっている。`<値の名前>` は、`grep -n 'provider = "<名前>"' fnox.toml` で探す。

    ```bash
    failed=
    for name in <値の名前>...; do
      (
        value_file=$(mktemp) || exit 1
        trap 'rm -f "$value_file"' EXIT
        fnox_get_file "$value_file" fnox.toml "$name" &&
          fnox -c fnox.local.toml set --provider <名前> --from-file "$value_file" "$name" >/dev/null ||
          exit 1
      ) || { failed=1; echo "移せない。止まる: $name" >&2; break; }
      sed -i -E -e "/^$name *=/ s/, if_missing = \"([^\"\\\\]|\\\\.)*\"//" -e "/^$name *=/ s/, default = \"([^\"\\\\]|\\\\.)*\"//" fnox.local.toml
    done
    for name in <値の名前>...; do grep -qE "^$name[[:space:]]*=.*provider = \"<名前>\"" fnox.local.toml || echo "移っていない: $name"; done   # 何も出ないことを確かめる。出たら下の git checkout を打たない
    [ -z "$failed" ] || echo "移っていない: 移行が途中で止まった"
    ```

    `fnox.local.toml` に値が無くても `fnox get` は同じ場所の `fnox.toml` から読んで通るので、移せたかの確認は `grep` で行を見る。移っていない値が 1 つでもあったときは `fnox.toml` を変えずに止まる（値は `fnox.toml` に残っている）。何も出なかったことを確かめてから、別に打つ。

    ```bash
    git diff fnox.toml   # 移す値の行だけが変わっていることを確かめる
    git checkout -- fnox.toml
    ```

    `fnox set` は `fnox.toml` の宣言に書かれた `description`・`if_missing`・`default` を `fnox.local.toml` の行に写す。`if_missing` か `default` があると `renew_age_key` は「扱えない形」で止まるので、上の `sed` で消す。次に、`fnox.local.toml` に鍵の定義を写す（下の項目）。`description` は残してよい。
  - ほかの設定: 鍵を定義している設定（多くは `~/.config/fnox/config.toml`）から、`[providers.<名前>]` の表をその設定に写す。表に `recipients` が無ければ、公開鍵（`age-keygen -y <age 鍵のファイル>`）を `recipients = ["<公開鍵>"]` と書き足す。`merge = true` だけの `[providers.<名前>]` の表は、ほかの設定の定義を借りる形なので、同じように `recipients` を書き足す。
- 「provider を書かない値」: その値がこの鍵で暗号化したものなら、次のコマンドで `provider` を書き込む。`repair_provider` は先に設定を退避し、読み出した値が空なら `set` を実行しない。書き込み後に同じ値が読めることを確かめる。確かめられたら、この実行で作った退避を消す。「先に退避がある」と出たときは、ほかの作り直しがその退避を使っているかもしれない。変えずに、その手順を終える。

  ```bash
  # [secrets] と [secrets.<値の名前>] の値
  repair_provider <設定> <名前> <値の名前>

  # [profiles.<profile>.secrets] の値。get と set の両方に -P が付く
  repair_provider <設定> <名前> <値の名前> <profile>
  ```

  「値が空なので上書きしない」と出たときは、設定は変わっていない。provider が 2 つ以上あって `default_provider` が無い設定では、fnox が警告だけを出し、終了コード 0 で空を返すことがある。そのときは `<設定>.bak` を残したまま、その値に `provider` を書き足す。1 行の値なら `<値の名前> = { provider = "<名前>", value = "…" }` の形に、`[secrets.<値の名前>]` の表なら表の中に `provider = "<名前>"` の行を足す。`fnox -c <設定> get <値の名前> </dev/null`（profile の値では `-P <profile>` を足す）で読めることを確かめる。この `.bak` は空で止まった `repair_provider` が作ったもので、値は今の設定に残っている。`rm <設定>.bak` で消してから、同じ `repair_provider` を打ち直す。値が本当に空なら、この関数では直さず、値を登録し直す。

  `[secrets.<値の名前>]` の表は、書き込み後も表のまま残る。`renew_age_key` はこの形を移せる。この鍵では無いことが分かっていて（別の鍵で暗号化した値や、ほかの provider を `default_provider` に持つ設定が親にあるなど）、「この鍵も使っている。除いて進まない」が出ていないときは、止まった設定を除いた残りの一覧が stdout に出ている。`mapfile` で読んだ `cfgs` を手で書き直さず、そのまま `renew_age_key` に渡す。分からない値が 1 つでもあるとき、または「この鍵も使っている」と出たときは、先に直して打ち直す。

**「退避がある」「退避が残っている」と出て止まったときと、age 鍵のファイルが無く、その `.bak` だけがあるとき**は、前の作り直しが途中で終わっている。先へ進まず、次の順で片付けてから最初の手順に戻る。

1. `.new` が残っているときは、`age.txt.bak` の有無で分ける。
   - `age.txt.bak` がある: 最後の差し替えの途中で止まっている。残っている `.new` を元の名前に `mv` して、差し替えを終える（`age.txt` が先、設定が後）。先に終えないと、今の設定の値を読めず、次の手順で打ち間違いと取り違える。終えたら 2 へ進む。
   - `age.txt.bak` が無い: 差し替えの前で止まっている。`age.txt` も設定も古いままなので、今の設定の値は読める。残っている `.new` と設定の `.bak` を `rm -f <残っているパス>...` で消して、最初の手順に戻る。`.bak` を消さないと、`renew_age_key` は「退避（.bak）が残っている」で止まる。
2. `.bak` のある設定の値を、`notify_status` か `app_key_status` で確かめる（使い方は各節の手順）。結果で 3 のどれか 1 つに進む。
3. 次の表の上から当てはまる行を 1 つ選び、その操作を行う。`000`・429・5xx やステータスが出ないときは、まず確かめ直す。やり直しても `000`・429・5xx のままか、ステータスが出ないときは「拒否される」とは読まない。表には進まず、退避を残したまま、届かない原因（接続・DNS・URL・鍵）を直して 2 から確かめ直す。

   | `.bak` の値 | 今の設定の値 | 起こっていること | 次の操作 |
   |---|---|---|---|
   | 2xx | `.bak` と同じ（`cmp <(fnox -c <設定> get <名前>) <(fnox -c <設定>.bak get <名前>) && echo 同じ`） | 差し替えの前に止まっただけ | 4 へ |
   | 2xx | `.bak` と違い、通る | 新しい値が登録され、古い値が消されていない | 古い webhook か App の鍵を消し、`.bak` の値が拒否になることを確かめて 4 へ |
   | 2xx | `.bak` と違い、拒否される | 登録の打ち間違いで止まっていて、使える値は `.bak` だけ | 何も消さず、差し替えの手順（webhook は手順 4、App の鍵は手順 3 の登録）で新しい値を登録し直し、通ることを確かめてから、もう一度 2 から確かめる。新しい値が手元に無ければ先に発行し直す。漏れた疑いがあるときは、登録し直すのを待たずに古いほうを消してよい |
   | 拒否（前の作り直しで古い webhook か App の鍵を消した） | 通る | 差し替えも無効化も済んでいる | 4 へ |
   | 拒否 | 拒否される | 使える値は残っていない | 新しい値を発行し直し、差し替えの手順で登録する。通ることを確かめてから 4 へ |

4. 今の設定（`age.txt` を使う設定のすべて）の値を `fnox -c <設定> get <名前> >/dev/null` で読めることを確かめ、`.bak` を消す。読めない設定があるときは、`age.txt.bak` を消すとその値を失うので、消さずに値を登録し直す。

## Grok Bot のルーティンの webhook

作り直せるのは、そのルーティンの持ち主の bot だけ。見張り役 `agent-watch` が読む値は `~/.config/pelway-agent-notify/fnox.toml` にある（形は [dev-environment.md](../dev-environment.md)「通知用の秘密（agent-watch の fnox 設定と age 鍵）」）。`PELWAY_NOTIFY_FNOX_CONFIG` で場所を変えているときは、その場所に読み替える。

設定が旧形式（`[providers.age]` を使い、`notify_age` が無い形）の PC では、下の `--provider notify_age` の登録が失敗する。先に [dev-environment.md](../dev-environment.md)「通知用の age 鍵への移し替え（既存環境・hatai が手で行う）」を、退避を消すところまで済ませる。

順番は、きっかけで変わる。

- **漏れた疑いがあるとき**: 1 → 2 → 6 → 3 → 4 → 5 → 7 → 8。古い webhook を先に消す。リポジトリの Secret にも同じ webhook を登録しているときは、手順 6 の前に、次の節の手順 1 を済ませる。
- **それ以外**: 1 から 8 の順。新しい値で届くことを手順 4 で確かめてから、古い webhook を消す。
- **PC をなくしたなど、古い設定が手元に無いとき**: 「古い設定が手元に無いとき」に従う。

1. 古い設定を退避する。age 鍵も作り直すときは、`keep_old` の代わりに `renew_age_key` を使う。

   ```bash
   dir=~/.config/pelway-agent-notify
   keep_old "$dir/fnox.toml"
   # age 鍵も作り直すとき: renew_age_key notify_age "$dir/age.txt" "$dir/fnox.toml"
   ```

2. 古い値がまだ通ることを確かめる。2xx が出る。

   ```bash
   notify_status() { webhook_status "$(fnox -c "$1" get PELWAY_NOTIFY_WEBHOOK_URL)" "Bearer $(fnox -c "$1" get PELWAY_NOTIFY_WEBHOOK_KEY)"; }
   notify_status "$dir/fnox.toml.bak"
   ```

3. **新しい値の発行**: 持ち主が Grok Bot にルーティンの webhook の作り直しを頼み、新しい URL と鍵を自分の画面で受け取る。
4. **差し替え**: 2 つとも登録する。入力は画面に出ない。

   ```bash
   for name in PELWAY_NOTIFY_WEBHOOK_URL PELWAY_NOTIFY_WEBHOOK_KEY; do
     read -rsp "$name: " value && echo
     printf '%s' "$value" | fnox -c "$dir/fnox.toml" set --provider notify_age "$name" >/dev/null
   done; unset value; notify_status "$dir/fnox.toml"
   ```

   最後に 2xx が出れば、新しい値は通る。`agent-watch` は送るたびに設定を読むので、再起動は要らない。
5. 同じ webhook をリポジトリの Secret にも登録しているときは、次の節の手順 1〜3 を行う（手順 1 を済ませていれば 2 から）。
6. 古いルーティン（または古い webhook）を、持ち主の bot が消す。
7. **古い値が無効になったことの確認**: 1 行目が 2xx、2 行目が拒否になる。

   ```bash
   notify_status "$dir/fnox.toml"; notify_status "$dir/fnox.toml.bak"
   ```

   テスト通知は GitHub の通知の形で送るので、受け手のルーティンによっては部屋に出ない。見張り役の本物の通知が新しい値で届いていることは、次に通知が出た後の `pitchfork logs agent-watch` の HTTP ステータスで確かめる。
8. 退避を消す。消すまでは、古い値がディスクに残る。

   ```bash
   rm -f "$dir/fnox.toml.bak" "$dir/age.txt.bak"
   ```

## リポジトリの Secret（`GROKBOT_WEBHOOK_URL`・`GROKBOT_WEBHOOK_AUTH`）

差し替えられるのはリポジトリの管理者。**新しい値の発行**は、共通の webhook の持ち主が前の節の手順 3 で行う。持ち主と管理者が別の人なら、持ち主に一時的に管理者の権限を付けるか、二人で同じ画面を使って持ち主が入力し、値をチャットで送らない。

漏れた疑いがあるときは、手順 1 の後に手順 4 を先に行い、新しい値を発行してから 2・3 に進む。

1. 持ち主が、手元に残る古い値で、まだ通ることを確かめる。2xx が出る。GitHub の Secret は登録した後に読み出せないので、確認には手元の値を使う。端末は手順 4 まで閉じない。

   ```bash
   read -rsp '古い URL: ' old_url && echo && read -rsp '古い Authorization（Bearer を含む全体）: ' old_auth && echo && webhook_status "$old_url" "$old_auth"
   ```

   前の節で退避した `.bak` に同じ値があるときは、打たずに読み取る。

   ```bash
   bak=~/.config/pelway-agent-notify/fnox.toml.bak
   old_url="$(fnox -c "$bak" get PELWAY_NOTIFY_WEBHOOK_URL)" && old_auth="Bearer $(fnox -c "$bak" get PELWAY_NOTIFY_WEBHOOK_KEY)" && webhook_status "$old_url" "$old_auth"
   ```

   古い値がどこにも残っていないときは、手順 4 の代わりに、古いルーティンが消えていることを持ち主の画面で確かめ、「古い値では試していない」と記録する。すでに古いルーティンを消したときも、ここでは 2xx にならないので同じ扱いにする。
2. **差し替え**: `GROKBOT_WEBHOOK_AUTH` には `Bearer ` を含むヘッダーの値全体を入れる（`agent-watch` の `PELWAY_NOTIFY_WEBHOOK_KEY` は `Bearer ` を含まない）。

   ```bash
   for name in GROKBOT_WEBHOOK_URL GROKBOT_WEBHOOK_AUTH; do
     read -rsp "$name: " value && echo
     printf '%s' "$value" | gh secret set "$name" -R hatai/Pelway
   done; unset value
   ```

3. 新しい値で届くことを、手動実行のテスト通知で確かめる。実行が終わってから 2 つ目のコマンドを打つ。

   ```bash
   gh workflow run notify-grokbot.yml -R hatai/Pelway
   gh run view -R hatai/Pelway --log "$(gh run list -R hatai/Pelway -w notify-grokbot.yml -e workflow_dispatch -L 1 --json databaseId --jq '.[0].databaseId')" | grep 'HTTP status'
   ```

   `Grok Bot notification delivered. HTTP status: 2xx` と出れば届いている。送信に失敗してもジョブは成功で終わるので、ジョブの色では判断しない。
4. 古い webhook を持ち主の bot が消し、**古い値が無効になったことを確認**する。拒否になる。

   ```bash
   webhook_status "$old_url" "$old_auth"; unset old_url old_auth
   ```

## GitHub App の秘密鍵

App の設定画面を開ける、App の持ち主が行う。鍵の名前は App ごとに違う。

| App | fnox 設定 | provider | age 鍵のファイル | App ID の名前 | 秘密鍵の名前 |
|---|---|---|---|---|---|
| `pelway-dev` | `~/.config/pelway-agent/fnox.toml` | `age` | `~/.config/fnox/age.txt` | `PELWAY_DEV_APP_ID` | `PELWAY_DEV_APP_KEY` |
| `pelway-review` | `~/.config/pelway-agent-review/fnox.toml` | `review_age` | `~/.config/pelway-agent-review/age.txt` | `PELWAY_REVIEW_APP_ID` | `PELWAY_REVIEW_APP_KEY` |
| `pelway-qa` | `~/.config/pelway-agent-qa/fnox.toml` | `qa_age` | `~/.config/pelway-agent-qa/age.txt` | `PELWAY_QA_APP_ID` | `PELWAY_QA_PRIVATE_KEY` |

この表と違う場所に置いているときは、その場所に読み替える。古い設定が手元に無いときは、「古い設定が手元に無いとき」に従う。

1. 漏れた疑いがあるときは、最初に App のインストールを一時停止する（リポジトリの持ち主の Settings → Applications → 対象の App → Suspend）。鍵を消しても、発行済みのトークンは最長 1 時間使えるため。
2. **新しい値の発行**: App の設定画面で新しい秘密鍵を作り、`.pem` を受け取る。鍵が 1 本だけのときは古い鍵を消せないので、必ず先に作る（[GitHub の説明](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/managing-private-keys-for-github-apps)）。
3. **差し替え**: 表の値を入れる。

   ```bash
   cfg=~/.config/pelway-agent/fnox.toml provider=age age=~/.config/fnox/age.txt id=PELWAY_DEV_APP_ID key=PELWAY_DEV_APP_KEY
   ```

   退避して、古い鍵がまだ通ること（200）を確かめる。age 鍵を作り直すかどうかで、打つコマンドが変わる。

   ```bash
   # age 鍵を作り直さないとき
   keep_old "$cfg" && app_key_status "$cfg.bak" "$id" "$key"
   ```

   age 鍵も作り直すときは、先に、その鍵を使う設定をすべて見つける。`pelway-dev` の age 鍵は、fnox のグローバル設定（`~/.config/fnox/config.toml`）や、旧形式の通知用の設定（`[providers.age]` を使う形）も使っていることがある。1 つでも渡し忘れると、その設定の値が読めなくなる。通知用の設定が旧形式なら、先に「Grok Bot のルーティンの webhook」の最初にある移し替えを済ませる。移し替えた設定は下の一覧に出なくなるので、age 鍵が漏れた疑いのときは、通知用の webhook も漏れたものとして、同じ節の「漏れた疑いがあるとき」の順で作り直す。

   ```bash
   cfgs_out=$(mktemp); blocked_out=$(mktemp)
   if configs_using "$age" >"$cfgs_out" 2>"$blocked_out"; then configs_rc=0; else configs_rc=$?; fi
   cat "$blocked_out" >&2
   mapfile -t cfgs <"$cfgs_out"; rm -f "$cfgs_out"
   printf '%s\n' "${cfgs[@]}"
   ```

   ほかの checkout など、`~/.config` の外にも fnox の設定を置いているときは、その場所を `configs_using "$age" <場所>...` と足して打ち直す。`configs_rc` が 1 のときは、stderr に出た設定を確かめる。その設定がすべてこの鍵で暗号化していないと分かっていて、「この鍵も使っている。除いて進まない」が 1 件も出ていないときは、`cfgs` には止まった設定を除いた残りの一覧がすでに入っているので、手で書き直さずにそのまま使う。分からない設定が 1 つでもあるとき、または「この鍵も使っている」と出たときは、上の直し方で直してから打ち直す。`blocked_out` は、手順 6 で止まった設定が同じかを確かめるために残す。`$cfg` が一覧に出ていることを確かめてから進む。設定の古い写しなど、使っていないファイルが混ざっていたら、消すか、`cfgs=(<使う設定>...)` で一覧を作り直す。`$cfg` がシンボリックリンクのときは、一覧に出た実際のパスを `cfg` に入れ直す。

   ```bash
   # age 鍵も作り直すとき
   renew_age_key "$provider" "$age" "${cfgs[@]}" && app_key_status "$cfg.bak" "$id" "$key"
   ```

   age 鍵が漏れた疑いのときは、一覧に出た設定に入っているほかの値も漏れたものとして、それぞれの発行元で作り直す。

   200 が出たら、新しい鍵を登録する。

   ```bash
   pem=<受け取った .pem のパス>
   fnox -c "$cfg" set --provider "$provider" "$key" <"$pem" >/dev/null
   app_key_status "$cfg" "$id" "$key"
   ```

   200 が出たら、手順 4 のコマンドで新しい鍵の指紋を出し（`$cfg.bak` を `$cfg` に替える）、だれに渡した鍵かと一緒に App の持ち主が手元に控える。GitHub の画面には鍵の持ち主が出ないため。控えたら `.pem` を `rm` で消す。
4. App の設定画面で古い鍵を消す。どれが古い鍵かは、画面の SHA256 の指紋を次の出力と比べて決める。

   ```bash
   fnox -c "$cfg.bak" get "$key" | openssl rsa -pubout -outform DER 2>/dev/null | openssl sha256 -binary | openssl base64
   ```

   抜けた人の鍵だけを消すときは、手順 2・3 を飛ばし、その人の鍵を手順 3 の控えの指紋で見分けて消す。確認は、抜けた人の古い鍵が手元に無いので、画面の一覧からその指紋が消えたことで行う。
5. **古い値が無効になったことの確認**: 1 行目が 200、2 行目が 401 になる。

   ```bash
   app_key_status "$cfg" "$id" "$key"
   app_key_status "$cfg.bak" "$id" "$key"
   ```

6. 退避を消す。age 鍵が漏れた疑いのときは、一覧に出た設定のほかの値も作り直し終えてから消す。手順 1 で一時停止したときは、停止から 1 時間たった後に再開する。

   ```bash
   rm -f "$cfg.bak"
   # age 鍵も作り直したとき: 同じ鍵を使う設定のすべての退避と、古い鍵を消す（手順 3 で場所を足したときは、ここでも足す）
   # 一覧を確かめられないときと、使う設定が 1 つも無いときは、age.txt.bak を消さない。
   # 終了コード 1 でも、stderr が手順 3 で確かめたものと同じで、「この鍵も使っている」が無ければ、残りの一覧で消す
   cfgs_out=$(mktemp); blocked_now=$(mktemp)
   if configs_using "$age" >"$cfgs_out" 2>"$blocked_now"; then configs6_rc=0; else configs6_rc=$?; fi
   cat "$blocked_now" >&2
   can_delete=0
   if [ "$configs6_rc" -eq 0 ]; then
     can_delete=1
   elif [ "${configs_rc:-0}" -eq 1 ] && [ -n "${blocked_out:-}" ] && cmp -s "$blocked_now" "$blocked_out" && ! grep -q 'この鍵も使っている' "$blocked_now"; then
     echo "止まった設定は手順 3 で確かめたものと同じ。残りの一覧で退避を消す" >&2
     can_delete=1
   fi
   if [ "$can_delete" -eq 1 ]; then
     mapfile -t cfgs <"$cfgs_out"
     if [ "${#cfgs[@]}" -gt 0 ]; then
       rm -f "${cfgs[@]/%/.bak}" "$age.bak"
       [ -z "${blocked_out:-}" ] || rm -f "$blocked_out"
     else
       echo "この鍵を使う設定が無い。退避は消さない: $age.bak" >&2
     fi
   else
     echo "設定の一覧を確かめられない。退避は消さない: $age.bak" >&2
   fi
   rm -f "$cfgs_out" "$blocked_now"
   ```

## 古い設定が手元に無いとき

PC をなくしたときなど、退避する元が無い場合の進め方。古い値では試せないので、消したことを画面で確かめ、「古い値では試していない」と記録する。

次のコマンドの `new_config` は、age 鍵のファイルがすでにあれば、それを使い回す。打つ前に、次を確かめる。

- **使い回してよいのは、その PC で作った age 鍵だけ**。なくした PC やバックアップから戻した鍵は、漏れたものとして扱う。
- 漏れた疑いのある age 鍵が残っているときは、使い回さず、先に鍵を作り直す。`configs_using <age 鍵のファイル>` で、その鍵を使う設定を探す。`~/.config` の外に置いた設定があれば、その場所も足す。
  - 通知用の設定が旧形式のとき: 先に「Grok Bot のルーティンの webhook」の最初にある移し替えを済ませ、その webhook も漏れたものとして作り直す。
  - 設定が見つかったとき: `renew_age_key` で作り直してから進む。`configs_using` が終了コード 1 で止まったとき、残りの一覧をそのまま使えるのは、「この鍵も使っている。除いて進まない」が出ておらず、止まった設定がこの鍵を使っていないと分かっているときだけである。見つかった設定の値はすべて漏れたものとして、それぞれの発行元で作り直す。終わったら、各設定の `.bak` と鍵の `.bak` を消す。
  - 何も表示されず、1 つも無いとき（「受け継いでいる」「provider を書かない値」と出て止まったときは、上の直し方に従う。何も出ないときだけが 1 つも無いことである）: 鍵のファイルを消さず、`mv <age 鍵のファイル> <age 鍵のファイル>.old` で名前を変えてから進む。使っているほかの道具が無いと分かってから消す。
- `new_config` が「すでにある」と出して止まったときは、設定はもうあるので作らなくてよい。その設定の age 鍵が、この PC で作った、漏れた疑いの無いものだと確かめ、`new_config` を飛ばして値の登録に進む。

- **webhook**: 古いルーティンを持ち主の bot が消し、画面から無くなったことを確かめる。次のコマンドで設定を作り、「Grok Bot のルーティンの webhook」の手順 3 と 4 を行う。手順 4 の 2xx で終わりとする。同じ webhook をリポジトリの Secret にも登録しているときは、「リポジトリの Secret」の手順 2 と 3 も行う。

  ```bash
  dir=~/.config/pelway-agent-notify
  notify_status() { webhook_status "$(fnox -c "$1" get PELWAY_NOTIFY_WEBHOOK_URL)" "Bearer $(fnox -c "$1" get PELWAY_NOTIFY_WEBHOOK_KEY)"; }
  new_config "$dir/fnox.toml" notify_age "$dir/age.txt"
  ```

- **GitHub App の秘密鍵**: 「GitHub App の秘密鍵」の手順 1 と 2 を行い、画面で古い鍵を消す。控えの指紋で見分け、控えが無ければ、新しい鍵のほかをすべて消す（ほかの人が使っている鍵も止まるので、先に知らせる）。1 時間たってから一時停止を解く。その App を使い続けるときだけ、表の値を入れて設定を作り直す。App ID は App の設定画面にある。

  ```bash
  cfg=~/.config/pelway-agent/fnox.toml provider=age age=~/.config/fnox/age.txt id=PELWAY_DEV_APP_ID key=PELWAY_DEV_APP_KEY
  new_config "$cfg" "$provider" "$age"
  printf '%s' '<App ID>' | fnox -c "$cfg" set --provider "$provider" "$id" >/dev/null
  ```

  ```bash
  pem=<受け取った .pem のパス>
  fnox -c "$cfg" set --provider "$provider" "$key" <"$pem" >/dev/null
  app_key_status "$cfg" "$id" "$key"
  ```

  200 が出たら、手順 3 と同じように指紋を控えて `.pem` を消す。
