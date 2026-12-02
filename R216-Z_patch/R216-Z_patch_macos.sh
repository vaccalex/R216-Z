#!/bin/bash
# macOS port of R216-Z_patch.bat (same steps and questions)
# Requirements: adb (brew install --cask android-platform-tools), curl (preinstalled)
# Usage:  ./R216-Z_patch_macos.sh          install
#         ./R216-Z_patch_macos.sh remove   uninstall
#         ./R216-Z_patch_macos.sh adb      only enable ADB (maintenance)

set -u
cd "$(dirname "$0")" || exit 1

DEVICE=MF910_ZTED000000
MODEM=192.168.0.1
CMD_URL="http://$MODEM/goform/goform_set_cmd_process"
REFERER="http://$MODEM/home.htm"
COOKIES="$(mktemp -t r216z_cookies)"
trap 'rm -f "$COOKIES"' EXIT

# the adb/curl binaries bundled in this repository are for Windows and Linux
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
  echo "Error: Cannot connect to R216-Z! Please ensure you're connected to its WLAN (or via USB)!"
  exit 1
}

do_reboot_prompt() {
  echo
  echo "Done. Please reboot R216-Z."
  echo
  if ask "Do you want to reboot the R216-Z?"; then
    echo "Rebooting R216-Z..."
    adbs shell reboot
  fi
}

# --- Enable ADB via the web interface (only if the device is not already visible) ---
# macOS also reaches 192.168.0.1 through the USB network interface of the modem, so joining
# its WLAN is usually not needed when the USB cable is connected.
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
# The .bat deletes a Windows default route via 192.168.0.1 here; on macOS this is normally not
# needed (check with: netstat -rn | grep default).

# --- Only enable ADB (e.g. for maintenance; the USB mode resets at every reboot) ---
if [ "${1:-}" = "adb" ]; then
  echo "ADB is active."
  exit 0
fi

# --- Remove ---
if [ "${1:-}" = "remove" ]; then
  echo
  echo "Remove patch from R216-Z..."
  adbs shell 'pkill -f "sh /etc/ppp_reconnect.sh"'
  adbs shell 'if [ -f /usr/ui/startdui.sh ]; then rm /usr/ui/startdui.sh; fi'
  adbs shell 'if [ -d /usr/ui/ ]; then rmdir /usr/ui/; fi'
  for f in ppp_reconnect.sh ppp_reconnect.conf sms_email_forward.sh sendmail.sh sendmail.conf cacert.pem apn_list_update.sh; do
    adbs shell "if [ -f /etc/$f ]; then rm /etc/$f; fi"
  done
  adbs shell 'if [ -f /usr/zte_web/web/auto_apn/auto_apn_backup.db ]; then cp /usr/zte_web/web/auto_apn/auto_apn_backup.db /usr/zte_web/web/auto_apn/auto_apn.db; rm /usr/zte_web/web/auto_apn/auto_apn_backup.db; fi'
  adbs shell "sed -i 's/^#zte_topsw_temp_protect &/zte_topsw_temp_protect \\&/' /etc/rcS-other"
  do_reboot_prompt
  exit 0
fi

REBOOT=0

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
  REBOOT=1
fi

# --- APN list ---
echo
echo "Additional mobile networks, like Telekom, Telefonica, o2 and 1&1"
echo "can be added to enable auto-reconnect."
if ask "Do you want to update the apn_list database?"; then
  # create a backup of the database
  adbs shell 'if ! [ -f /usr/zte_web/web/auto_apn/auto_apn_backup.db ]; then cp /usr/zte_web/web/auto_apn/auto_apn.db /usr/zte_web/web/auto_apn/auto_apn_backup.db; fi'
  echo
  adbs push apn_list_update.sh /etc/
  adbs shell sh /etc/apn_list_update.sh add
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
    # written locally and pushed: the password never appears in an adb command line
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

# --- Daily reboot ---
echo
echo "Reboot R216-Z daily at midnight to improve longterm stability?"
if ask "Enable daily reboot?"; then
  echo "Creating /etc/ppp_reconnect.conf..."
  adbs shell "echo DAILY_REBOOT=1>/etc/ppp_reconnect.conf"
  REBOOT=1
fi

if [ "$REBOOT" = 1 ]; then
  do_reboot_prompt
fi
echo
echo "Info: run '$0 remove' to remove the patch from R216-Z again."
