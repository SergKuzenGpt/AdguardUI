#!/opt/bin/sh

export PATH="/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin"
export HOME="/opt/root"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"

CLI="/opt/bin/adguardvpn-cli"
FAVORITES_FILE="/opt/var/vpn-panel-favorites.json"
SETTINGS_FILE="/opt/var/vpn-panel-settings.json"

json_escape() {
  printf '%s' "$1" | awk '
    BEGIN { ORS="" }
    {
      gsub(/\\/,"\\\\");
      gsub(/"/,"\\\"");
      gsub(/\r/,"\\r");
      gsub(/\t/,"\\t");
      if (NR > 1) {
        printf "\\n";
      }
      printf "%s", $0;
    }'
}

strip_ansi() {
  awk '{ gsub(/\033\[[0-9;]*m/, ""); print }'
}

send_json() {
  echo "Content-Type: application/json"
  echo "Cache-Control: no-store"
  echo ""
  printf '%s\n' "$1"
}

error_json() {
  ACTION="$1"
  CODE="$2"
  MESSAGE="$3"
  DETAILS="$4"

  ACTION_ESC="$(json_escape "$ACTION")"
  MESSAGE_ESC="$(json_escape "$MESSAGE")"
  DETAILS_ESC="$(json_escape "$DETAILS")"

  send_json "{\"ok\":false,\"action\":\"$ACTION_ESC\",\"message\":\"$MESSAGE_ESC\",\"error\":{\"code\":\"$CODE\",\"details\":\"$DETAILS_ESC\"}}"
  exit 0
}

read_body() {
  if [ "$REQUEST_METHOD" = "POST" ] && [ -n "$CONTENT_LENGTH" ]; then
    dd bs=1 count="$CONTENT_LENGTH" 2>/dev/null
  fi
}

raw_params() {
  if [ "$REQUEST_METHOD" = "POST" ]; then
    read_body
    return 0
  fi

  if [ -n "$QUERY_STRING" ]; then
    printf '%s' "$QUERY_STRING"
    return 0
  fi

  case "$REQUEST_URI" in
    *\?*) printf '%s' "${REQUEST_URI#*\?}" ;;
    *)    printf '' ;;
  esac
}

urldecode() {
  VALUE="$(printf '%s' "$1" | sed 's/+/ /g; s/%/\\x/g')"
  printf '%b' "$VALUE"
}

get_param() {
  KEY="$1"
  SRC="$2"

  OLDIFS="$IFS"
  IFS='&'
  set -- $SRC
  IFS="$OLDIFS"

  for PART in "$@"; do
    case "$PART" in
      "$KEY"=*)
        urldecode "${PART#*=}"
        return 0
        ;;
    esac
  done

  return 1
}

require_post() {
  [ "$REQUEST_METHOD" = "POST" ] || error_json "$1" "METHOD_NOT_ALLOWED" "POST required" "This action must be called with POST"
}

ensure_favorites_file() {
  mkdir -p /opt/var

  if [ ! -f "$FAVORITES_FILE" ]; then
    printf '[]' > "$FAVORITES_FILE"
    return 0
  fi

  CLEAN="$(tr -d '\r\n\t ' < "$FAVORITES_FILE")"
  case "$CLEAN" in
    \[*\]) ;;
    *) printf '[]' > "$FAVORITES_FILE" ;;
  esac
}

ensure_settings_file() {
  mkdir -p /opt/var

  if [ ! -f "$SETTINGS_FILE" ]; then
    printf '{"desktop":{"panelOpacity":"0.08","bgSize":"148","bgPosX":"97","bgPosY":"40"},"mobile":{"panelOpacity":"0.12","bgSize":"162","bgPosX":"84","bgPosY":"14"}}' > "$SETTINGS_FILE"
    return 0
  fi
  
  # Миграция старого (плоского) формата в новый
  if grep -q '"desktop":' "$SETTINGS_FILE"; then
    :
  else
    OLD_OPACITY="$(sed -n 's/.*"panelOpacity":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    OLD_SIZE="$(sed -n 's/.*"bgSize":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    OLD_X="$(sed -n 's/.*"bgPosX":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    OLD_Y="$(sed -n 's/.*"bgPosY":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    
    [ -z "$OLD_OPACITY" ] && OLD_OPACITY="0.08"
    [ -z "$OLD_SIZE" ] && OLD_SIZE="148"
    [ -z "$OLD_X" ] && OLD_X="97"
    [ -z "$OLD_Y" ] && OLD_Y="40"
    
    printf '{"desktop":{"panelOpacity":"%s","bgSize":"%s","bgPosX":"%s","bgPosY":"%s"},"mobile":{"panelOpacity":"0.12","bgSize":"162","bgPosX":"84","bgPosY":"14"}}' "$OLD_OPACITY" "$OLD_SIZE" "$OLD_X" "$OLD_Y" > "$SETTINGS_FILE"
  fi
}

favorites_lines() {
  ensure_favorites_file

  RAW="$(tr -d '\r\n' < "$FAVORITES_FILE")"
  RAW="$(printf '%s' "$RAW" | sed 's/^[[:space:]]*\[//; s/\][[:space:]]*$//')"

  if [ -z "$RAW" ]; then
    return 0
  fi

  printf '%s' "$RAW" | sed 's/^"//; s/"$//; s/","/\n/g'
}

write_json_array() {
  first=1
  printf '['
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    esc="$(json_escape "$line")"
    if [ $first -eq 0 ]; then
      printf ','
    fi
    printf '"%s"' "$esc"
    first=0
  done
  printf ']'
}

favorites_payload() {
  ensure_favorites_file
  cat "$FAVORITES_FILE"
}

settings_payload() {
  ensure_settings_file
  cat "$SETTINGS_FILE"
}

favorites_add_item() {
  LOCATION="$1"
  ensure_favorites_file

  CURRENT_LINES="$(favorites_lines)"

  if [ -n "$CURRENT_LINES" ] && printf '%s\n' "$CURRENT_LINES" | grep -Fxq "$LOCATION"; then
    return 0
  fi

  TMP="/tmp/vpn-panel-favorites.$$"
  : > "$TMP"

  if [ -n "$CURRENT_LINES" ]; then
    printf '%s\n' "$CURRENT_LINES" > "$TMP"
  fi
  printf '%s\n' "$LOCATION" >> "$TMP"

  write_json_array < "$TMP" > "$FAVORITES_FILE"
  rm -f "$TMP"
}

favorites_remove_item() {
  LOCATION="$1"
  ensure_favorites_file

  CURRENT_LINES="$(favorites_lines)"
  TMP="/tmp/vpn-panel-favorites.$$"
  : > "$TMP"

  if [ -n "$CURRENT_LINES" ]; then
    while IFS= read -r line; do
      [ -z "$line" ] && continue
      [ "$line" = "$LOCATION" ] && continue
      printf '%s\n' "$line" >> "$TMP"
    done <<EOF_FAVS
$CURRENT_LINES
EOF_FAVS
  fi

  write_json_array < "$TMP" > "$FAVORITES_FILE"
  rm -f "$TMP"
}

status_payload() {
  OUT="$("$CLI" status 2>&1)"
  OUT="$(printf '%s\n' "$OUT" | strip_ansi)"

  if printf '%s\n' "$OUT" | grep -q '^VPN is disconnected'; then
    printf '{"connected":false,"location":null}'
    return 0
  fi

  LOC="$(printf '%s\n' "$OUT" | sed -n 's/^Connected to \(.*\) in .*$/\1/p' | sed -n '1p')"

  if [ -n "$LOC" ]; then
    LOC_ESC="$(json_escape "$LOC")"
    printf '{"connected":true,"location":"%s"}' "$LOC_ESC"
    return 0
  fi

  return 1
}

mode_payload() {
  OUT="$("$CLI" site-exclusions mode 2>&1)"
  OUT="$(printf '%s\n' "$OUT" | strip_ansi)"
  MODE="$(printf '%s\n' "$OUT" | sed -n 's/^Current exclusion mode is \(.*\)$/\1/p' | tr 'A-Z' 'a-z' | sed -n '1p')"

  if [ "$MODE" = "general" ] || [ "$MODE" = "selective" ]; then
    printf '{"value":"%s"}' "$MODE"
    return 0
  fi

  return 1
}

locations_payload() {
  "$CLI" list-locations 2>&1 | strip_ansi | awk '
    BEGIN {
      FS="[[:space:]][[:space:]]+"
      first=1
      printf "["
    }

    NR==1 { next }
    /^$/ { next }
    /^You can connect to a location/ { next }
    NF < 4 { next }

    {
      iso=$1
      country=$2
      city=$3
      ping=$4

      gsub(/^[[:space:]]+|[[:space:]]+$/, "", iso)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", country)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", city)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", ping)

      gsub(/\\/,"\\\\",iso)
      gsub(/"/,"\\\"",iso)

      gsub(/\\/,"\\\\",country)
      gsub(/"/,"\\\"",country)

      gsub(/\\/,"\\\\",city)
      gsub(/"/,"\\\"",city)

      if (!first) {
        printf ","
      }

      printf "{\"iso\":\"%s\",\"country\":\"%s\",\"city\":\"%s\",\"ping\":%s}", iso, country, city, ping
      first=0
    }

    END {
      print "]"
    }
  '
}

PARAMS="$(raw_params)"
ACTION="$(get_param action "$PARAMS")"

[ -x "$CLI" ] || error_json "unknown" "CLI_NOT_FOUND" "CLI not found" "$CLI not found or not executable"
ensure_favorites_file
ensure_settings_file

case "$ACTION" in
  status)
    STATUS_JSON="$(status_payload)" || error_json "status" "PARSE_ERROR" "Failed to parse status" "Unexpected output from adguardvpn-cli status"
    send_json "{\"ok\":true,\"action\":\"status\",\"message\":\"Status loaded\",\"data\":$STATUS_JSON}"
    ;;

  mode_get)
    MODE_JSON="$(mode_payload)" || error_json "mode_get" "PARSE_ERROR" "Failed to parse mode" "Unexpected output from adguardvpn-cli site-exclusions mode"
    send_json "{\"ok\":true,\"action\":\"mode_get\",\"message\":\"Mode loaded\",\"data\":$MODE_JSON}"
    ;;

  locations_get)
    LOCATIONS_JSON="$(locations_payload)" || error_json "locations_get" "PARSE_ERROR" "Failed to parse locations" "Unexpected output from adguardvpn-cli list-locations"
    send_json "{\"ok\":true,\"action\":\"locations_get\",\"message\":\"Locations loaded\",\"data\":{\"locations\":$LOCATIONS_JSON}}"
    ;;

  favorites_get)
    FAVORITES_JSON="$(favorites_payload)"
    send_json "{\"ok\":true,\"action\":\"favorites_get\",\"message\":\"Favorites loaded\",\"data\":{\"favorites\":$FAVORITES_JSON}}"
    ;;

  bootstrap)
    STATUS_JSON="$(status_payload)" || error_json "bootstrap" "PARSE_ERROR" "Failed to parse status" "Unexpected output from adguardvpn-cli status"
    MODE_JSON="$(mode_payload)" || error_json "bootstrap" "PARSE_ERROR" "Failed to parse mode" "Unexpected output from adguardvpn-cli site-exclusions mode"
    LOCATIONS_JSON="$(locations_payload)" || error_json "bootstrap" "PARSE_ERROR" "Failed to parse locations" "Unexpected output from adguardvpn-cli list-locations"
    FAVORITES_JSON="$(favorites_payload)"
    SETTINGS_JSON="$(settings_payload)"
    send_json "{\"ok\":true,\"action\":\"bootstrap\",\"message\":\"Data loaded\",\"data\":{\"status\":$STATUS_JSON,\"mode\":$MODE_JSON,\"locations\":$LOCATIONS_JSON,\"favorites\":$FAVORITES_JSON,\"settings\":$SETTINGS_JSON}}"
    ;;

  settings_save)
    require_post "settings_save"
    DEVICE="$(get_param device "$PARAMS")"
    OPACITY="$(get_param opacity "$PARAMS")"
    SIZE="$(get_param bgSize "$PARAMS")"
    X="$(get_param bgPosX "$PARAMS")"
    Y="$(get_param bgPosY "$PARAMS")"
    
    [ -z "$DEVICE" ] && DEVICE="desktop"
    [ -z "$OPACITY" ] && OPACITY="0.08"
    [ -z "$SIZE" ] && SIZE="148"
    [ -z "$X" ] && X="97"
    [ -z "$Y" ] && Y="40"
    
    # Железобетонное чтение файла (даже если он был поврежден)
    D_OP="$(sed -n 's/.*"desktop":{[^}]*"panelOpacity":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    D_SZ="$(sed -n 's/.*"desktop":{[^}]*"bgSize":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    D_X="$(sed -n 's/.*"desktop":{[^}]*"bgPosX":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    D_Y="$(sed -n 's/.*"desktop":{[^}]*"bgPosY":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"

    M_OP="$(sed -n 's/.*"mobile":{[^}]*"panelOpacity":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    M_SZ="$(sed -n 's/.*"mobile":{[^}]*"bgSize":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    M_X="$(sed -n 's/.*"mobile":{[^}]*"bgPosX":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"
    M_Y="$(sed -n 's/.*"mobile":{[^}]*"bgPosY":"\([^"]*\)".*/\1/p' "$SETTINGS_FILE")"

    # Защита: если файл был поврежден и данные не прочитались - берем дефолты
    [ -z "$D_OP" ] && D_OP="0.08"
    [ -z "$D_SZ" ] && D_SZ="148"
    [ -z "$D_X" ] && D_X="97"
    [ -z "$D_Y" ] && D_Y="40"
    [ -z "$M_OP" ] && M_OP="0.12"
    [ -z "$M_SZ" ] && M_SZ="162"
    [ -z "$M_X" ] && M_X="84"
    [ -z "$M_Y" ] && M_Y="14"

    # Перезаписываем только настройки нужного устройства
    if [ "$DEVICE" = "desktop" ]; then
      D_OP="$OPACITY"
      D_SZ="$SIZE"
      D_X="$X"
      D_Y="$Y"
    else
      M_OP="$OPACITY"
      M_SZ="$SIZE"
      M_X="$X"
      M_Y="$Y"
    fi

    # Пишем чистый JSON
    printf '{"desktop":{"panelOpacity":"%s","bgSize":"%s","bgPosX":"%s","bgPosY":"%s"},"mobile":{"panelOpacity":"%s","bgSize":"%s","bgPosX":"%s","bgPosY":"%s"}}' "$D_OP" "$D_SZ" "$D_X" "$D_Y" "$M_OP" "$M_SZ" "$M_X" "$M_Y" > "$SETTINGS_FILE"
    
    SETTINGS_JSON="$(settings_payload)"
    send_json "{\"ok\":true,\"action\":\"settings_save\",\"message\":\"Настройки сохранены\",\"data\":{\"settings\":$SETTINGS_JSON}}"
    ;;

  image_upload)
    require_post "image_upload"
    TYPE="$(get_param type "$PARAMS")"
    DATA="$(get_param data "$PARAMS")"
    
    [ -n "$DATA" ] || error_json "image_upload" "MISSING_DATA" "File data is required" "No data provided in request"
    
    if [ "$TYPE" = "favicon" ]; then
        TARGET="/opt/share/www/vpn-panel/favicon.ico"
    else
        TARGET="/opt/share/www/vpn-panel/assets/anime-poster.webp"
        mkdir -p /opt/share/www/vpn-panel/assets
    fi
    
    printf '%s' "$DATA" | sed 's/^data:image\/[^;]*;base64,//' | base64 -d > "$TARGET"
    
    send_json "{\"ok\":true,\"action\":\"image_upload\",\"message\":\"Файл успешно обновлен\"}"
    ;;

  favorites_add)
    require_post "favorites_add"
    LOCATION="$(get_param location "$PARAMS")"
    [ -n "$LOCATION" ] || error_json "favorites_add" "MISSING_LOCATION" "Location is required" "Pass location in POST body"

    favorites_add_item "$LOCATION"
    FAVORITES_JSON="$(favorites_payload)"
    send_json "{\"ok\":true,\"action\":\"favorites_add\",\"message\":\"Favorite added\",\"data\":{\"favorites\":$FAVORITES_JSON}}"
    ;;

  favorites_remove)
    require_post "favorites_remove"
    LOCATION="$(get_param location "$PARAMS")"
    [ -n "$LOCATION" ] || error_json "favorites_remove" "MISSING_LOCATION" "Location is required" "Pass location in POST body"

    favorites_remove_item "$LOCATION"
    FAVORITES_JSON="$(favorites_payload)"
    send_json "{\"ok\":true,\"action\":\"favorites_remove\",\"message\":\"Favorite removed\",\"data\":{\"favorites\":$FAVORITES_JSON}}"
    ;;

  connect_last)
    require_post "connect_last"
    OUT="$("$CLI" connect 2>&1)"
    RC=$?
    OUT="$(printf '%s\n' "$OUT" | strip_ansi)"
    [ $RC -eq 0 ] || error_json "connect_last" "CLI_ERROR" "Connect failed" "$OUT"

    STATUS_JSON="$(status_payload)" || error_json "connect_last" "PARSE_ERROR" "Failed to parse status" "Unexpected output after connect"
    send_json "{\"ok\":true,\"action\":\"connect_last\",\"message\":\"Connected\",\"data\":{\"status\":$STATUS_JSON}}"
    ;;

  connect_fastest)
    require_post "connect_fastest"
    OUT="$("$CLI" connect -f 2>&1)"
    RC=$?
    OUT="$(printf '%s\n' "$OUT" | strip_ansi)"
    [ $RC -eq 0 ] || error_json "connect_fastest" "CLI_ERROR" "Connect failed" "$OUT"

    STATUS_JSON="$(status_payload)" || error_json "connect_fastest" "PARSE_ERROR" "Failed to parse status" "Unexpected output after connect"
    send_json "{\"ok\":true,\"action\":\"connect_fastest\",\"message\":\"Connected to fastest location\",\"data\":{\"status\":$STATUS_JSON}}"
    ;;

  connect_location)
    require_post "connect_location"
    LOCATION="$(get_param location "$PARAMS")"
    [ -n "$LOCATION" ] || error_json "connect_location" "MISSING_LOCATION" "Location is required" "Pass location in POST body"

    OUT="$("$CLI" connect -l "$LOCATION" 2>&1)"
    RC=$?
    OUT="$(printf '%s\n' "$OUT" | strip_ansi)"

    if [ $RC -ne 0 ]; then
      case "$OUT" in
        *not\ found*|*No\ location*|*unknown\ location*)
          error_json "connect_location" "LOCATION_NOT_FOUND" "Location not found" "$OUT"
          ;;
        *)
          error_json "connect_location" "CLI_ERROR" "Connect failed" "$OUT"
          ;;
      esac
    fi

    STATUS_JSON="$(status_payload)" || error_json "connect_location" "PARSE_ERROR" "Failed to parse status" "Unexpected output after connect"
    send_json "{\"ok\":true,\"action\":\"connect_location\",\"message\":\"Connected\",\"data\":{\"status\":$STATUS_JSON}}"
    ;;

  disconnect)
    require_post "disconnect"
    OUT="$("$CLI" disconnect 2>&1)"
    RC=$?
    OUT="$(printf '%s\n' "$OUT" | strip_ansi)"
    [ $RC -eq 0 ] || error_json "disconnect" "CLI_ERROR" "Disconnect failed" "$OUT"

    STATUS_JSON="$(status_payload)" || error_json "disconnect" "PARSE_ERROR" "Failed to parse status" "Unexpected output after disconnect"
    send_json "{\"ok\":true,\"action\":\"disconnect\",\"message\":\"Disconnected\",\"data\":{\"status\":$STATUS_JSON}}"
    ;;

  mode_set)
    require_post "mode_set"
    MODE="$(get_param mode "$PARAMS")"

    case "$MODE" in
      general|selective) ;;
      "") error_json "mode_set" "INVALID_MODE" "Mode is required" "Use general or selective" ;;
      *)  error_json "mode_set" "INVALID_MODE" "Invalid mode" "Use general or selective" ;;
    esac

    OUT="$("$CLI" site-exclusions mode "$MODE" 2>&1)"
    RC=$?
    OUT="$(printf '%s\n' "$OUT" | strip_ansi)"
    [ $RC -eq 0 ] || error_json "mode_set" "CLI_ERROR" "Failed to change mode" "$OUT"

    MODE_JSON="$(mode_payload)" || error_json "mode_set" "PARSE_ERROR" "Failed to parse mode" "Unexpected output after mode change"
    send_json "{\"ok\":true,\"action\":\"mode_set\",\"message\":\"Mode changed\",\"data\":{\"mode\":$MODE_JSON}}"
    ;;

  "")
    error_json "unknown" "INVALID_ACTION" "Action is required" "Use a supported action"
    ;;

  *)
    error_json "$ACTION" "INVALID_ACTION" "Unknown action" "Supported actions: status, mode_get, locations_get, favorites_get, favorites_add, favorites_remove, bootstrap, connect_last, connect_fastest, connect_location, disconnect, mode_set, settings_save, image_upload"
    ;;
esac
