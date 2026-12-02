#!/bin/sh
# Push device status as JSON to a Home Assistant webhook over HTTPS (uses openssl s_client).
# Configured in /etc/ppp_reconnect.conf: HA_HOST, HA_PORT, HA_WEBHOOK_ID, HA_TLS_OPTS
# Optional env from ppp_reconnect.sh: HAS_INTERNET, INTERNET_ERROR, MY_IP, LAST_REBOOT_REASON
# Usage: ha_push.sh                      push device status to webhook HA_WEBHOOK_ID
#        ha_push.sh event TITLE MESSAGE  push a message to webhook ${HA_WEBHOOK_ID}_evt
#                                        (Home Assistant forwards it, e.g. to WhatsApp)
# Prints the HTTP status line, exit code 0 on HTTP 200.

[ -f /etc/ppp_reconnect.conf ] && . /etc/ppp_reconnect.conf
[ -n "$HA_HOST" ] && [ -n "$HA_WEBHOOK_ID" ] || { echo "Home Assistant not configured"; exit 1; }
HA_PORT=${HA_PORT:-443}

HOST=127.0.0.1
FIELDS="network_provider,network_type,ppp_status,signalbar,rssi,lte_rsrp,lte_rsrq,lte_snr,wan_ipaddr,monthly_rx_bytes,monthly_tx_bytes,realtime_rx_thrpt,realtime_tx_thrpt"
# band / cell (names differ between ZTE firmwares: missing ones are simply not returned)
FIELDS="$FIELDS,wan_active_band,lte_band,lte_ca_pcell_band,cell_id,lte_pci,rmcc,rmnc"
# battery (worn battery = device stays off after a reboot or power loss)
FIELDS="$FIELDS,battery_vol_percent,battery_charging"

# ASCII only, no quotes/backslashes: keeps the JSON valid and Content-Length correct
clean() {
  echo "$1" | tr -d '"\\' | tr -cd ' -~'
}

# JSON string escaping, keeps UTF-8 (SMS text), newlines as \n, drops other control chars
json_str() {
  printf '%s' "$1" | tr -d '\000-\010\013\014\016-\037\r' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\t/ /g' \
    | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }'
}

# TLS session reuse (session ID, -no_ticket: Cloudflare does not resume TLS 1.0 tickets): a resumed
# handshake skips the certificate chain, ~1.3 KB instead of ~5.5 KB per push. Expired session = full
# handshake (and a fresh session saved); a failed push deletes the file, so a bad one can't stick.
SESS=/var/run/ha_tls.sess

# post WEBHOOK_ID BODY
post() {
  SESS_OPTS="-no_ticket -sess_out $SESS"
  [ -s "$SESS" ] && SESS_OPTS="$SESS_OPTS -sess_in $SESS"
  LEN=$(printf '%s' "$2" | wc -c | tr -d ' ')
  RESP=$( {
    printf 'POST /api/webhook/%s HTTP/1.1\r\n' "$1"
    printf 'Host: %s\r\n' "$HA_HOST"
    printf 'Content-Type: application/json\r\n'
    printf 'Content-Length: %s\r\n' "$LEN"
    printf 'Connection: close\r\n\r\n'
    printf '%s' "$2"
  } | openssl s_client -quiet -connect "$HA_HOST:$HA_PORT" $HA_TLS_OPTS $SESS_OPTS -CAfile /etc/cacert.pem 2>/dev/null | head -n 1 | tr -d '\r')
  echo "$RESP"
  echo "$RESP" | grep -q " 200" && return 0
  rm -f "$SESS"
  return 1
}

if [ "$1" = "event" ]; then
  post "${HA_WEBHOOK_ID}_evt" "{\"title\":\"$(json_str "$2")\",\"message\":\"$(json_str "$3")\"}"
  exit $?
fi

RES=$(echo -ne "GET /goform/goform_get_cmd_process?cmd=$FIELDS&multi_data=1 HTTP/1.0\nHost: $HOST\nReferer: http://$HOST/home.htm\n\n" | nc $HOST 80 | grep -o "{.*}" | tr -cd ' -~')
INNER=$(echo "$RES" | sed 's/^{//; s/}$//')

EXTRA="\"uptime\":\"$(cut -d. -f1 /proc/uptime)\""
EXTRA="$EXTRA,\"has_internet\":\"$(clean "${HAS_INTERNET:-}")\""
EXTRA="$EXTRA,\"internet_errors\":\"$(clean "${INTERNET_ERROR:-}")\""
EXTRA="$EXTRA,\"public_ip\":\"$(clean "${MY_IP:-}")\""
EXTRA="$EXTRA,\"last_reboot\":\"$(clean "${LAST_REBOOT_REASON:-}")\""

# WAN interface byte counters since boot (interface of the default route)
WAN_IF=$(awk '$2 == "00000000" { print $1; exit }' /proc/net/route 2>/dev/null)
if [ -n "$WAN_IF" ]; then
  set -- $(sed -n "s/^ *$WAN_IF://p" /proc/net/dev)
  EXTRA="$EXTRA,\"wan_if\":\"$WAN_IF\",\"wan_rx_bytes\":\"$1\",\"wan_tx_bytes\":\"$9\""
fi
# LAN clients. Wi-Fi stations come from hostapd: /proc/net/arp is not reliable on this device
# (forwarded traffic is accelerated and entries expire while the client is active). IP and name
# from the DHCP leases; complete ARP entries add non Wi-Fi clients (e.g. USB).
# awk (BusyBox 1.18): no "else" at line start, and never "variable (" (parsed as a function call).
LEASES=
for f in /usr/zte/zte_conf/config/dnsmasq.leases /var/lib/misc/dnsmasq.leases /tmp/dnsmasq.leases /var/dnsmasq.leases /etc_rw/dnsmasq.leases; do
  if [ -f "$f" ]; then LEASES=$f; break; fi
done
CLIENT_INFO=$( {
  hostapd_cli -i "${WIFI_IF:-wlan0}" all_sta 2>/dev/null | grep -iE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' | tr 'A-F' 'a-f' | sed 's/^/sta /'
  [ -n "$LEASES" ] && awk '{ print "lease", tolower($2), $3, $4 }' "$LEASES"
  awk -v w="$WAN_IF" 'NR > 1 && $3 == "0x2" && $6 != w { print "arp", tolower($4), $1 }' /proc/net/arp
} 2>/dev/null | awk '
  $1 == "lease" { lip[$2] = $3; lnm[$2] = $4; next }
  $1 == "sta" { c[$2] = 1; next }
  $1 == "arp" { c[$2] = 1; aip[$2] = $3 }
  END {
    for (m in c) { ip = "?"; if (lip[m] != "") ip = lip[m]; if (aip[m] != "") ip = aip[m]; nm = ""; if (lnm[m] != "" && lnm[m] != "*") nm = "=" lnm[m]; sep = ""; if (n > 0) sep = ", "; s = s sep ip " " m; h = h sep ip nm; n++ }
    print n + 0; print s; print h
  }')
CLIENT_COUNT=$(echo "$CLIENT_INFO" | sed -n 1p)
CLIENTS=$(echo "$CLIENT_INFO" | sed -n 2p)
HOSTS=$(echo "$CLIENT_INFO" | sed -n 3p)
EXTRA="$EXTRA,\"clients\":\"$(clean "$CLIENT_COUNT")\",\"client_list\":\"$(clean "$CLIENTS")\",\"dhcp_hosts\":\"$(clean "${HOSTS:-}")\""

# Connections opened by LAN clients right now, grouped as "proto/dport STATE[ UNREPLIED]=count":
# shows whether a device (the wallbox) is trying to reach its cloud and whether it gets answers
LAN_PREFIX=${LAN_PREFIX:-192.168.0.}
for f in /proc/net/nf_conntrack /proc/net/ip_conntrack; do
  [ -r "$f" ] || continue
  # one statement per line with ";" before "else": the BusyBox 1.18 awk of the device rejects
  # "else" at the start of a line (syntax error, silently empty output)
  CONNS=$(awk -v lan="$LAN_PREFIX" -v gw="${LAN_PREFIX}1" '{
      p = ""; st = ""; src = ""; dp = ""; u = 0;
      for (i = 1; i <= NF; i++) { if (p == "" && ($i == "tcp" || $i == "udp" || $i == "icmp")) p = $i; else if (st == "" && $i ~ /^[A-Z_]+$/) st = $i; else if (src == "" && $i ~ /^src=/) src = substr($i, 5); else if (dp == "" && $i ~ /^dport=/) dp = substr($i, 7); else if ($i == "[UNREPLIED]") u = 1 }
      if (index(src, lan) == 1 && src != gw) { k = p "/" dp; if (st != "") k = k " " st; if (u) k = k " UNREPLIED"; c[k]++ }
    } END { for (k in c) printf "%s%s=%d", (n++ ? ", " : ""), k, c[k] }' "$f" 2>/dev/null)
  break
done
EXTRA="$EXTRA,\"lan_conns\":\"$(clean "${CONNS:-}")\""

# Temperatures (max per group, °C): SoC sensors (tsens*) and radio power amplifier (pa_therm*).
# The battery temperature is only known to the charger chip (/dev/mp2617), not readable here.
therm_max() {
  for z in /sys/class/thermal/thermal_zone*; do
    case "$(cat "$z/type" 2>/dev/null)" in $1*) cat "$z/temp" 2>/dev/null ;; esac
  done | awk '$1 > 1000 { $1 = int($1 / 1000) } NR == 1 || $1 > m { m = $1 } END { if (NR) print m }'
}
EXTRA="$EXTRA,\"temp_cpu\":\"$(clean "$(therm_max tsens)")\",\"temp_pa\":\"$(clean "$(therm_max pa_therm)")\""

if [ -n "$INNER" ]; then BODY="{$INNER,$EXTRA}"; else BODY="{$EXTRA}"; fi

# success marker (uptime, not date: the clock may be invalid after boot), used by remote_update.sh
post "$HA_WEBHOOK_ID" "$BODY" && cut -d. -f1 /proc/uptime > /var/run/ha_push.ok
