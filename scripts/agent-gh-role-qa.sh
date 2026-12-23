#!/usr/bin/env bash
# scripts/agent-gh から source される qa 役割の引数検証ライブラリ。
# 単体実行はしない。読み込み失敗時は呼び出し元（scripts/agent-gh）が exit 2 で止まる。

# qa の引数を確かめる。許可リスト方式（#305 の案bと同じ考え方）で、それ以外の呼び出しはトークン発行前に
# 終了コード 2 で拒否する。読み取りは gh の引数をそのまま渡すが、形を固定し、api は GET の既定のままにする
# （--method・--input・-f・-F を受け付けない）。
qa_usage() {
  echo "usage: $0 qa comment <番号> --body-file <path|->" >&2
  echo "       $0 qa issue view <番号> --json <fields> [--jq <expr>]" >&2
  echo "       $0 qa pr view <番号> --json <fields> [--jq <expr>]" >&2
  echo "       $0 qa pr diff <番号> [--name-only]" >&2
  echo "       $0 qa pr checks <番号> [--required]" >&2
  echo "       $0 qa api <許可された GET endpoint> [--paginate] [--jq <expr>]" >&2
}

qa_json_fields_ok() { [[ "$1" =~ ^[A-Za-z0-9_,]+$ ]]; }

# qa に通す --jq では、gojq が子プロセスの環境を読む env / $ENV と、入力をもう 1 つ読む
# input / inputs を拒否する。字句の厳密な解析はせず、部分文字列でも拒否側に倒す
# （`.environment` のような JSON の項目名まで拒否されるが、QA の読み取りには不要）。
qa_jq_expr_ok() {
  local expr="$1"
  [[ "$expr" != *env* && "$expr" != *ENV* && "$expr" != *input* ]]
}

# qa api で許可する GET endpoint。QA が必要とする hatai/Pelway の読み取りだけに絞る。
qa_api_path_allowed() {
  local path="$1" re
  [[ "$path" == *'#'* || "$path" == *[[:space:]]* ]] && return 1
  re='^repos/hatai/Pelway/issues/[0-9]+(/comments)?$'
  [[ "$path" =~ $re ]] && return 0
  re='^repos/hatai/Pelway/compare/main[.][.][.][0-9a-f]{40}$'
  [[ "$path" =~ $re ]] && return 0
  re='^repos/hatai/Pelway/contents/[^?[:space:]]+[?]ref=(main|[0-9a-f]{40})$'
  if [[ "$path" =~ $re ]]; then
    local content_path="${path#repos/hatai/Pelway/contents/}"
    content_path="${content_path%%\?ref=*}"
    [[ "$content_path" != *..* && "$content_path" != *%* ]] && return 0
  fi
  re='^repos/hatai/Pelway/commits/[0-9a-f]{40}/check-runs$'
  [[ "$path" =~ $re ]] && return 0
  return 1
}

qa_reject_args() {
  qa_usage
  exit 2
}

qa_check_view_args() {
  # qa_check_view_args <issue|pr> <残りの引数...>: `<kind> view <番号> --json <fields> [--jq <expr>]`
  shift
  [[ "${1:-}" == view && "${2:-}" =~ ^[0-9]+$ && "${3:-}" == --json ]] || qa_reject_args
  qa_json_fields_ok "${4:-}" || qa_reject_args
  if (($# == 4)); then
    return 0
  fi
  [[ $# -eq 6 && "${5:-}" == --jq && -n "${6:-}" ]] || qa_reject_args
  qa_jq_expr_ok "$6" || qa_reject_args
}

qa_check_api_args() {
  # qa_check_api_args <残りの引数...>: `api <endpoint> [--paginate] [--jq <expr>]`
  (($# >= 1)) || qa_reject_args
  local path="$1" paginate=0 jq=0
  qa_api_path_allowed "$path" || qa_reject_args
  shift
  while (($#)); do
    case "$1" in
      --paginate)
        ((paginate == 0)) || qa_reject_args
        paginate=1
        ;;
      --jq)
        ((jq == 0 && $# >= 2)) || qa_reject_args
        [[ -n "$2" ]] || qa_reject_args
        qa_jq_expr_ok "$2" || qa_reject_args
        jq=1
        shift
        ;;
      *)
        qa_reject_args
        ;;
    esac
    shift
  done
}

qa_check_args() {
  case "${1:-}" in
    comment)
      if [[ $# -ne 4 || "$3" != "--body-file" || ! "$2" =~ ^[0-9]+$ ]]; then
        qa_reject_args
      fi
      if [[ "$4" != "-" && ! -r "$4" ]]; then
        echo "agent-gh: --body-file のファイルを読めません" >&2
        exit 2
      fi
      ;;
    issue)
      shift
      qa_check_view_args issue "$@"
      ;;
    pr)
      case "${2:-}" in
        view)
          shift
          qa_check_view_args pr "$@"
          ;;
        diff)
          [[ "${3:-}" =~ ^[0-9]+$ ]] || qa_reject_args
          [[ $# -eq 3 || ($# -eq 4 && "${4:-}" == --name-only) ]] || qa_reject_args
          ;;
        checks)
          [[ "${3:-}" =~ ^[0-9]+$ ]] || qa_reject_args
          [[ $# -eq 3 || ($# -eq 4 && "${4:-}" == --required) ]] || qa_reject_args
          ;;
        *) qa_reject_args ;;
      esac
      ;;
    api)
      shift
      qa_check_api_args "$@"
      ;;
    *) qa_reject_args ;;
  esac
}
