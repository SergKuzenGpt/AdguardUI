#!/opt/bin/sh
# Shared URL normalization for Panel v2 exclusion sources.

exclusions_is_gist_url() {
  exclusions_gist_candidate="${1%%#*}"
  exclusions_gist_candidate="${exclusions_gist_candidate%%\?*}"
  printf '%s' "$exclusions_gist_candidate" | grep -Eq '^https?://gist\.githubusercontent\.com/[^/?#]+/[^/?#]+/raw(/[^?#]*)?$'
}

exclusions_strip_cache_query() {
  exclusions_query_rest="$1"
  exclusions_query_result=''
  exclusions_query_separator=''
  while :; do
    case "$exclusions_query_rest" in
      *'&'*)
        exclusions_query_item="${exclusions_query_rest%%&*}"
        exclusions_query_rest="${exclusions_query_rest#*&}"
        exclusions_query_more=true
        ;;
      *)
        exclusions_query_item="$exclusions_query_rest"
        exclusions_query_more=false
        ;;
    esac
    exclusions_query_name="${exclusions_query_item%%=*}"
    if [ -n "$exclusions_query_item" ] && [ "$exclusions_query_name" != _ ]; then
      exclusions_query_result="$exclusions_query_result$exclusions_query_separator$exclusions_query_item"
      exclusions_query_separator='&'
    fi
    [ "$exclusions_query_more" = true ] || break
  done
  printf '%s' "$exclusions_query_result"
}

exclusions_canonical_source_url() {
  exclusions_url_input="$1"
  exclusions_url_fragment=''
  exclusions_url_without_fragment="$exclusions_url_input"
  case "$exclusions_url_without_fragment" in
    *'#'*)
      exclusions_url_fragment="#${exclusions_url_without_fragment#*#}"
      exclusions_url_without_fragment="${exclusions_url_without_fragment%%#*}"
      ;;
  esac

  exclusions_url_query=''
  exclusions_url_base="$exclusions_url_without_fragment"
  case "$exclusions_url_base" in
    *'?'*)
      exclusions_url_query="${exclusions_url_base#*\?}"
      exclusions_url_base="${exclusions_url_base%%\?*}"
      ;;
  esac

  if ! exclusions_is_gist_url "$exclusions_url_input"; then
    printf '%s' "$exclusions_url_input"
    return 0
  fi

  exclusions_url_base="$(printf '%s' "$exclusions_url_base" | sed -E 's#^(https?://gist\.githubusercontent\.com/[^/]+/[^/]+/raw)/[0-9A-Fa-f]{40}(/.*)?$#\1\2#')"
  exclusions_url_query="$(exclusions_strip_cache_query "$exclusions_url_query")"

  printf '%s' "$exclusions_url_base"
  [ -z "$exclusions_url_query" ] || printf '?%s' "$exclusions_url_query"
  printf '%s' "$exclusions_url_fragment"
}

exclusions_source_download_url() {
  exclusions_download_input="$1"
  exclusions_download_token="$2"
  exclusions_download_canonical="$(exclusions_canonical_source_url "$exclusions_download_input")"
  if ! exclusions_is_gist_url "$exclusions_download_canonical"; then
    printf '%s' "$exclusions_download_input"
    return 0
  fi

  exclusions_download_fragment=''
  exclusions_download_base="$exclusions_download_canonical"
  case "$exclusions_download_base" in
    *'#'*)
      exclusions_download_fragment="#${exclusions_download_base#*#}"
      exclusions_download_base="${exclusions_download_base%%#*}"
      ;;
  esac
  case "$exclusions_download_base" in
    *'?'*) exclusions_download_separator='&' ;;
    *) exclusions_download_separator='?' ;;
  esac
  printf '%s%s_=%s%s' "$exclusions_download_base" "$exclusions_download_separator" "$exclusions_download_token" "$exclusions_download_fragment"
}

exclusions_normalize_state_json() {
  exclusions_state_input="$1"
  exclusions_state_general="$(printf '%s' "$exclusions_state_input" | jq -r '.general_url')" || return 1
  exclusions_state_selective="$(printf '%s' "$exclusions_state_input" | jq -r '.selective_url')" || return 1
  exclusions_state_general="$(exclusions_canonical_source_url "$exclusions_state_general")" || return 1
  exclusions_state_selective="$(exclusions_canonical_source_url "$exclusions_state_selective")" || return 1
  printf '%s' "$exclusions_state_input" | jq -c --arg general "$exclusions_state_general" --arg selective "$exclusions_state_selective" '.general_url=$general | .selective_url=$selective'
}
