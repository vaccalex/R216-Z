#!/bin/sh

convert_hex_latin1_to_utf8() {
  HEX=$1
  BIN=$(echo "$HEX" | sed 's/\(..\)/\\x\1/g')
  printf "%b" "$BIN" | tr -d '\000' | 
  sed \
  -e 's/'"$(printf "\xC0")"'/'"$(printf "\xC3\x80")"'/g' \
  -e 's/'"$(printf "\xC1")"'/'"$(printf "\xC3\x81")"'/g' \
  -e 's/'"$(printf "\xC2")"'/'"$(printf "\xC3\x82")"'/g' \
  -e 's/'"$(printf "\xC3")"'/'"$(printf "\xC3\x83")"'/g' \
  -e 's/'"$(printf "\xC4")"'/'"$(printf "\xC3\x84")"'/g' \
  -e 's/'"$(printf "\xC5")"'/'"$(printf "\xC3\x85")"'/g' \
  -e 's/'"$(printf "\xC6")"'/'"$(printf "\xC3\x86")"'/g' \
  -e 's/'"$(printf "\xC7")"'/'"$(printf "\xC3\x87")"'/g' \
  -e 's/'"$(printf "\xC8")"'/'"$(printf "\xC3\x88")"'/g' \
  -e 's/'"$(printf "\xC9")"'/'"$(printf "\xC3\x89")"'/g' \
  -e 's/'"$(printf "\xCA")"'/'"$(printf "\xC3\x8A")"'/g' \
  -e 's/'"$(printf "\xCB")"'/'"$(printf "\xC3\x8B")"'/g' \
  -e 's/'"$(printf "\xCC")"'/'"$(printf "\xC3\x8C")"'/g' \
  -e 's/'"$(printf "\xCD")"'/'"$(printf "\xC3\x8D")"'/g' \
  -e 's/'"$(printf "\xCE")"'/'"$(printf "\xC3\x8E")"'/g' \
  -e 's/'"$(printf "\xCF")"'/'"$(printf "\xC3\x8F")"'/g' \
  -e 's/'"$(printf "\xD0")"'/'"$(printf "\xC3\x90")"'/g' \
  -e 's/'"$(printf "\xD1")"'/'"$(printf "\xC3\x91")"'/g' \
  -e 's/'"$(printf "\xD2")"'/'"$(printf "\xC3\x92")"'/g' \
  -e 's/'"$(printf "\xD3")"'/'"$(printf "\xC3\x93")"'/g' \
  -e 's/'"$(printf "\xD4")"'/'"$(printf "\xC3\x94")"'/g' \
  -e 's/'"$(printf "\xD5")"'/'"$(printf "\xC3\x95")"'/g' \
  -e 's/'"$(printf "\xD6")"'/'"$(printf "\xC3\x96")"'/g' \
  -e 's/'"$(printf "\xD7")"'/'"$(printf "\xC3\x97")"'/g' \
  -e 's/'"$(printf "\xD8")"'/'"$(printf "\xC3\x98")"'/g' \
  -e 's/'"$(printf "\xD9")"'/'"$(printf "\xC3\x99")"'/g' \
  -e 's/'"$(printf "\xDA")"'/'"$(printf "\xC3\x9A")"'/g' \
  -e 's/'"$(printf "\xDB")"'/'"$(printf "\xC3\x9B")"'/g' \
  -e 's/'"$(printf "\xDC")"'/'"$(printf "\xC3\x9C")"'/g' \
  -e 's/'"$(printf "\xDD")"'/'"$(printf "\xC3\x9D")"'/g' \
  -e 's/'"$(printf "\xDE")"'/'"$(printf "\xC3\x9E")"'/g' \
  -e 's/'"$(printf "\xDF")"'/'"$(printf "\xC3\x9F")"'/g' \
  -e 's/'"$(printf "\xE0")"'/'"$(printf "\xC3\xA0")"'/g' \
  -e 's/'"$(printf "\xE1")"'/'"$(printf "\xC3\xA1")"'/g' \
  -e 's/'"$(printf "\xE2")"'/'"$(printf "\xC3\xA2")"'/g' \
  -e 's/'"$(printf "\xE3")"'/'"$(printf "\xC3\xA3")"'/g' \
  -e 's/'"$(printf "\xE4")"'/'"$(printf "\xC3\xA4")"'/g' \
  -e 's/'"$(printf "\xE5")"'/'"$(printf "\xC3\xA5")"'/g' \
  -e 's/'"$(printf "\xE6")"'/'"$(printf "\xC3\xA6")"'/g' \
  -e 's/'"$(printf "\xE7")"'/'"$(printf "\xC3\xA7")"'/g' \
  -e 's/'"$(printf "\xE8")"'/'"$(printf "\xC3\xA8")"'/g' \
  -e 's/'"$(printf "\xE9")"'/'"$(printf "\xC3\xA9")"'/g' \
  -e 's/'"$(printf "\xEA")"'/'"$(printf "\xC3\xAA")"'/g' \
  -e 's/'"$(printf "\xEB")"'/'"$(printf "\xC3\xAB")"'/g' \
  -e 's/'"$(printf "\xEC")"'/'"$(printf "\xC3\xAC")"'/g' \
  -e 's/'"$(printf "\xED")"'/'"$(printf "\xC3\xAD")"'/g' \
  -e 's/'"$(printf "\xEE")"'/'"$(printf "\xC3\xAE")"'/g' \
  -e 's/'"$(printf "\xEF")"'/'"$(printf "\xC3\xAF")"'/g' \
  -e 's/'"$(printf "\xF0")"'/'"$(printf "\xC3\xB0")"'/g' \
  -e 's/'"$(printf "\xF1")"'/'"$(printf "\xC3\xB1")"'/g' \
  -e 's/'"$(printf "\xF2")"'/'"$(printf "\xC3\xB2")"'/g' \
  -e 's/'"$(printf "\xF3")"'/'"$(printf "\xC3\xB3")"'/g' \
  -e 's/'"$(printf "\xF4")"'/'"$(printf "\xC3\xB4")"'/g' \
  -e 's/'"$(printf "\xF5")"'/'"$(printf "\xC3\xB5")"'/g' \
  -e 's/'"$(printf "\xF6")"'/'"$(printf "\xC3\xB6")"'/g' \
  -e 's/'"$(printf "\xF7")"'/'"$(printf "\xC3\xB7")"'/g' \
  -e 's/'"$(printf "\xF8")"'/'"$(printf "\xC3\xB8")"'/g' \
  -e 's/'"$(printf "\xF9")"'/'"$(printf "\xC3\xB9")"'/g' \
  -e 's/'"$(printf "\xFA")"'/'"$(printf "\xC3\xBA")"'/g' \
  -e 's/'"$(printf "\xFB")"'/'"$(printf "\xC3\xBB")"'/g' \
  -e 's/'"$(printf "\xFC")"'/'"$(printf "\xC3\xBC")"'/g' \
  -e 's/'"$(printf "\xFD")"'/'"$(printf "\xC3\xBD")"'/g' \
  -e 's/'"$(printf "\xFE")"'/'"$(printf "\xC3\xBE")"'/g' \
  -e 's/'"$(printf "\xFF")"'/'"$(printf "\xC3\xBF")"'/g'  
}

# Usage: sms_email_forward.sh [MAIL_OK]
#   MAIL_OK=1 (default): internet and a notification channel available, SMS are forwarded via notify.sh
#   (Home Assistant/WhatsApp or email)
#   MAIL_OK=0: only SMS commands not needing email (REBOOT, CONNECT) are processed
# SMS commands are enabled with SMS_CMD_PIN in /etc/ppp_reconnect.conf, format: "<PIN> <COMMAND>"
# Commands: STATUS (reply via notification), REBOOT, CONNECT, WIFI (Wi-Fi off/on),
# UPDATE <sha256> / RUN <sha256> (remote_update.sh), ROLLBACK. SMS_CMD_NUMBERS optionally restricts senders.
MAIL_OK=${1:-1}
# Backoff shared with ppp_reconnect.sh: after a failed email, don't try again until the stored time
MAIL_FAIL_FILE=/var/run/sendmail.failed
if [[ -f "$MAIL_FAIL_FILE" ]] && [[ $(date +%s) -lt $(cat "$MAIL_FAIL_FILE" 2>/dev/null || echo 0) ]]; then
  MAIL_OK=0
fi
SMS_CMD_PIN=
SMS_CMD_NUMBERS=
WIFI_IF=wlan0
WIFI_OFF_SEC=10
WIFI_BOUNCE_CMD=
LAST_REBOOT_FILE=/etc/ppp_reconnect.lastreboot
[[ -f /etc/ppp_reconnect.conf ]] && source /etc/ppp_reconnect.conf

HOST="127.0.0.1"
H_HOST="Host: $HOST"
H_REFERER="Referer: http://$HOST/home.htm"
H_CONTENTTYPE="Content-Type: application/x-www-form-urlencoded"

goform_set() {
  BODY="$1"
  echo -ne "POST /goform/goform_set_cmd_process HTTP/1.0\n$H_HOST\n$H_REFERER\n$H_CONTENTTYPE\nContent-Length: ${#BODY}\n\n${BODY}" | nc $HOST 80 | grep -o "{.*}"
}

goform_get() {
  echo -ne "GET /goform/goform_get_cmd_process?$1 HTTP/1.0\n$H_HOST\n$H_REFERER\n$H_CONTENTTYPE\n\n" | nc $HOST 80 | grep -o "{.*}"
}

# notify wrapper: on failure pause every notification (also ppp_reconnect.sh) for 15 minutes
notify() {
  sh /etc/notify.sh "$1" "$2" && return 0
  echo "Notification failed, pausing notifications for 15 minutes"
  echo $(($(date +%s) + 900)) > "$MAIL_FAIL_FILE"
  MAIL_OK=0
  return 1
}

delete_sms() {
  RESULT=$(goform_set "goformId=DELETE_SMS&msg_id=$1%3B")
  echo "$RESULT"
  echo "$RESULT" | grep -q success
}

device_status() {
  echo "Uptime: $(uptime)"
  goform_get "cmd=network_provider,network_type,ppp_status,signalbar,rssi,lte_rsrp,lte_snr,wan_ipaddr,monthly_rx_bytes,monthly_tx_bytes&multi_data=1" \
    | sed -e 's/[{}"]//g' -e 's/,/\n/g' -e 's/:/: /'
  if [[ -f /var/log/ppp_reconnect.log ]]; then
    echo
    echo "Last log lines:"
    tail -n 20 /var/log/ppp_reconnect.log
  fi
}

# Force Wi-Fi clients (the wallbox) to reconnect from scratch: deauthenticate every station via
# hostapd_cli (Wi-Fi stays up); without hostapd_cli, interface off for WIFI_OFF_SEC and on again.
# WIFI_BOUNCE_CMD in /etc/ppp_reconnect.conf overrides the method.
wifi_bounce() {
  if [[ -n "$WIFI_BOUNCE_CMD" ]]; then
    WIFI_METHOD="custom"
    sh -c "$WIFI_BOUNCE_CMD"
    return
  fi
  if command -v hostapd_cli >/dev/null 2>&1; then
    local mac n=0
    for mac in $(hostapd_cli -i "$WIFI_IF" all_sta 2>/dev/null | grep -E '^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$'); do
      hostapd_cli -i "$WIFI_IF" deauthenticate "$mac" >/dev/null 2>&1 && n=$((n + 1))
    done
    WIFI_METHOD="hostapd_cli, $n client(s) disconnected"
    return
  fi
  WIFI_METHOD="ifconfig $WIFI_IF"
  ifconfig "$WIFI_IF" down
  sleep "$WIFI_OFF_SEC"
  ifconfig "$WIFI_IF" up
}

# Returns 0 if the SMS was a valid command (handled or postponed), 1 if it is a normal SMS
handle_command() {
  ID="$1"; NUMBER="$2"; CONTENT="$3"
  [[ -n "$SMS_CMD_PIN" ]] || return 1
  case "$CONTENT" in
    "$SMS_CMD_PIN "*) ;;
    *) return 1 ;;
  esac
  if [[ -n "$SMS_CMD_NUMBERS" ]]; then
    case " $SMS_CMD_NUMBERS " in
      *" $NUMBER "*) ;;
      *) echo "Command from unauthorized number $NUMBER ignored"; return 1 ;;
    esac
  fi
  CMD=$(echo "${CONTENT#"$SMS_CMD_PIN "}" | tr 'a-z' 'A-Z' | tr -d ' \r\n')
  echo "SMS command '$CMD' from $NUMBER"
  case "$CMD" in
    REBOOT)
      # delete first: if deletion fails, don't reboot (would otherwise loop forever)
      if delete_sms "$ID"; then
        echo "$(date '+%Y-%m-%d %H:%M:%S'): SMS command REBOOT from $NUMBER" > "$LAST_REBOOT_FILE"
        sync
        reboot
        exit
      fi
      ;;
    CONNECT)
      goform_set "goformId=CONNECT_NETWORK"
      delete_sms "$ID"
      [[ "$MAIL_OK" = "1" ]] && notify "Command CONNECT executed" "Requested by $NUMBER"
      ;;
    UPDATE*)
      # "<PIN> UPDATE <sha256>": needs internet; runs detached (it restarts ppp_reconnect.sh)
      if [[ "$MAIL_OK" = "1" ]] && [[ -f /etc/remote_update.sh ]] && delete_sms "$ID"; then
        ( sh /etc/remote_update.sh "${CMD#UPDATE}" </dev/null >/dev/null 2>&1 & )
      fi
      ;;
    RUN*)
      # "<PIN> RUN <sha256>": one-off script, output sent as a notification; needs internet
      if [[ "$MAIL_OK" = "1" ]] && [[ -f /etc/remote_update.sh ]] && delete_sms "$ID"; then
        ( sh /etc/remote_update.sh run "${CMD#RUN}" </dev/null >/dev/null 2>&1 & )
      fi
      ;;
    ROLLBACK)
      # restore the files saved by the last UPDATE and reboot
      if [[ -f /etc/remote_update.sh ]] && delete_sms "$ID"; then
        ( sh /etc/remote_update.sh rollback </dev/null >/dev/null 2>&1 & )
      fi
      ;;
    WIFI)
      # Wi-Fi off/on: clients (the wallbox) have to reconnect from scratch
      delete_sms "$ID"
      wifi_bounce
      [[ "$MAIL_OK" = "1" ]] && notify "Command WIFI executed" "Requested by $NUMBER, method: $WIFI_METHOD"
      ;;
    STATUS)
      # needs email for the reply: keep the SMS until mail is possible
      if [[ "$MAIL_OK" = "1" ]]; then
        notify "Status (requested by $NUMBER)" "$(device_status)" && delete_sms "$ID"
      fi
      ;;
    *)
      if [[ "$MAIL_OK" = "1" ]]; then
        notify "Unknown SMS command '$CMD' from $NUMBER" "Valid commands: STATUS, REBOOT, CONNECT, WIFI, UPDATE <sha256>, RUN <sha256>, ROLLBACK" && delete_sms "$ID"
      fi
      ;;
  esac
  return 0
}

JSON=$(wget -q --header "Referer: http://$HOST" -O - "http://$HOST/goform/goform_get_cmd_process?cmd=sms_page_data&page=0&data_per_page=999&mem_store=1&tags=12&order_by=order+by+id+desc")

# 1. Extract just the array of messages (remove the prefix up to "messages" and the trailing parts)
MESSAGES=$(echo "$JSON" | sed 's/.*"messages":\[//' | sed 's/\]\}.*//')

# 2. Split the messages into separate lines by replacing "},{" with "}\n{"
#    Each line now contains one message object, something like:
#    {"id":"3","number":"congstar","content":"...","tag":"0","date":"...","draft_group_id":""}
echo "$MESSAGES" | sed 's/},{/}\n{/g' | while IFS= read -r line; do
    # 3. Extract each field with separate sed commands:
    ID=$(echo "$line" | sed 's/.*"id":"\([^"]*\)".*/\1/')
    NUMBER=$(echo "$line" | sed 's/.*"number":"\([^"]*\)".*/\1/')
    CONTENT="$(convert_hex_latin1_to_utf8 "$(echo "$line" | sed 's/.*"content":"\([^"]*\)".*/\1/')")"
    TAG=$(echo "$line" | sed 's/.*"tag":"\([^"]*\)".*/\1/')
    DATE=$(echo "$line" | sed 's/.*"date":"\([^"]*\)".*/\1/')
    DRAFT_GROUP_ID=$(echo "$line" | sed 's/.*"draft_group_id":"\([^"]*\)".*/\1/')

    if ! [[ -z "$ID" ]]; then
      if handle_command "$ID" "$NUMBER" "$CONTENT"; then
        continue
      fi
      # normal SMS: forward only if email is possible
      [[ "$MAIL_OK" = "1" ]] || continue
      echo "Message ID: $ID"
      echo "Number: $NUMBER"
      echo "Content: $CONTENT"
      echo "Tag: $TAG"
      echo "Date: $DATE"
      echo "Draft Group ID: $DRAFT_GROUP_ID"
      echo "Sending email..."
      if notify "SMS received from $NUMBER" "$CONTENT"; then
        echo "Notification sent, deleting SMS now..."
        delete_sms "$ID"
      fi
      echo "-------------------------"
    fi
done
