#!/usr/bin/env bash
# scripts/agent-gh から source される dev 役割の引数検証ライブラリ。
# 単体実行はしない。読み込み失敗時は呼び出し元（scripts/agent-gh）が exit 2 で止まる。

# dev 役の gh 経路の引数を、トークン発行の前に許可リストで確かめる（#684）。
# これは事故防止の追加策で、攻撃者への境界ではない。防御の境界は GitHub の ruleset と必須チェックにある。
# api は GET と、運用で使う限定的な POST/PATCH だけを許し、Git Data API の書き込みと GraphQL mutation は拒否する。
dev_reject_gh() {
  echo "agent-gh: dev の gh 経路ではこの呼び出しは許可されていません（#684。Git Data API の書き込み・GraphQL mutation・auth token は拒否。workflow_dispatch は pullfrog.yml の ref=main のみ許可）" >&2
  exit 2
}

dev_dispatch_field_shape_allowed() {
  local field="$1"
  [[ "$field" == ref=* ]] && return 0
  [[ "$field" =~ ^inputs\[[A-Za-z0-9_-]+\]= ]]
}

dev_check_api() {
  local endpoint="" method="" a writeish=0 graphql_input=0 graphql_query="" compact
  local input_file=0 ref_count=0 ref_value="" dispatch_field_invalid=0 endpoint_placeholder=0 endpoint_query=0 field
  while (($#)); do
    a="$1"; shift
    case "$a" in
      -X|--method) (($#)) || dev_reject_gh; method="${1^^}"; shift ;;
      --method=*) method="${a#--method=}"; method="${method^^}" ;;
      --input) writeish=1; graphql_input=1; input_file=1; (($#)) || dev_reject_gh; shift ;;
      --input=*) writeish=1; graphql_input=1; input_file=1 ;;
      -f|--field|-F|--raw-field)
        writeish=1
        (($#)) || dev_reject_gh
        field="$1"
        [[ "$field" == query=* ]] && graphql_query="${field#query=}"
        if [[ "$field" == ref=* ]]; then
          ((ref_count += 1))
          ref_value="${field#ref=}"
        elif ! dev_dispatch_field_shape_allowed "$field"; then
          dispatch_field_invalid=1
        fi
        shift ;;
      --field=*|--raw-field=*)
        writeish=1
        field="${a#--*=}"
        [[ "$field" == query=* ]] && graphql_query="${field#query=}"
        if [[ "$field" == ref=* ]]; then
          ((ref_count += 1))
          ref_value="${field#ref=}"
        elif ! dev_dispatch_field_shape_allowed "$field"; then
          dispatch_field_invalid=1
        fi ;;
      --hostname|--hostname=*) dev_reject_gh ;;
      --jq|-q|--template|-t|-H|--header|--header=*|--jq=*|--template=*)
        case "$a" in
          --jq=*|--template=*|--header=*) ;;
          --*) (($#)) && shift ;;
          -q|-t|-H) (($#)) && shift ;;
        esac ;;
      --paginate|--slurp|--include|-i|--silent|--allow-escape-sequences|--no-print-headers) ;;
      --) ;;
      -*) dev_reject_gh ;;
      *) [[ -z "$endpoint" ]] && endpoint="$a" ;;
    esac
  done
  [[ -n "$endpoint" ]] || dev_reject_gh
  [[ "$endpoint" != *://* ]] || dev_reject_gh
  [[ "$endpoint" == *\?* ]] && endpoint_query=1
  [[ "$endpoint" == *'{owner}'* || "$endpoint" == *'{repo}'* ]] && endpoint_placeholder=1
  endpoint="/${endpoint#/}"
  endpoint="${endpoint%%\?*}"
  # gh は {owner}/{repo} をリポジトリに解決する。agent-gh は対象を hatai/Pelway に固定しているため、
  # 比較の前にプレースホルダをリテラルに置き換えて許可リストの形を揃える。
  endpoint="${endpoint//\{owner\}/hatai}"
  endpoint="${endpoint//\{repo\}/Pelway}"
  if [[ "$endpoint" == /graphql || "$endpoint" == /graphql/ ]]; then
    # GraphQL は REST のメソッドで読み書きを分けられない。運用で必要な読み取り query だけを許し、
    # mutation / subscription と --input は拒否する。query の文字列検査は事故防止の近似であり、境界ではない。
    ((graphql_input == 0)) || dev_reject_gh
    [[ -n "$graphql_query" ]] || dev_reject_gh
    compact="$(printf '%s' "$graphql_query" | tr -d '[:space:]')"
    [[ "$compact" != *mutation* && "$compact" != *subscription* && "$compact" != *createCommitOnBranch* ]] || dev_reject_gh
    [[ "$compact" == query* || "$compact" == \{* ]] || dev_reject_gh
    return 0
  fi
  if [[ -z "$method" ]]; then
    if ((writeish)); then method=POST; else method=GET; fi
  fi
  # Git Data API の書き込みは Git 側の名義確認を迂回する。読み取りは許す。
  if [[ "$endpoint" =~ ^/repos/[^/]+/[^/]+/git/(commits|refs|trees|blobs)(/|$) && "$method" != GET && "$method" != HEAD ]]; then
    dev_reject_gh
  fi
  case "$method" in
    GET|HEAD) return 0 ;;
  esac
  case "$method $endpoint" in
    "POST /repos/hatai/Pelway/actions/workflows/pullfrog.yml/dispatches")
      ((endpoint_placeholder == 0)) || dev_reject_gh
      ((endpoint_query == 0)) || dev_reject_gh
      ((input_file == 0)) || dev_reject_gh
      ((dispatch_field_invalid == 0)) || dev_reject_gh
      ((ref_count == 1)) || dev_reject_gh
      [[ "$ref_value" == main ]] || dev_reject_gh
      ;;
    "POST /repos/hatai/Pelway/issues"|"POST /repos/hatai/Pelway/milestones"|"POST /repos/hatai/Pelway/issues/"*"/comments"|"PATCH /repos/hatai/Pelway/issues/"*|"PATCH /repos/hatai/Pelway/pulls/"*|"POST /repos/hatai/Pelway/pulls/"*"/comments/"*"/replies"|"POST /repos/hatai/Pelway/actions/runs/"*"/rerun"|"POST /repos/hatai/Pelway/actions/runs/"*"/rerun-failed-jobs") ;;
    *) dev_reject_gh ;;
  esac
}

dev_check_gh_args() {
  case "${1:-}" in
    api) shift; dev_check_api "$@" ;;
    auth) dev_reject_gh ;;
    issue) case "${2:-}" in create|edit|list|view|comment) ;; *) dev_reject_gh ;; esac ;;
    pr) case "${2:-}" in checks|comment|create|diff|edit|list|ready|update-branch|view) ;; *) dev_reject_gh ;; esac ;;
    run) case "${2:-}" in rerun|view|list) ;; *) dev_reject_gh ;; esac ;;
    search) case "${2:-}" in repos|code) ;; *) dev_reject_gh ;; esac ;;
    repo) [[ "${2:-}" == view ]] || dev_reject_gh ;;
    release) [[ "${2:-}" == download ]] || dev_reject_gh ;;
    label) case "${2:-}" in create|list) ;; *) dev_reject_gh ;; esac ;;
    *) dev_reject_gh ;;
  esac
}
