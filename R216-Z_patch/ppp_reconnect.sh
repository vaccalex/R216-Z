#!/bin/sh
### BEGIN INIT INFO
# Provides:          ppp_reconnect
# Required-Start:    $remote_fs $all
# Required-Stop: 
# Default-Start:     2 3 4 5
# Default-Stop:
# Short-Description: Connects network at boot for providers other than Vodafone
# Description:       Check connection and connects or reboots device. Uses busybox nc.
### END INIT INFO

# can fix not also never connecting by switching cellular mode
# get current mode: GET http://192.168.0.1/goform/goform_get_cmd_process?cmd=net_select&multi_data=1 RESPONSE {"net_select":"NETWORK_auto"} or Only_LTE, Only_WCDMA, Only_GSM
# set cellular mode to 3g: POST http://192.168.0.1/goform/goform_set_cmd_process goformId=SET_BEARER_PREFERENCE&BearerPreference=Only_WCDMA RESPONSE {"result":"success"}
# set cellular mode to auto (default): POST http://192.168.0.1/goform/goform_set_cmd_process goformId=SET_BEARER_PREFERENCE&BearerPreference=NETWORK_auto RESPONSE {"result":"success"}

# can fix internet, when celular connected, but no data received from ISP
# get dial type mode: GET http://192.168.0.1/goform/goform_get_cmd_process?cmd=pdp_type RESPONSE {"pdp_type":"IP"} or IPv4v6, 
# set IPV4/IPV6: POST http://192.168.0.1/goform/goform_set_cmd_process goformId=SET_DIAL_IP_TYPE&ip_type=IP RESPONSE goformId=SET_DIAL_IP_TYPE&ip_type=IPv4v6

# what is that? sh -c qmi_simple_ril_test modem_port=rmnet0 input=/usr/bin/commandpipe output=/usr/bin/outputpipe data=/usr/bin/datapipe

# Author: 2020-05-02 cosote@gmail.com
# Update: 2024-12-06 Added smart reboot on internet loss

# Primary check, if internet is accessible
MYIP_SITE=http://icanhazip.com
# Alternative check, if internet is accessible
ALT_SITE=http://www.google.com
# Sleep inside loop
LOOP_SLEEP_SEC=5
# Additional check, that mobile connection is established
CONNECT_CHECK_SEC=120 # 2 Minutes
# Additional check, that internet is accessible
INTERNET_CHECK_SEC=300 # 5 Minutes
INTERNET_LONG_CHECK_SEC=1200 # 20 Minutes
INTERNET_ERROR_REBOOT_AT=3 # Reboot at 3 internet errors
# When device rebooted and cannot connect to internet, it will automatically reboot at
# $INTERNET_CHECK_SEC + $INTERNET_LONG_CHECK_SEC * ($INTERNET_ERROR_REBOOT_AT - 1), so approx. 45 Minutes
# When a internet connection had been established and stopped, it will reboot within 15 Minutes
HAD_ONCE_INTERNET=-1 # -1 for unknown, 0 for never had internet, 1 for internet access existed
HAS_INTERNET=0
CONNECTED=0
WAS_CONNECTED=0
# SMS check
SMS_CHECK_SEC=15
# Email retry backoff: after a failed send wait MAIL_RETRY_MIN_SEC, doubling up to MAIL_RETRY_MAX_SEC
# (the original code retried every loop = every 5 s, burning mobile data when SMTP fails)
MAIL_RETRY_MIN_SEC=300
MAIL_RETRY_MAX_SEC=3600
MAIL_RETRY_SEC=0
MAIL_NEXT_TRY=0
MAIL_FAIL_FILE=/var/run/sendmail.failed
MAIL_QUEUE_MAX=20

NOW=$(date +%s)

LAST_CYCLE=0
LAST_CONNECT_CHECK=0
NOT_CONNECTED_ADJUST_TIME=0
LAST_INTERNET_CHECK=$NOW
LAST_SMS_CHECK=$NOW
LAST_IP_ADDRESS=
INTERNET_ERROR=0
RESUME_CHECK_SEC=$(($LOOP_SLEEP_SEC + 60))
SEND_UPDATES=
IPTABLES=0 # Enable local SSH at 3rd cycle, set to 3 to disable SSH enablement

HOST="127.0.0.1"
H_HOST="Host: $HOST"
H_REFERER="Referer: http://$HOST/home.htm"
H_CONTENTTYPE="Content-Type: application/x-www-form-urlencoded"

DAILY_REBOOT=0 # If 1, enable daily reboot
DAILY_REBOOT_OFFSET=0 # Offset in Seconds for daily reboot, e.g. 3600 would reboot at 1:00am
DAILY_REBOOT_AT=0 # EPOCH when to reboot
LAUNCH_TIME=0 # Launch time of this script

# Options below can be overridden in /etc/ppp_reconnect.conf
# SSH access: off (firmware default, port 22 blocked), lan (only from LAN_SUBNET), all (original behaviour)
SSH_MODE=off
LAN_SUBNET=192.168.0.0/24
# Fallback connectivity check, used when both HTTP checks fail
PING_HOSTS="1.1.1.1 8.8.8.8"
# Log file (RAM), rotated at LOG_MAX_BYTES
LOG_FILE=/var/log/ppp_reconnect.log
LOG_MAX_BYTES=65536
# Email alert once per month when monthly traffic exceeds this many GB (0 = disabled)
DATA_ALERT_GB=0
DATA_ALERT_STATE=/etc/ppp_reconnect.dataalert
# Reboot reason persisted across reboot, reported by email after restart
LAST_REBOOT_FILE=/etc/ppp_reconnect.lastreboot
# SMS commands ("<PIN> STATUS|REBOOT|CONNECT"), disabled when empty
SMS_CMD_PIN=
SMS_CMD_NUMBERS=
# LAN clients: answer packets of dead connections (forgotten after a mobile reconnect) with a TCP
# reset instead of dropping them, so devices (the wallbox) reconnect at once instead of waiting
# for their own long timeouts. 0 = firmware behaviour
LAN_RST_INVALID=1
# Reload the DNS cache (dnsmasq) when internet comes back: no failed lookups cached during the outage
DNS_FLUSH_ON_RECONNECT=1
# DNS server for LAN clients: their queries to the modem are redirected here (empty = firmware DNS).
# The firmware turns "no such name" answers into fake private addresses (192.168.50.x), and the
# operator DNS answered "no such name" for a geo-routed IoT cloud host (m3eu.lifeaiot.com): the
# wallbox then kept connecting to 192.168.50.2 for hours instead of falling back.
LAN_DNS_SERVER=1.1.1.1
# Home Assistant webhook push (see ha_push.sh), disabled when HA_WEBHOOK_ID is empty
HA_HOST=
HA_WEBHOOK_ID=
HA_PUSH_SEC=900
LAST_HA_PUSH=0
HA_PID=
LAST_REBOOT_REASON=

ts() {
  date '+%Y-%m-%d %H:%M:%S'
}

log() {
  echo "$1"
  if [[ -n "$LOG_FILE" ]]; then
    echo "$1" >> "$LOG_FILE"
    if [[ $(wc -c < "$LOG_FILE") -gt $LOG_MAX_BYTES ]]; then
      mv -f "$LOG_FILE" "$LOG_FILE.1"
    fi
  fi
}

goform_get() {
  echo -ne "GET /goform/goform_get_cmd_process?$1 HTTP/1.0\n$H_HOST\n$H_REFERER\n$H_CONTENTTYPE\n\n" | nc $HOST 80 | grep -o "{.*}"
}

json_val() {
  echo "$1" | sed -n "s/.*\"$2\":\"\([^\"]*\)\".*/\1/p"
}

# Bytes (as string, may exceed 32 bit) to whole GB (10^9)
bytes_to_gb() {
  if [[ ${#1} -gt 9 ]]; then echo "${1%?????????}"; else echo 0; fi
}

do_reboot() {
  log "$(ts): Rebooting system: $1"
  echo "$(ts): $1" > "$LAST_REBOOT_FILE"
  sync
  reboot
  exit
}

check_data_alert() {
  [[ $DATA_ALERT_GB -gt 0 ]] || return
  local month res rx tx total
  month=$(date '+%Y-%m')
  if [[ -f "$DATA_ALERT_STATE" ]] && [[ "$(cat "$DATA_ALERT_STATE")" = "$month" ]]; then return; fi
  res=$(goform_get "cmd=monthly_rx_bytes,monthly_tx_bytes&multi_data=1")
  rx=$(json_val "$res" monthly_rx_bytes)
  tx=$(json_val "$res" monthly_tx_bytes)
  [[ -n "$rx" ]] && [[ -n "$tx" ]] || return
  total=$(( $(bytes_to_gb "$rx") + $(bytes_to_gb "$tx") ))
  if [[ $total -ge $DATA_ALERT_GB ]]; then
    msg="$(ts): Monthly traffic ${total} GB reached alert threshold ${DATA_ALERT_GB} GB"
    log "$msg"
    queue_send_update "$msg"
    echo "$month" > "$DATA_ALERT_STATE"
  fi
}

mail_failed() {
  if [[ $MAIL_RETRY_SEC -eq 0 ]]; then MAIL_RETRY_SEC=$MAIL_RETRY_MIN_SEC; else MAIL_RETRY_SEC=$(($MAIL_RETRY_SEC * 2)); fi
  [[ $MAIL_RETRY_SEC -gt $MAIL_RETRY_MAX_SEC ]] && MAIL_RETRY_SEC=$MAIL_RETRY_MAX_SEC
  MAIL_NEXT_TRY=$(($(date +%s) + $MAIL_RETRY_SEC))
  # shared with sms_email_forward.sh: no SMS forwarding until this time
  echo "$MAIL_NEXT_TRY" > "$MAIL_FAIL_FILE"
  log "$(ts): Sending email failed, next try in $MAIL_RETRY_SEC s"
}

mail_ok() {
  MAIL_RETRY_SEC=0
  MAIL_NEXT_TRY=0
  rm -f "$MAIL_FAIL_FILE"
}

ping_ok() {
  local h
  for h in $PING_HOSTS; do
    if ping -c 1 -W 5 "$h" >/dev/null 2>&1; then return 0; fi
  done
  return 1
}

queue_send_update() {
  SEND_UPDATES="$SEND_UPDATES|$1"
  # keep only the last MAIL_QUEUE_MAX messages
  if [[ $(echo "$SEND_UPDATES" | tr -cd '|' | wc -c) -gt $MAIL_QUEUE_MAX ]]; then
    SEND_UPDATES="|$(echo "$SEND_UPDATES" | tr '|' '\n' | grep -v '^$' | tail -n $MAIL_QUEUE_MAX | tr '\n' '|')"
  fi
}

notify_configured() {
  [[ -f /etc/notify.sh ]] && ( [[ -n "$HA_WEBHOOK_ID" ]] || [[ -f /etc/sendmail.conf ]] )
}

send_update() {
  # no channel configured: drop the messages (return 0)
  notify_configured || return 0
  [[ $HAS_INTERNET -eq 1 ]] || return 1
  sh /etc/notify.sh "$1" "$2"
}

lan_rst_rule() {
  local m
  # the rule may already exist (script restarted): remove it first, with either match module
  for m in "-m conntrack --ctstate INVALID" "-m state --state INVALID"; do
    iptables -D FORWARD -p tcp $m -j REJECT --reject-with tcp-reset 2>/dev/null
  done
  [[ "$LAN_RST_INVALID" = "1" ]] || return
  for m in "-m conntrack --ctstate INVALID" "-m state --state INVALID"; do
    if iptables -I FORWARD -p tcp $m -j REJECT --reject-with tcp-reset 2>/dev/null; then
      log "$(ts): TCP reset for dead LAN connections enabled ($m)"
      return
    fi
  done
  log "$(ts): TCP reset for dead LAN connections NOT available (iptables match/REJECT missing)"
}

lan_dns_rule() {
  local p r
  # remove any DNS redirect from a previous run (or manual tests), whatever its target
  iptables -t nat -S PREROUTING 2>/dev/null | grep -E -- '--dport 53 .*-j DNAT' | sed 's/^-A /-D /' | while read -r r; do
    iptables -t nat $r 2>/dev/null
  done
  [[ -n "$LAN_DNS_SERVER" ]] || return
  # only packets coming from the LAN: the modem's own queries (dnsmasq, checks) are not affected
  for p in udp tcp; do
    iptables -t nat -I PREROUTING -s "$LAN_SUBNET" -d 192.168.0.1 -p $p --dport 53 -j DNAT --to-destination "$LAN_DNS_SERVER:53" || {
      log "$(ts): DNS redirect for LAN clients NOT available"; return; }
  done
  log "$(ts): DNS of LAN clients redirected to $LAN_DNS_SERVER"
}

dns_flush() {
  [[ "$DNS_FLUSH_ON_RECONNECT" = "1" ]] || return
  if killall -HUP dnsmasq 2>/dev/null; then log "$(ts): DNS cache reloaded ($1)"; fi
}

check_network_status() {
  RESULT=$(echo -ne "GET /goform/goform_get_cmd_process?cmd=ppp_status HTTP/1.0\n$H_HOST\n$H_REFERER\n$H_CONTENTTYPE\n\n" | nc $HOST 80 | grep -o "{.*}")
  echo "$RESULT" | sed -n 's/{"ppp_status":".*_\(connected\|disconnected\|connecting\)"}/\1/p'
  #msg="$NOW: $RESULT"
  #echo $msg
  #if [[ $(echo "$RESULT" | grep '{"ppp_status":".*_connected"}') ]]; then
  #  return 0
  #else
  #  return 1
  #fi
}

if [[ -f /etc/ppp_reconnect.conf ]]; then
  # load additional options like daily reboot or reboot if ping fails on clients
  source /etc/ppp_reconnect.conf
fi
[[ -n "$LOG_FILE" ]] && mkdir -p "$(dirname "$LOG_FILE")"

msg="$(ts): Running $0"
log "$msg"
queue_send_update "$msg"

if [[ -f "$LAST_REBOOT_FILE" ]]; then
  LAST_REBOOT_REASON="$(head -n 1 "$LAST_REBOOT_FILE")"
  msg="Previous reboot: $LAST_REBOOT_REASON"
  log "$msg"
  queue_send_update "$msg"
  rm -f "$LAST_REBOOT_FILE"
fi

if [[ $DAILY_REBOOT -eq 1 ]]; then
  msg="$(printf "Daily reboot after %02d:%02d is enabled\n" $(($DAILY_REBOOT_OFFSET / 3600)) $((($DAILY_REBOOT_OFFSET % 3600) / 60)))"
  log "$msg"
  queue_send_update "$msg"
fi

while [ 1 ]
do
  sleep $LOOP_SLEEP_SEC

  # Check if system was rebooted or resumed from sleep or every 2 Minutes, that connection is established
  NOW=$(date +%s)
  if [[ $LAUNCH_TIME -eq 0 ]] && [[ $NOW -gt 1735689600 ]]; then
    # wait for updated time to initialize LAUNCH_TIME
    LAUNCH_TIME=$NOW
    if [[ $DAILY_REBOOT -eq 1 ]]; then
      DAILY_REBOOT_AT=$(($LAUNCH_TIME - ($LAUNCH_TIME % 86400) + $DAILY_REBOOT_OFFSET + ($LAUNCH_TIME % 86400 >= $DAILY_REBOOT_OFFSET ? 86400 : 0)))
    fi
  fi
  if [[ $(($NOW - $LAST_CYCLE)) -gt $RESUME_CHECK_SEC ]] || [[ $(($NOW - $LAST_CONNECT_CHECK)) -gt $CONNECT_CHECK_SEC ]]; then
    if [[ $(($NOW - $LAST_CYCLE)) -gt $RESUME_CHECK_SEC ]] && [[ $LAST_CYCLE -gt 0 ]]; then
      # device was resumed, adjust some variables for early notifications
      msg="$(ts): Device resumed"
      log "$msg"
      queue_send_update "$msg"
      CONNECTED=0
      LAST_INTERNET_CHECK=$NOW
    fi
    # Check network
    NOT_CONNECTED_ADJUST_TIME=0
    WAS_CONNECTED=$CONNECTED
    PPP_STATUS=$(check_network_status)
    if ! [[ -z "$PPP_STATUS" ]] && [[ "$PPP_STATUS" != "connected" ]] && [[ "$PPP_STATUS" != "connecting" ]]; then
      CONNECTED=0
      # Connect network
      BODY="goformId=CONNECT_NETWORK"
      RESULT=$(echo -ne "POST /goform/goform_set_cmd_process HTTP/1.0\n$H_HOST\n$H_REFERER\n$H_CONTENTTYPE\nContent-Length: ${#BODY}\n\n${BODY}" | nc $HOST 80 | grep -o "{.*}")
      msg="$(ts): PPP status is $PPP_STATUS, reconnecting..."
      log "$msg"
      queue_send_update "$msg"
      sleep 5
      # So, Re-check network status
      PPP_STATUS=$(check_network_status)
      if [[ "$PPP_STATUS" == "connected" ]]; then
        CONNECTED=1
        dns_flush "mobile connection restored"
      else
        CONNECTED=0
        # check again on next cycle
        NOT_CONNECTED_ADJUST_TIME=$(($CONNECT_CHECK_SEC - 1))
      fi
      msg="$(ts): PPP status is $PPP_STATUS"
      log "$msg"
      queue_send_update "$msg"
    else
      CONNECTED=1
    fi
    LAST_CONNECT_CHECK=1
  fi

  # check internet and reboot if failing multiple times
  NOW=$(date +%s)
  if [[ $CONNECTED -gt $WAS_CONNECTED ]] || ([[ $(($NOW - $LAST_INTERNET_CHECK)) -gt $INTERNET_CHECK_SEC ]] && [[ $HAD_ONCE_INTERNET -ne 0 ]]) || ([[ $(($NOW - $LAST_INTERNET_CHECK)) -gt $INTERNET_LONG_CHECK_SEC ]] && [[ $HAD_ONCE_INTERNET -eq 0 ]]); then
    WAS_CONNECTED=$CONNECTED
    PREV_INTERNET_ERROR=$INTERNET_ERROR
    HAS_INTERNET=0
    if [[ $HAD_ONCE_INTERNET -lt 0 ]]; then HAD_ONCE_INTERNET=0; fi
    MY_IP=$(wget -q -T 5 -O - $MYIP_SITE 2>/dev/null)
    LAST_INTERNET_CHECK=1
    if [[ ${#MY_IP} -eq 0 ]]; then
      msg="$(ts): My ip address not available using $MYIP_SITE"
      log "$msg"
      queue_send_update "$msg"
      # no IP received, check google.com
      TEST_INTERNET=$(wget -q -T 5 -O - $ALT_SITE 2>/dev/null)
      if [[ ${#TEST_INTERNET} -eq 0 ]] && ping_ok; then
        # HTTP checks failed but IP connectivity works (e.g. check site down): don't count as error
        log "$(ts): HTTP checks failed, but ping to one of '$PING_HOSTS' succeeded"
        INTERNET_ERROR=0
        HAD_ONCE_INTERNET=1
        HAS_INTERNET=1
      elif [[ ${#TEST_INTERNET} -eq 0 ]]; then
        INTERNET_ERROR=$((INTERNET_ERROR + 1))
        log "$(ts): Internet connection error count: $INTERNET_ERROR"
      else
        log "$(ts): Internet verified using $ALT_SITE"
        MY_IP=$(wget -q -T 5 -O - $MYIP_SITE 2>/dev/null)
        INTERNET_ERROR=0
        HAD_ONCE_INTERNET=1
        HAS_INTERNET=1
      fi
    fi
    if [[ $HAS_INTERNET -eq 1 ]] && [[ ${PREV_INTERNET_ERROR:-0} -gt 0 ]]; then
      dns_flush "internet restored after $PREV_INTERNET_ERROR failed checks"
    fi
    if [[ ${#MY_IP} -gt 0 ]]; then
      log "$(ts): My ip address: $MY_IP"
      INTERNET_ERROR=0
      HAD_ONCE_INTERNET=1
      HAS_INTERNET=1
      # IP change is only logged: behind the operator's CGNAT the exit IP changes all the time
      # (set NOTIFY_IP_CHANGE=1 in /etc/ppp_reconnect.conf to get a notification anyway)
      if ! [[ "$LAST_IP_ADDRESS" = "$MY_IP" ]]; then
        log "$(ts): New IP address assigned: $MY_IP"
        [[ "${NOTIFY_IP_CHANGE:-0}" = "1" ]] && queue_send_update "$(ts): New IP address assigned: $MY_IP"
      fi
      LAST_IP_ADDRESS=$MY_IP
    fi
    if [[ $HAS_INTERNET -eq 1 ]]; then
      check_data_alert
    fi
    if [[ $INTERNET_ERROR -ge $INTERNET_ERROR_REBOOT_AT ]]; then
      do_reboot "no internet ($INTERNET_ERROR failed checks)"
    elif [[ $DAILY_REBOOT -eq 1 ]] && [[ $LAUNCH_TIME -gt 0 ]] && [[ $NOW -ge $DAILY_REBOOT_AT ]]; then
      # LAUNCH_TIME > 0: only once the clock is valid. Without network time the device boots at
      # 1980-01-06 and DAILY_REBOOT_AT stays 0, which (upstream bug) rebooted ~5 min after every boot
      do_reboot "daily reboot"
    fi
  fi

  NOW=$(date +%s)
  # Without internet (or notifications paused) only SMS commands are processed (e.g. REBOOT), forwarding waits
  if [[ $(($NOW - $LAST_SMS_CHECK)) -gt $SMS_CHECK_SEC ]] && [[ -f /etc/sms_email_forward.sh ]]; then
    MAIL_OK=0
    if [[ $HAS_INTERNET -eq 1 ]] && notify_configured && ! [[ -f "$MAIL_FAIL_FILE" && $NOW -lt $(cat "$MAIL_FAIL_FILE" 2>/dev/null || echo 0) ]]; then MAIL_OK=1; fi
    if [[ $MAIL_OK -eq 1 ]] || [[ -n "$SMS_CMD_PIN" ]]; then
      sh /etc/sms_email_forward.sh $MAIL_OK
    fi
    LAST_SMS_CHECK=1
  fi

  # push status to Home Assistant, in background so a hanging TLS connection never blocks this loop
  NOW=$(date +%s)
  if [[ -n "$HA_WEBHOOK_ID" ]] && [[ $CONNECTED -eq 1 ]] && [[ $(($NOW - $LAST_HA_PUSH)) -ge $HA_PUSH_SEC ]] && [[ -f /etc/ha_push.sh ]]; then
    if [[ -n "$HA_PID" ]] && kill -0 "$HA_PID" 2>/dev/null; then
      log "$(ts): Previous Home Assistant push still running, killing it"
      kill "$HA_PID" 2>/dev/null
    fi
    HAS_INTERNET=$HAS_INTERNET INTERNET_ERROR=$INTERNET_ERROR MY_IP=$LAST_IP_ADDRESS LAST_REBOOT_REASON="$LAST_REBOOT_REASON" \
      sh /etc/ha_push.sh >/dev/null 2>&1 &
    HA_PID=$!
    LAST_HA_PUSH=$NOW
  fi

  # check sending updates (with backoff after failures)
  NOW=$(date +%s)
  if [[ $NOW -lt $MAIL_NEXT_TRY ]]; then
    updates=
  else
    updates="$SEND_UPDATES"
  fi
  SEND_UPDATES=
  OIFS="$IFS"
  IFS='|'
  BODY=
  I=0
  for msg in $updates; do
    if ! [[ -z "$msg" ]]; then
      I=$((I + 1))
      if [[ $I -gt 1 ]]; then
        BODY="$BODY"$'\n'"$msg"
        LAST_MSG="$msg"
      else
        BODY="$msg"
      fi
    fi
  done
  if [[ $I -gt 0 ]]; then
    if [[ $I -eq 1 ]]; then
      if ! send_update "$BODY" "$BODY"; then
        SEND_UPDATES="$updates$SEND_UPDATES"
        mail_failed
      else
        mail_ok
      fi
    else
      if ! send_update "$LAST_MSG" "$BODY"; then
        SEND_UPDATES="$updates$SEND_UPDATES"
        mail_failed
      else
        mail_ok
      fi
    fi
  fi
  IFS="$OIFS"

  if [[ $IPTABLES -lt 3 ]]; then
    IPTABLES=$(($IPTABLES + 1))
    if [[ $IPTABLES -ge 3 ]]; then
      case "$SSH_MODE" in
        all)
          # original behaviour: remove firmware DROP rules, SSH reachable from any interface
          iptables -D INPUT -p tcp --dport 22 -j DROP 2>/dev/null
          iptables -D INPUT -p udp --dport 22 -j DROP 2>/dev/null
          log "$(ts): SSH enabled on all interfaces"
          ;;
        lan)
          # DROP everything on port 22, then insert ACCEPT for LAN above it
          iptables -D INPUT -p tcp --dport 22 -j DROP 2>/dev/null
          iptables -I INPUT -p tcp --dport 22 -j DROP
          iptables -D INPUT -p tcp --dport 22 -s "$LAN_SUBNET" -j ACCEPT 2>/dev/null
          iptables -I INPUT -p tcp --dport 22 -s "$LAN_SUBNET" -j ACCEPT
          log "$(ts): SSH enabled for $LAN_SUBNET only"
          ;;
        *)
          # make sure port 22 is blocked, even if the firmware didn't add a DROP rule
          iptables -D INPUT -p tcp --dport 22 -j DROP 2>/dev/null
          iptables -I INPUT -p tcp --dport 22 -j DROP
          log "$(ts): SSH disabled (SSH_MODE=$SSH_MODE)"
          ;;
      esac
      lan_rst_rule
      lan_dns_rule
    fi
  fi
  
  # handle timeouts
  NOW=$(date +%s)
  if [[ $LAST_CONNECT_CHECK -eq 1 ]]; then
    LAST_CONNECT_CHECK=$(($NOW - $NOT_CONNECTED_ADJUST_TIME))
  fi
  if [[ $LAST_INTERNET_CHECK -eq 1 ]]; then
    LAST_INTERNET_CHECK=$NOW
  fi
  if [[ $LAST_SMS_CHECK -eq 1 ]]; then
    LAST_SMS_CHECK=$NOW
  fi
  LAST_CYCLE=$NOW

done
