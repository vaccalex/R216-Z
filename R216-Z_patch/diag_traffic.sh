#!/bin/sh
# Traffic diagnosis, run on the device: sh /tmp/diag_traffic.sh [seconds]
# Shows who generates mobile data: WAN vs LAN interface counters over an interval,
# connected clients and the connection tracking table (with byte counters if available).
SEC=${1:-120}

WAN_IF=$(awk '$2 == "00000000" { print $1; exit }' /proc/net/route)
echo "WAN interface: $WAN_IF"
echo

# enable per-connection byte accounting (kernel dependent, harmless if missing)
for f in /proc/sys/net/netfilter/nf_conntrack_acct /proc/sys/net/ipv4/netfilter/ip_conntrack_acct; do
  [ -f "$f" ] && echo 1 > "$f" 2>/dev/null && echo "accounting enabled: $f"
done

snap() { awk 'NR > 2 { gsub(":", " "); print $1, $2, $10 }' /proc/net/dev; }
snap > /tmp/diag_a
echo "Measuring for $SEC seconds..."
sleep "$SEC"
snap > /tmp/diag_b

echo
echo "Bytes in $SEC s per interface (rx / tx) and projection per hour:"
awk -v s="$SEC" 'NR == FNR { rx[$1] = $2; tx[$1] = $3; next }
  { drx = $2 - rx[$1]; dtx = $3 - tx[$1];
    if (drx + dtx > 0) printf "  %-10s rx %9d  tx %9d   ~%.1f MB/h\n", $1, drx, dtx, (drx + dtx) / s * 3600 / 1e6 }' /tmp/diag_a /tmp/diag_b
rm -f /tmp/diag_a /tmp/diag_b

echo
echo "LAN clients (ARP):"
awk -v w="$WAN_IF" 'NR > 1 && $6 != w { print "  " $1, $4, $6, ($3 == "0x2" ? "" : "(incomplete)") }' /proc/net/arp

echo
echo "Connections (conntrack):"
for f in /proc/net/nf_conntrack /proc/net/ip_conntrack; do
  if [ -f "$f" ]; then
    echo "  total: $(wc -l < "$f")"
    # one line per connection: proto, src, dst, dport, bytes if accounted
    sed -e 's/ipv4 *2 //' "$f" | awk '{
      src = ""; dst = ""; dport = ""; bytes = 0;
      for (i = 1; i <= NF; i++) {
        if ($i ~ /^src=/ && src == "") src = substr($i, 5);
        else if ($i ~ /^dst=/ && dst == "") dst = substr($i, 5);
        else if ($i ~ /^dport=/ && dport == "") dport = substr($i, 7);
        else if ($i ~ /^bytes=/) bytes += substr($i, 7);
      }
      printf "  %-5s %-16s -> %-16s :%-5s bytes=%d\n", $1, src, dst, dport, bytes }' | sort -t= -k2 -n -r | head -40
    break
  fi
done

echo
echo "Processes with network sockets (device itself):"
netstat -tunp 2>/dev/null | grep -v "127.0.0.1" | head -30 || netstat -tun | head -30
