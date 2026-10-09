#!/bin/sh
# Lets the laptop on eth0 (10.0.0.0/24, DHCP from the TS-216) out to the
# internet through eth1, with NAT. Always on, at home and in the office.
# Cron runs this every minute, so the rules come back after a reboot or a
# firewall reload; when they are all there it does nothing.
LAN=${HOMENET_LAN:-eth0}
WAN=${HOMENET_WAN:-eth1}
NET=${HOMENET_NET:-10.0.0.0/24}
IPT=${HOMENET_IPT:-iptables}

[ "$(cat /proc/sys/net/ipv4/ip_forward)" = 1 ] || echo 1 >/proc/sys/net/ipv4/ip_forward
# rule <table> <chain> <rule...>: put it at the top unless it is there.
rule() {
  t=$1; c=$2; shift 2
  $IPT -t "$t" -C "$c" "$@" 2>/dev/null || $IPT -t "$t" -I "$c" "$@"
}
rule nat POSTROUTING -s "$NET" -o "$WAN" -j MASQUERADE
rule filter FORWARD -i "$WAN" -o "$LAN" -d "$NET" -m state --state ESTABLISHED,RELATED -j ACCEPT
rule filter FORWARD -i "$LAN" -o "$WAN" -s "$NET" -j ACCEPT
