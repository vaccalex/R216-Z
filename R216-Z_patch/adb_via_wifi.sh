#!/bin/bash
# Enable ADB on the R216-Z without manual Wi-Fi switching:
# joins the modem Wi-Fi, runs "R216-Z_patch_macos.sh adb", then returns to the home Wi-Fi
# (also on errors or Ctrl-C). The modem must be connected via USB, the VPN must be off.
# Usage: ./adb_via_wifi.sh [modem SSID] [home SSID]   (defaults: MODEM_SSID / HOME_SSID in local.env)
set -u
cd "$(dirname "$0")" || exit 1
[ -f local.env ] && . ./local.env

MODEM_SSID="${1:-${MODEM_SSID:-}}"
HOME_SSID="${2:-${HOME_SSID:-}}"
[ -n "$MODEM_SSID" ] && [ -n "$HOME_SSID" ] || { echo "Usage: $0 <modem SSID> <home SSID> (or set them in local.env)"; exit 1; }
IF=$(networksetup -listallhardwareports | awk '/Wi-Fi/ { getline; print $2 }')
DEVICE=MF910_ZTED000000

join() { # join SSID (uses the password saved in the keychain, asks for it otherwise)
  networksetup -setairportnetwork "$IF" "$1" >/dev/null 2>&1 && return 0
  local pw
  read -r -s -p "Password for Wi-Fi \"$1\": " pw; echo
  networksetup -setairportnetwork "$IF" "$1" "$pw"
}

back_home() {
  echo
  echo "Back to Wi-Fi \"$HOME_SSID\"..."
  join "$HOME_SSID" || { networksetup -setairportpower "$IF" off; sleep 2; networksetup -setairportpower "$IF" on; }
}

if adb devices -l | grep -q "$DEVICE"; then
  echo "ADB is already active, nothing to do."; exit 0
fi
if ifconfig 2>/dev/null | grep -q '^utun.*flags=.*UP' && route -n get 192.168.0.1 2>/dev/null | grep -q 'interface: utun'; then
  echo "The VPN captures 192.168.0.1: turn it off and retry."; exit 1
fi

trap back_home EXIT
echo "Joining modem Wi-Fi \"$MODEM_SSID\" on $IF..."
join "$MODEM_SSID" || { echo "Cannot join \"$MODEM_SSID\""; exit 1; }

echo "Waiting for 192.168.0.1..."
for i in $(seq 1 30); do
  curl -s -m 2 -o /dev/null http://192.168.0.1/ && break
  sleep 1
done

./R216-Z_patch_macos.sh adb
echo
adb devices -l | grep -q "$DEVICE" && echo "OK: ADB active." || echo "ADB NOT active."
