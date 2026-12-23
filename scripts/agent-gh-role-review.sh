#!/usr/bin/env bash
# scripts/agent-gh から source される review 役割の引数検証ライブラリ。
# 単体実行はしない。読み込み失敗時は呼び出し元（scripts/agent-gh）が exit 2 で止まる。

# review_api_args_allowed <args...>: review 名義の `gh api` が GET の読み取りに留まるかを
# 許可リストで判定する。値を取らないフラグは --paginate・--slurp だけ、値を取るフラグは
# -H/--header・-q/--jq・-t/--template・--method/-X の GET 形だけを許す。ファイルや本文を
# 送信する -f/--raw-field・-F/--field・--input、GET 以外のメソッド、メソッド上書きのヘッダ、
# 許可リストに無いフラグは拒否する。短いオプションは束ね書きを 1 文字ずつ読む。
review_api_args_allowed() {
  local arg cluster ch val
  while (($#)); do
    arg="$1"
    shift
    case "$arg" in
      --) break ;;
      --paginate|--slurp) ;;
      --header|--jq|--template)
        (($# >= 1)) || return 1
        val="$1"
        shift
        [[ "$arg" != "--header" || "${val,,}" != *x-http-method-override:* ]] || return 1
        ;;
      --header=*)
        [[ "${arg,,}" != *x-http-method-override:* ]] || return 1
        ;;
      --jq=*|--template=*) ;;
      --method)
        (($# >= 1)) || return 1
        [[ "$1" =~ ^[Gg][Ee][Tt]$ ]] || return 1
        shift
        ;;
      --method=[Gg][Ee][Tt]) ;;
      --*)
        return 1
        ;;
      -*)
        cluster="${arg#-}"
        while [[ -n "$cluster" ]]; do
          ch="${cluster:0:1}"
          cluster="${cluster:1}"
          case "$ch" in
            X)
              if [[ -z "$cluster" ]]; then
                (($# >= 1)) || return 1
                cluster="$1"
                shift
              fi
              cluster="${cluster#=}"
              [[ "$cluster" =~ ^[Gg][Ee][Tt]$ ]] || return 1
              cluster=""
              ;;
            f|F)
              return 1
              ;;
            q|H|t)
              if [[ -z "$cluster" ]]; then
                (($# >= 1)) || return 1
                val="$1"
                shift
              else
                val="${cluster#=}"
              fi
              [[ "$ch" != "H" || "${val,,}" != *x-http-method-override:* ]] || return 1
              cluster=""
              ;;
            *)
              return 1
              ;;
          esac
        done
        ;;
      *)
        # `-` で始まらない位置引数（endpoint）は許す
        ;;
    esac
  done
  return 0
}

# review_pr_review_args_allowed <args...>: review 投稿の引数を正の許可リストで検査する。
# ローカルファイルを読む --body-file（短い形 -F）は標準入力を示す `-` だけを許し、
# それ以外に許すのは --approve・--request-changes・--comment・--body・--repo とその短い形だけ。
# 知らない長いオプションと、値を取るかどうか分からない短いオプションは拒否側に倒す
# （gh にファイルを読むフラグが増えたときに黙って開かないため）。
review_pr_review_args_allowed() {
  local arg cluster ch val
  while (($#)); do
    arg="$1"
    shift
    case "$arg" in
      --) break ;;
      --body-file)
        (($# >= 1)) || return 1
        [[ "$1" == "-" ]] || return 1
        shift
        ;;
      --body-file=-) ;;
      --body-file=*) return 1 ;;
      --approve|--request-changes|--comment) ;;
      --body|--repo)
        (($# >= 1)) || return 1
        shift
        ;;
      --body=*|--repo=*) ;;
      # 知らない長いオプションは通さない。gh にファイルを読むフラグが増えたときに
      # 黙って開かないよう、必要なものだけを並べる
      --*) return 1 ;;
      -*)
        cluster="${arg#-}"
        while [[ -n "$cluster" ]]; do
          ch="${cluster:0:1}"
          cluster="${cluster:1}"
          case "$ch" in
            a|c|r) ;;
            b|R)
              if [[ -z "$cluster" ]]; then
                (($# >= 1)) || return 1
                shift
              fi
              cluster=""
              ;;
            F)
              if [[ -n "$cluster" ]]; then
                val="${cluster#=}"
              else
                (($# >= 1)) || return 1
                val="$1"
                shift
              fi
              [[ "$val" == "-" ]] || return 1
              cluster=""
              ;;
            *)
              return 1
              ;;
          esac
        done
        ;;
      *)
        ;;
    esac
  done
  return 0
}

# review_args_file_input_free <args...>: review 名義の gh の引数すべてについて、サブコマンドを
# 問わずローカルファイルを読む形（--input・--body-file / -F のファイル指定）が無いことを確かめる。
# 標準入力を示す `-` だけを許す。短いオプションの束ね書きは F 以外の文字を値を取らないものとして
# 読み進めるため、値を取る短いオプションの結合形（-R<値> など）では誤って拒否することがあるが、
# 拒否側にだけ倒れる（取りこぼしは無い）。
review_args_file_input_free() {
  local arg cluster ch val
  while (($#)); do
    arg="$1"
    shift
    case "$arg" in
      --input|--input=*) return 1 ;;
      --body-file)
        (($# >= 1)) || return 1
        [[ "$1" == "-" ]] || return 1
        shift
        ;;
      --body-file=-) ;;
      --body-file=*) return 1 ;;
      --*) ;;
      -*)
        cluster="${arg#-}"
        while [[ -n "$cluster" ]]; do
          ch="${cluster:0:1}"
          cluster="${cluster:1}"
          if [[ "$ch" == "F" ]]; then
            if [[ -n "$cluster" ]]; then
              val="${cluster#=}"
            else
              (($# >= 1)) || return 1
              val="$1"
              shift
            fi
            [[ "$val" == "-" ]] || return 1
            cluster=""
          fi
        done
        ;;
      *) ;;
    esac
  done
  return 0
}

# review_repo_flag_skip <親コマンドより後の引数...>: cobra の persistent flag
#（-R/--repo）を値ごと読み飛ばし、subcommand までに読み飛ばした引数の数を出力する。
# subcommand が無いとき、分からないフラグが先に来るとき、値が足りないときは失敗する
# （値を取るフラグの読み違いで書き込み系の subcommand を取りこぼさないため）。
review_repo_flag_skip() {
  local n=0
  while (($#)); do
    case "$1" in
      --repo)
        shift
        (($#)) || return 1
        shift
        n=$((n + 2))
        ;;
      --repo=*) shift; n=$((n + 1)) ;;
      -R)
        shift
        (($#)) || return 1
        shift
        n=$((n + 2))
        ;;
      -R?*) shift; n=$((n + 1)) ;;
      -*) return 1 ;;
      *) printf '%s\n' "$n"; return 0 ;;
    esac
  done
  return 1
}

# review_csv_has <csv> <名前>: コンマ区切りの一覧に名前があるかを判定する。
# 一覧の文字列全体への部分列一致ではなく、コンマで分けた単一要素との完全一致で判定する。
review_csv_has() {
  local csv="$1" name="$2" item
  local -a items=()
  [[ -n "$name" ]] || return 1
  IFS=',' read -r -a items <<< "$csv"
  for item in "${items[@]}"; do
    [[ "$item" == "$name" ]] && return 0
  done
  return 1
}

# review_read_args_allowed <bool長名csv> <値長名csv> <bool短名> <値短名> <位置引数の上限> <args...>:
# 閲覧系 gh サブコマンドの引数を正の許可リストで検査する。--web / -w のようなブラウザー起動や
# 端末制御の選択肢は一覧に入れず、知らないフラグ・値のないフラグ・余分な位置引数は拒否側に倒す。
# bool の長いフラグは `--flag[=true|false]`、値を取るフラグは `--flag <値>` / `--flag=<値>`、
# 短いフラグは cobra/pflag の束ね書き（値を取る文字の後ろの残りはその値）に合わせて読む。
review_read_args_allowed() {
  local bool_long="$1" value_long="$2" bool_short="$3" value_short="$4" max_positional="$5"
  shift 5
  local arg name val cluster ch positional=0
  while (($#)); do
    arg="$1"
    shift
    case "$arg" in
      --)
        positional=$((positional + $#))
        break
        ;;
      --*=*)
        name="${arg%%=*}"
        name="${name#--}"
        val="${arg#*=}"
        if review_csv_has "$bool_long" "$name"; then
          [[ "$val" == "true" || "$val" == "false" ]] || return 1
        elif review_csv_has "$value_long" "$name"; then
          [[ -n "$val" ]] || return 1
        else
          return 1
        fi
        ;;
      --*)
        name="${arg#--}"
        if review_csv_has "$bool_long" "$name"; then
          :
        elif review_csv_has "$value_long" "$name"; then
          (($# >= 1)) || return 1
          [[ -n "$1" ]] || return 1
          shift
        else
          return 1
        fi
        ;;
      -?*)
        cluster="${arg#-}"
        while [[ -n "$cluster" ]]; do
          ch="${cluster:0:1}"
          cluster="${cluster:1}"
          if [[ -n "$value_short" && "$value_short" == *"$ch"* ]]; then
            if [[ -n "$cluster" ]]; then
              val="${cluster#=}"
              [[ -n "$val" ]] || return 1
              cluster=""
            else
              (($# >= 1)) || return 1
              [[ -n "$1" ]] || return 1
              shift
            fi
          elif [[ -n "$bool_short" && "$bool_short" == *"$ch"* ]]; then
            if [[ "$cluster" == =* ]]; then
              val="${cluster#=}"
              [[ "$val" == "true" || "$val" == "false" ]] || return 1
              cluster=""
            fi
          else
            return 1
          fi
        done
        ;;
      *)
        positional=$((positional + 1))
        ;;
    esac
  done
  ((positional <= max_positional))
}

# review_gh_args_allowed <args...>: review 名義で許可する gh 呼び出しかを判定する。
# すべての引数を通用のファイル入力検査に掛けたうえで、サブコマンドを review-pr が使う
# 読み取り系（＋レビュー投稿の pr review）に絞る。api は GET だけ、pr review と閲覧系は正の
# 許可リストで検査する。git はこの関数の対象外で、呼び出し側で拒否する。
review_gh_args_allowed() {
  review_args_file_input_free "$@" || return 1
  local skip sub_start subcmd
  case "${1:-}" in
    api)
      review_api_args_allowed "${@:2}"
      ;;
    issue)
      skip="$(review_repo_flag_skip "${@:2}")" || return 1
      sub_start=$((skip + 2))
      [[ "${*:$sub_start:1}" == "view" ]] || return 1
      review_read_args_allowed "comments" "jq,json,template,repo" "c" "qtR" 1 "${@:$((sub_start + 1))}"
      ;;
    pr)
      skip="$(review_repo_flag_skip "${@:2}")" || return 1
      sub_start=$((skip + 2))
      subcmd="${*:$sub_start:1}"
      case "$subcmd" in
        view)
          review_read_args_allowed "comments" "jq,json,template,repo" "c" "qtR" 1 "${@:$((sub_start + 1))}"
          ;;
        diff)
          review_read_args_allowed "name-only,patch" "exclude,repo" "" "eR" 1 "${@:$((sub_start + 1))}"
          ;;
        checks)
          review_read_args_allowed "fail-fast,required,watch" "interval,jq,json,template,repo" "" "iqtR" 1 "${@:$((sub_start + 1))}"
          ;;
        review)
          review_pr_review_args_allowed "${@:$((sub_start + 1))}"
          ;;
        *) return 1 ;;
      esac
      ;;
    run)
      skip="$(review_repo_flag_skip "${@:2}")" || return 1
      sub_start=$((skip + 2))
      case "${*:$sub_start:1}" in
        list)
          review_read_args_allowed "all" "branch,commit,created,event,jq,json,limit,status,template,user,workflow,repo" "a" "bceqLstuwR" 0 "${@:$((sub_start + 1))}"
          ;;
        view)
          review_read_args_allowed "exit-status,log,log-failed,verbose" "attempt,job,jq,json,template,repo" "v" "ajqtR" 1 "${@:$((sub_start + 1))}"
          ;;
        *) return 1 ;;
      esac
      ;;
    *)
      return 1
      ;;
  esac
}
