#!/bin/bash
# Publish a remote update (or a one-off command) for the R216-Z and print the SMS that starts it
# (see remote_update.sh).
# Usage: ./publish_update.sh [-x extra.sh] [file ...]    update: installed with automatic rollback
#   file ...     scripts copied to /etc/ on the modem (e.g. ha_push.sh sms_email_forward.sh)
#   -x extra.sh  shell snippet run on the modem after copying (e.g. a sed on /etc/ppp_reconnect.conf)
#        ./publish_update.sh -r script.sh                 one-off: run as root, output via WhatsApp
# The payload is served by Home Assistant /local WITHOUT authentication: never include secrets
# (ppp_reconnect.conf contains the SMS PIN and the webhook id).
# Settings: HA_SSH (ssh alias of the HA server), HA_CONTAINER, HA_URL (public base URL), from the
# environment or from local.env (not in git, see local.env.example)
set -euo pipefail
cd "$(dirname "$0")"
[ -f local.env ] && . ./local.env

HA_SSH="${HA_SSH:-}"
HA_CONTAINER="${HA_CONTAINER:-homeassistant}"
HA_URL="${HA_URL:-}"
[ -n "$HA_SSH" ] && [ -n "$HA_URL" ] || { echo "Set HA_SSH and HA_URL (local.env, see local.env.example)" >&2; exit 1; }
REMOTE_DIR=/config/www/r216z
EXTRA=
RUN=

while getopts "x:r:" o; do
  case $o in
    x) EXTRA="$OPTARG" ;;
    r) RUN="$OPTARG" ;;
    *) sed -n '2,8p' "$0"; exit 1 ;;
  esac
done
shift $((OPTIND - 1))
[ $# -gt 0 ] || [ -n "$EXTRA" ] || [ -n "$RUN" ] || { sed -n '2,10p' "$0"; exit 1; }

PAYLOAD=$(mktemp)
trap 'rm -f "$PAYLOAD"' EXIT
if [ -n "$RUN" ]; then
  [ $# -eq 0 ] && [ -z "$EXTRA" ] || { echo "-r cannot be combined with files or -x" >&2; exit 1; }
  [ -f "$RUN" ] || { echo "Missing file $RUN" >&2; exit 1; }
  cp "$RUN" "$PAYLOAD"
  [ -z "$(tail -c 1 "$PAYLOAD")" ] || echo >> "$PAYLOAD"
  NAME=run.sh; SMS=RUN
else
NAME=update.sh; SMS=UPDATE
{
  echo '#!/bin/sh'
  echo "# R216-Z remote update payload, $(date '+%Y-%m-%d %H:%M')"
  echo 'set -e'
  for f in "$@"; do
    [ -f "$f" ] || { echo "Missing file $f" >&2; exit 1; }
    case "$(basename "$f")" in
      *.conf|sendmail.conf) echo "Refusing $f: configuration files contain secrets" >&2; exit 1 ;;
    esac
    grep -q '^__R216Z_EOF__$' "$f" && { echo "$f contains the heredoc delimiter" >&2; exit 1; }
    b=$(basename "$f")
    echo "cat > /etc/$b.new <<'__R216Z_EOF__'"
    cat "$f"
    [ -z "$(tail -c 1 "$f")" ] || echo
    echo "__R216Z_EOF__"
    # shell scripts must at least parse before they replace the running version
    case "$b" in *.sh) echo "sh -n /etc/$b.new" ;; esac
  done
  # all files written and checked: replace them (mv = new inode, running scripts are not disturbed)
  for f in "$@"; do
    b=$(basename "$f")
    echo "mv -f /etc/$b.new /etc/$b"
  done
  if [ -n "$EXTRA" ]; then
    echo "# --- extra: $EXTRA"
    cat "$EXTRA"
  fi
  echo 'sync'
  echo 'echo "payload applied"'
} > "$PAYLOAD"
fi

sh -n "$PAYLOAD"
HASH=$(shasum -a 256 "$PAYLOAD" | cut -d' ' -f1)

echo "Uploading payload ($(wc -c < "$PAYLOAD" | tr -d ' ') bytes, sha256 $HASH)..."
ssh "$HA_SSH" "docker exec -i $HA_CONTAINER sh -c 'mkdir -p $REMOTE_DIR && cat > $REMOTE_DIR/$NAME.tmp && mv -f $REMOTE_DIR/$NAME.tmp $REMOTE_DIR/$NAME'" < "$PAYLOAD"

echo "Checking the public URL..."
GOT=$(curl -fsS "$HA_URL/local/r216z/$NAME?h=$HASH" | shasum -a 256 | cut -d' ' -f1)
if [ "$GOT" != "$HASH" ]; then
  echo "ERROR: the URL serves a different file (sha256 $GOT): cache or proxy in the way?"
  exit 1
fi

echo
echo "OK. Send this SMS to the modem from an allowed number (replace PIN):"
echo
echo "  PIN $SMS ${HASH:0:16}"
echo
if [ "$SMS" = RUN ]; then
  echo "The output arrives as a notification (WhatsApp) when the script ends (max 5 minutes)."
else
  echo "Result arrives as a notification (WhatsApp) within ~2 minutes, or after the rollback window"
  echo "(30 min) if the new version cannot push to Home Assistant. Manual restore: \"PIN ROLLBACK\"."
fi
