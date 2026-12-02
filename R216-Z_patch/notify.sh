#!/bin/sh
# Send a notification: notify.sh SUBJECT BODY
# Uses Home Assistant (ha_push.sh event → e.g. WhatsApp) when HA_WEBHOOK_ID is configured
# and NOTIFY_VIA is not "email"; otherwise email via sendmail.sh when /etc/sendmail.conf exists.
# Hard safety net: at most NOTIFY_MAX_PER_HOUR attempts per clock hour, whatever the callers do,
# so a failing channel can never turn into a data-burning retry loop.
# Exit 0 = delivered, 1 = failed or rate limited, 2 = no channel configured.
NOTIFY_MAX_PER_HOUR=12
[ -f /etc/ppp_reconnect.conf ] && . /etc/ppp_reconnect.conf

RATE_FILE=/var/run/notify.rate
HOUR=$(date +%Y%m%d%H)
COUNT=0
if [ -f "$RATE_FILE" ]; then
  read -r H C < "$RATE_FILE"
  [ "$H" = "$HOUR" ] && COUNT=${C:-0}
fi
if [ "$COUNT" -ge "$NOTIFY_MAX_PER_HOUR" ]; then
  echo "notify: rate limit reached ($COUNT attempts this hour), not sending"
  exit 1
fi
echo "$HOUR $((COUNT + 1))" > "$RATE_FILE"

if [ -n "$HA_WEBHOOK_ID" ] && [ "${NOTIFY_VIA:-ha}" != "email" ] && [ -f /etc/ha_push.sh ]; then
  sh /etc/ha_push.sh event "$1" "$2" >/dev/null
  exit $?
fi
if [ -f /etc/sendmail.conf ]; then
  sh /etc/sendmail.sh "$1" "$2"
  exit $?
fi
exit 2
