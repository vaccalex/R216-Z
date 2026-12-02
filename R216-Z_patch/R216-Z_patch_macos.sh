#!/bin/bash
# macOS port of R216-Z_patch.bat
# Requirements: adb (brew install --cask android-platform-tools), curl (preinstalled)
# Usage:  ./R216-Z_patch_macos.sh          install
#         ./R216-Z_patch_macos.sh remove   uninstall
#         ./R216-Z_patch_macos.sh adb      only enable ADB over USB (maintenance)
#         ./R216-Z_patch_macos.sh daily-reboot <0-23|off>   change only the daily reboot hour

set -u
cd "$(dirname "$0")" || exit 1

DEVICE=MF910_ZTED000000
MODEM=192.168.0.1
CMD_URL="http://$MODEM/goform/goform_set_cmd_process"
REFERER="http://$MODEM/home.htm"
COOKIES="$(mktemp -t r216z_cookies)"
trap 'rm -f "$COOKIES"' EXIT

if ! command -v adb >/dev/null 2>&1; then
  echo "adb not found. Install it with: brew install --cask android-platform-tools"
  exit 1
fi

adbs() { adb -s "$DEVICE" "$@"; }

ask() { # ask "question" -> 0 if yes
  local a
  read -r -p "$1 [y/n] " a
  [[ "$a" == [Yy]* ]]
}

cannot_connect() {
  echo
  echo "Error: Cannot connect to R216-Z! Please ensure you're connected to its WLAN!"
  exit 1
}

REBOOT=0

do_reboot_prompt() {
  echo
  echo "Done. Please reboot R216-Z."
  echo
  if ask "Do you want to reboot the R216-Z?"; then
    echo "Rebooting R216-Z..."
    adbs shell reboot
  fi
}

# --- Enable ADB via web interface (only if device not already visible) ---
adb start-server >/dev/null 2>&1
if ! adb devices -l | grep -q "$DEVICE"; then
  read -r -s -p "R216-Z admin password (default admin): " PW; echo
  PW="${PW:-admin}"
  PW_B64="$(printf '%s' "$PW" | base64)"

  echo "Verify login on R216-Z..."
  curl -sS -e "$REFERER" -d "goformId=LOGIN" --data-urlencode "password=$PW_B64" "$CMD_URL" || cannot_connect
  echo
  echo "Login on R216-Z..."
  curl -sS -c "$COOKIES" -e "$REFERER" -d "goformId=LOGIN_EXCLUSIVE" --data-urlencode "password=$PW_B64" "$CMD_URL" || cannot_connect
  echo
  echo "Enable ADB connection on R216-Z..."
  curl -sS -b "$COOKIES" -e "$REFERER" -d "goformId=USB_MODE_SWITCH" -d "usb_mode=6" "$CMD_URL" || cannot_connect
  echo
  echo "Wait for R216-Z (USB cable must be connected)..."
  adbs wait-for-device
  echo "Logoff admin on R216-Z..."
  curl -sS -e "$REFERER" -d "goformId=LOGOUT" "$CMD_URL"
  echo
fi

# Note: the .bat deletes a Windows default route via 192.168.0.1 here.
# On macOS this is normally not needed (check with: netstat -rn | grep default).

# --- Only enable ADB (e.g. for maintenance via USB, then you can leave the modem Wi-Fi) ---
if [ "${1:-}" = "adb" ]; then
  echo "ADB is active: you can now switch back to your usual Wi-Fi, the rest goes via USB."
  exit 0
fi

# --- Daily reboot hour only (keeps the rest of /etc/ppp_reconnect.conf, webhook included) ---
# ./R216-Z_patch_macos.sh daily-reboot 17   → reboot every day at 17:00 (device clock = local time)
# ./R216-Z_patch_macos.sh daily-reboot off  → disable the daily reboot
if [ "${1:-}" = "daily-reboot" ]; then
  H="${2:-}"
  if [ "$H" = "off" ]; then
    LINES='DAILY_REBOOT=0'
  elif [[ "$H" =~ ^([01]?[0-9]|2[0-3])$ ]]; then
    LINES="DAILY_REBOOT=1
DAILY_REBOOT_OFFSET=$((10#$H * 3600))"
  else
    echo "Usage: $0 daily-reboot <0-23|off>"; exit 1
  fi
  adbs shell 'test -f /etc/ppp_reconnect.conf && echo ok' | grep -q ok || { echo "/etc/ppp_reconnect.conf not found: deploy the patch first"; exit 1; }
  CONF="$(mktemp -t r216z_ppp)"
  adbs shell 'cat /etc/ppp_reconnect.conf' | tr -d '\r' | grep -v -E '^DAILY_REBOOT(_OFFSET)?=' > "$CONF"
  printf "%s\n" "$LINES" >> "$CONF"
  adbs push "$CONF" /etc/ppp_reconnect.conf
  rm -f "$CONF"
  echo "Now in /etc/ppp_reconnect.conf:"
  adbs shell 'grep "^DAILY_REBOOT" /etc/ppp_reconnect.conf' | tr -d '\r'
  echo "The new hour applies after the next reboot."
  do_reboot_prompt
  exit 0
fi

# --- Remove ---
if [ "${1:-}" = "remove" ]; then
  echo
  echo "Remove patch from R216-Z..."
  adbs shell 'pkill -f "sh /etc/ppp_reconnect.sh"'
  adbs shell 'if [ -f /usr/ui/startdui.sh ]; then rm /usr/ui/startdui.sh; fi'
  adbs shell 'if [ -d /usr/ui/ ]; then rmdir /usr/ui/; fi'
  for f in ppp_reconnect.sh ppp_reconnect.conf ppp_reconnect.lastreboot ppp_reconnect.dataalert ha_push.sh notify.sh sms_email_forward.sh sendmail.sh sendmail.conf cacert.pem apn_list_update.sh remote_update.sh; do
    adbs shell "if [ -f /etc/$f ]; then rm /etc/$f; fi"
  done
  adbs shell "rm -rf /etc/r216z_backup"
  adbs shell 'if [ -f /usr/zte_web/web/auto_apn/auto_apn_backup.db ]; then cp /usr/zte_web/web/auto_apn/auto_apn_backup.db /usr/zte_web/web/auto_apn/auto_apn.db; rm /usr/zte_web/web/auto_apn/auto_apn_backup.db; fi'
  adbs shell "sed -i 's/^#zte_topsw_temp_protect &/zte_topsw_temp_protect \\&/' /etc/rcS-other"
  do_reboot_prompt
  exit 0
fi

# --- Re-connect script ---
echo
if ask "Do you want to deploy the re-connect script?"; then
  echo
  echo "Push patch to R216-Z..."
  if adbs shell mkdir /usr/ui/ 2>&1 | grep -qi "File exists"; then
    echo
    echo "Patch is already installed or system files exist and might be overwritten."
    ask "Do you want to continue?" || exit 0
  fi
  adbs push startdui.sh /usr/ui/
  adbs push ppp_reconnect.sh /etc/
  adbs push sendmail.sh /etc/
  adbs push sms_email_forward.sh /etc/
  adbs push ha_push.sh /etc/
  adbs push notify.sh /etc/
  adbs push remote_update.sh /etc/
  REBOOT=1

  echo
  echo "--- Re-connect script options (written to /etc/ppp_reconnect.conf) ---"
  echo "SSH access to the device (user root):"
  echo "  off = blocked (default)   lan = only from Wi-Fi/LAN   all = any interface (original patch behaviour)"
  read -r -p "SSH mode [off/lan/all] (default off): " SSH_MODE
  case "$SSH_MODE" in lan|all) ;; *) SSH_MODE=off ;; esac

  DAILY_REBOOT=0
  ask "Reboot R216-Z daily at midnight to improve longterm stability?" && DAILY_REBOOT=1

  read -r -p "Email alert when monthly traffic exceeds N GB (0 = disabled, default 0): " DATA_ALERT_GB
  [[ "$DATA_ALERT_GB" =~ ^[0-9]+$ ]] || DATA_ALERT_GB=0

  SMS_CMD_PIN=""; SMS_CMD_NUMBERS=""
  echo
  echo "SMS commands let you send '<PIN> STATUS', '<PIN> REBOOT' or '<PIN> CONNECT' to the SIM."
  echo "STATUS replies by email (needs the SMS-to-email feature below)."
  if ask "Enable SMS commands?"; then
    while :; do
      read -r -s -p "PIN (at least 4 letters/digits, no spaces): " SMS_CMD_PIN; echo
      [[ "$SMS_CMD_PIN" =~ ^[A-Za-z0-9]{4,}$ ]] && break
      echo "Invalid PIN."
    done
    read -r -p "Allowed sender numbers, space separated, international format e.g. +39333... (empty = any): " SMS_CMD_NUMBERS
    SMS_CMD_NUMBERS="$(printf "%s" "$SMS_CMD_NUMBERS" | tr -cd "+0-9 ")"
  fi

  HA_HOST=""; HA_PORT=443; HA_WEBHOOK_ID=""; HA_TLS_OPTS=""; HA_PUSH_SEC=900
  echo
  echo "Home Assistant monitoring: the modem pushes its status every few minutes to a webhook"
  echo "of your Home Assistant (must be reachable from internet over HTTPS)."
  if ask "Enable Home Assistant monitoring?"; then
    read -r -p "Home Assistant URL (e.g. https://ha.example.com or https://ha.example.com:8123): " HA_URL
    HA_HOSTPORT="${HA_URL#https://}"; HA_HOSTPORT="${HA_HOSTPORT#http://}"; HA_HOSTPORT="${HA_HOSTPORT%%/*}"
    HA_HOST="${HA_HOSTPORT%%:*}"
    [[ "$HA_HOSTPORT" == *:* ]] && HA_PORT="${HA_HOSTPORT##*:}"
    read -r -p "Push interval in minutes (default 15): " HA_MIN
    [[ "$HA_MIN" =~ ^[0-9]+$ ]] && [ "$HA_MIN" -ge 1 ] && HA_PUSH_SEC=$((HA_MIN * 60))
    HA_WEBHOOK_ID="r216z_$(openssl rand -hex 16)"

    echo "Checking openssl on the device..."
    adbs shell 'openssl version' | tr -d '\r'
    OPTS_HELP="$(adbs shell 'openssl s_client -help 2>&1' | tr -d '\r')"
    for o in tls1_2 servername verify_return_error; do
      if echo "$OPTS_HELP" | grep -q -- "-$o"; then
        case $o in
          tls1_2) HA_TLS_OPTS="$HA_TLS_OPTS -tls1_2" ;;
          servername) HA_TLS_OPTS="$HA_TLS_OPTS -servername $HA_HOST" ;;
          verify_return_error) HA_TLS_OPTS="$HA_TLS_OPTS -verify_return_error" ;;
        esac
      else
        echo "WARNING: device openssl does not support -$o"
      fi
    done
    if [ ! -f cacert.pem ]; then
      echo "Downloading CA cert..."
      curl -sS -o cacert.pem https://curl.se/ca/cacert.pem
    fi
    adbs push cacert.pem /etc/

    HA_YAML="homeassistant/r216z_package.local.yaml"
    sed "s/__WEBHOOK_ID__/$HA_WEBHOOK_ID/" homeassistant/r216z_package.yaml > "$HA_YAML"
  fi

  CONF="$(mktemp -t r216z_ppp)"
  {
    echo "DAILY_REBOOT=$DAILY_REBOOT"
    echo "SSH_MODE=$SSH_MODE"
    echo "DATA_ALERT_GB=$DATA_ALERT_GB"
    echo "SMS_CMD_PIN='$SMS_CMD_PIN'"
    echo "SMS_CMD_NUMBERS='$SMS_CMD_NUMBERS'"
    echo "HA_HOST='$HA_HOST'"
    echo "HA_PORT='$HA_PORT'"
    echo "HA_WEBHOOK_ID='$HA_WEBHOOK_ID'"
    echo "HA_TLS_OPTS='$HA_TLS_OPTS'"
    echo "HA_PUSH_SEC=$HA_PUSH_SEC"
  } > "$CONF"
  echo "Creating /etc/ppp_reconnect.conf..."
  adbs push "$CONF" /etc/ppp_reconnect.conf
  rm -f "$CONF"

  if [ -n "$HA_WEBHOOK_ID" ]; then
    echo
    echo "Test push to Home Assistant (needs mobile internet on the modem)..."
    TEST="$(adbs shell 'sh /etc/ha_push.sh' | tr -d '\r')"
    echo "Response: ${TEST:-<none>}"
    echo "$TEST" | grep -q " 200" || echo "WARNING: test push failed. Check internet on the modem, the URL and TLS support."
    echo
    echo ">>> Home Assistant package written to: $(pwd)/$HA_YAML"
    echo ">>> Copy it to /config/packages/ on Home Assistant and restart it (see the header of the file)."
    echo ">>> The webhook id inside is a secret: whoever knows it can send fake data."
  fi
fi

# --- Root password ---
echo
echo "The root password of the device is the public default 'zte9x15'."
if ask "Do you want to change the root password?"; then
  while :; do
    read -r -s -p "New root password: " P1; echo
    read -r -s -p "Repeat: " P2; echo
    [ -n "$P1" ] && [ "$P1" = "$P2" ] && break
    echo "Empty or not matching, retry."
  done
  PWF="$(mktemp -t r216z_pw)"
  printf 'root:%s\n' "$P1" > "$PWF"
  adbs push "$PWF" /tmp/.r216z_pw >/dev/null
  printf '%s\n%s\n' "$P1" "$P1" > "$PWF"
  adbs push "$PWF" /tmp/.r216z_pw2 >/dev/null
  rm -f "$PWF"
  OUT=$(adbs shell 'if chpasswd -m < /tmp/.r216z_pw >/dev/null 2>&1 || chpasswd < /tmp/.r216z_pw >/dev/null 2>&1 || passwd root < /tmp/.r216z_pw2 >/dev/null 2>&1; then echo PW_OK; else echo PW_FAIL; fi; rm -f /tmp/.r216z_pw /tmp/.r216z_pw2')
  if echo "$OUT" | grep -q PW_OK; then
    echo "Root password changed."
  else
    echo "Could not change the root password automatically. Do it manually with: adb shell passwd"
  fi
fi

# --- APN list ---
echo
echo "Additional mobile network APN profiles can be added to enable auto-reconnect:"
echo "  it = Italy (TIM, Vodafone IT, WINDTRE, Very Mobile, Iliad)"
echo "  de = Germany (Telekom, Telefonica, o2, 1&1)"
read -r -p "Update apn_list database [it/de/no] (default no): " APN_SET
case "$APN_SET" in
  it) APN_ACTION=add_it ;;
  de) APN_ACTION=add ;;
  *)  APN_ACTION= ;;
esac
if [ -n "$APN_ACTION" ]; then
  adbs shell 'if ! [ -f /usr/zte_web/web/auto_apn/auto_apn_backup.db ]; then cp /usr/zte_web/web/auto_apn/auto_apn.db /usr/zte_web/web/auto_apn/auto_apn_backup.db; fi'
  echo
  adbs push apn_list_update.sh /etc/
  adbs shell sh /etc/apn_list_update.sh "$APN_ACTION"
  adbs shell sh /etc/apn_list_update.sh list
  REBOOT=1
fi

# --- SMS -> email forwarding ---
echo
echo "You can forward (and delete) incoming SMS to email."
echo "You need to configure the from-email, smtp details and to-email."
if ask "Do you want to deploy this feature?"; then
  read -r -p "Email subject prefix (default R216-Z): " SUBJECT_PREFIX
  SUBJECT_PREFIX="${SUBJECT_PREFIX:-R216-Z}"
  read -r -p "Enter from-email: " EMAIL_FROM
  DEF_SERVER="smtp.${EMAIL_FROM#*@}:587"
  read -r -p "Enter smtp-account (default $EMAIL_FROM): " SMTP_USER
  SMTP_USER="${SMTP_USER:-$EMAIL_FROM}"
  read -r -s -p "Enter smtp-password: " SMTP_PASS; echo
  read -r -p "Enter smtp server:port (default $DEF_SERVER): " SMTP_SERVER
  SMTP_SERVER="${SMTP_SERVER:-$DEF_SERVER}"
  read -r -p "Enter to-email (default $EMAIL_FROM): " EMAIL_TO
  EMAIL_TO="${EMAIL_TO:-$EMAIL_FROM}"

  if [ -n "$EMAIL_FROM" ]; then
    echo "Creating /etc/sendmail.conf..."
    CONF="$(mktemp -t r216z_sendmail)"
    {
      echo "SUBJECT_PREFIX=$SUBJECT_PREFIX"
      echo "SMTP_FROM=$EMAIL_FROM"
      echo "SMTP_USER=$SMTP_USER"
      echo "SMTP_PASS=$SMTP_PASS"
      echo "SMTP_SERVER=$SMTP_SERVER"
      echo "SMTP_TO=$EMAIL_TO"
    } > "$CONF"
    adbs push "$CONF" /etc/sendmail.conf
    rm -f "$CONF"
  fi
  if [ ! -f cacert.pem ]; then
    echo "Downloading CA cert..."
    curl -sS -o cacert.pem https://curl.se/ca/cacert.pem
  fi
  adbs push cacert.pem /etc/
  REBOOT=1
fi

# --- Battery watchdog ---
echo
echo "Disable R216-Z battery watchdog rebooting device after 30 Minutes on issues?"
if ask "Disable battery watchdog?"; then
  echo "Disabling process zte_topsw_temp_protect..."
  adbs shell "sed -i 's/^zte_topsw_temp_protect &/#zte_topsw_temp_protect \\&/' /etc/rcS-other"
  REBOOT=1
fi

if [ "$REBOOT" = 1 ]; then
  do_reboot_prompt
fi
echo
echo "Info: run '$0 remove' to remove the patch from R216-Z again."
echo "Log on the device: adb shell tail -f /var/log/ppp_reconnect.log"
