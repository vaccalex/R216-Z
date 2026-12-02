#!/bin/sh
# Remote update / remote command, without USB. Started by SMS commands (see sms_email_forward.sh):
#   "<PIN> UPDATE <hash>"  install a payload (new scripts), with automatic rollback
#   "<PIN> RUN <hash>"     run a one-off script and send its output as a notification (WhatsApp)
#   "<PIN> ROLLBACK"       restore the files saved by the last UPDATE and reboot
# <hash> = sha256 of the published file (at least the first 16 hex digits). The SMS (allowed number
# + PIN) authorizes, the hash guarantees the file is exactly the one published.
# UPDATE steps:
#   1. download https://$HA_HOST/local/r216z/update.sh over openssl s_client, check the hash
#   2. back up the patch files to $BACKUP_DIR, run the payload (a shell script, as root)
#   3. restart ppp_reconnect.sh and wait for a successful Home Assistant push (ha_push.sh writes
#      /var/run/ha_push.ok): none within UPDATE_ROLLBACK_SEC = restore the backup and reboot
# RUN: download /local/r216z/run.sh, check the hash, run it (max RUN_TIMEOUT_SEC), notify the output.
# Usage: remote_update.sh <hash> | remote_update.sh run <hash> | remote_update.sh rollback
# Files are published from the computer with publish_update.sh. Never put secrets in them:
# they are served by Home Assistant /local without authentication.

UPDATE_PATH=/local/r216z/update.sh
RUN_PATH=/local/r216z/run.sh
UPDATE_ROLLBACK_SEC=1800
RUN_TIMEOUT_SEC=300
RUN_OUTPUT_MAX=3000
BACKUP_DIR=/etc/r216z_backup
FILES="ppp_reconnect.sh ppp_reconnect.conf ha_push.sh notify.sh sms_email_forward.sh sendmail.sh remote_update.sh"
LAST_REBOOT_FILE=/etc/ppp_reconnect.lastreboot
LOG=/var/log/remote_update.log
LOCK=/var/run/remote_update.lock
OK_FILE=/var/run/ha_push.ok
WORK=/tmp/r216z_update
[ -f /etc/ppp_reconnect.conf ] && . /etc/ppp_reconnect.conf
HA_PORT=${HA_PORT:-443}

log() { echo "$(date '+%Y-%m-%d %H:%M:%S'): $1" | tee -a "$LOG"; }
notify() { [ -f /etc/notify.sh ] && sh /etc/notify.sh "$1" "$2" >/dev/null 2>&1; }
uptime_s() { cut -d. -f1 /proc/uptime; }
sha256() { openssl dgst -sha256 "$1" 2>/dev/null | sed 's/.*= *//'; }

fail() {
  log "$MODE failed: $1"
  notify "Modem: $MODE failed" "$1"
  rm -rf "$WORK" "$LOCK"
  exit 1
}

restart_reconnect() {
  pkill -f "sh /etc/ppp_reconnect.sh"
  sleep 2
  # own session: survives the end of whatever started this script
  setsid sh -c 'sh /etc/ppp_reconnect.sh </dev/null >/dev/null 2>&1 &' </dev/null >/dev/null 2>&1
}

restore_and_reboot() {
  log "Restoring backup from $BACKUP_DIR: $1"
  # copy + mv: a new inode, so running scripts (this one too) keep reading their old file
  for f in $FILES; do
    [ -f "$BACKUP_DIR/$f" ] && cp -f "$BACKUP_DIR/$f" "/etc/$f.tmp" && mv -f "/etc/$f.tmp" "/etc/$f"
  done
  echo "$(date '+%Y-%m-%d %H:%M:%S'): $1" > "$LAST_REBOOT_FILE"
  sync
  rm -f "$LOCK"
  reboot
  exit 0
}

# fetch URL_PATH: downloads to $WORK/script.sh and checks it against $WANT
fetch() {
  rm -rf "$WORK"; mkdir -p "$WORK"
  log "Downloading https://$HA_HOST$1 (expected sha256 $WANT...)"
  # HTTP/1.0: no chunked encoding; the query string avoids stale caches
  {
    printf 'GET %s?h=%s HTTP/1.0\r\n' "$1" "$WANT"
    printf 'Host: %s\r\n' "$HA_HOST"
    printf 'Connection: close\r\n\r\n'
  } | openssl s_client -quiet -connect "$HA_HOST:$HA_PORT" $HA_TLS_OPTS -CAfile /etc/cacert.pem > "$WORK/response" 2>/dev/null
  STATUS=$(head -n 1 "$WORK/response" | tr -d '\r')
  echo "$STATUS" | grep -q " 200" || fail "download: '$STATUS'"
  # body = everything after the first empty line
  awk 'b { print; next } /^\r?$/ { b = 1 }' "$WORK/response" > "$WORK/script.sh"
  GOT=$(sha256 "$WORK/script.sh")
  [ -n "$GOT" ] || fail "cannot compute sha256 (openssl dgst)"
  case "$GOT" in
    "$WANT"*) ;;
    *) fail "hash mismatch: expected $WANT..., got $GOT" ;;
  esac
  sh -n "$WORK/script.sh" || fail "script has syntax errors"
}

MODE=UPDATE
case "$1" in
  rollback)
    [ -d "$BACKUP_DIR" ] || { log "Rollback requested, but no backup in $BACKUP_DIR"; notify "Modem: rollback impossible" "No backup in $BACKUP_DIR"; exit 1; }
    restore_and_reboot "rollback requested by SMS"
    ;;
  run) MODE=RUN; shift ;;
esac

WANT=$(echo "$1" | tr 'A-F' 'a-f' | tr -cd '0-9a-f')
[ ${#WANT} -ge 16 ] || { log "$MODE: hash missing or too short: '$1'"; notify "Modem: $MODE refused" "The hash must have at least 16 hex digits"; exit 1; }
[ -n "$HA_HOST" ] || { log "HA_HOST not configured"; exit 1; }

# one operation at a time (a stale lock older than the rollback window is ignored)
if [ -f "$LOCK" ] && [ $(( $(uptime_s) - $(cat "$LOCK" 2>/dev/null || echo 0) )) -lt $((UPDATE_ROLLBACK_SEC + 300)) ]; then
  log "Another update/run is in progress, ignoring $MODE $WANT"
  notify "Modem: $MODE ignored" "Another update or command is still running"
  exit 1
fi
uptime_s > "$LOCK"

if [ "$MODE" = "RUN" ]; then
  fetch "$RUN_PATH"
  log "Running script $GOT"
  ( cd "$WORK" && sh ./script.sh ) > "$WORK/output" 2>&1 &
  PID=$!
  T0=$(uptime_s)
  while kill -0 $PID 2>/dev/null && [ $(( $(uptime_s) - T0 )) -lt $RUN_TIMEOUT_SEC ]; do sleep 2; done
  if kill -0 $PID 2>/dev/null; then
    kill $PID 2>/dev/null
    RC="timeout after ${RUN_TIMEOUT_SEC}s"
  else
    wait $PID; RC="exit $?"
  fi
  SIZE=$(wc -c < "$WORK/output" | tr -d ' ')
  OUT=$(tail -c "$RUN_OUTPUT_MAX" "$WORK/output")
  [ "$SIZE" -gt "$RUN_OUTPUT_MAX" ] && OUT="[...last $RUN_OUTPUT_MAX of $SIZE bytes]
$OUT"
  cat "$WORK/output" >> "$LOG"
  log "RUN $WANT: $RC"
  notify "Modem: RUN ${WANT} ($RC)" "$OUT"
  rm -rf "$WORK" "$LOCK"
  exit 0
fi

fetch "$UPDATE_PATH"
mkdir -p "$BACKUP_DIR"
for f in $FILES; do
  [ -f "/etc/$f" ] && cp -f "/etc/$f" "$BACKUP_DIR/$f"
done
sync
log "Backup done, running payload $GOT"
if ! ( cd "$WORK" && sh ./script.sh ) >> "$LOG" 2>&1; then
  restore_and_reboot "update ${WANT} failed while running, backup restored"
fi
sync

T0=$(uptime_s)
log "Payload done, restarting ppp_reconnect.sh and waiting for a Home Assistant push"
restart_reconnect
while [ $(( $(uptime_s) - T0 )) -lt $UPDATE_ROLLBACK_SEC ]; do
  sleep 30
  if [ "$(cat "$OK_FILE" 2>/dev/null || echo 0)" -gt "$T0" ] 2>/dev/null; then
    log "Update ${WANT} OK: Home Assistant push succeeded"
    notify "Modem: update OK" "Payload ${GOT} installed. Previous version kept in $BACKUP_DIR (SMS ROLLBACK to restore it)."
    rm -rf "$WORK" "$LOCK"
    exit 0
  fi
done
restore_and_reboot "update ${WANT}: no Home Assistant push within ${UPDATE_ROLLBACK_SEC}s, backup restored"
