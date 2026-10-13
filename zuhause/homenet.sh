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

# Samba must run so the laptop can mount \\10.0.0.101\Public. If smbd is gone
# for 20 seconds while SMB is switched on in QTS, put root back as owner of
# Samba's runtime dirs (smbd refuses to start when they belong to anyone else,
# which is what stopped it on 2026-10-13) and start it again.
SAMBA_ON=$( (/sbin/getcfg Samba Enable -u -d TRUE) 2>/dev/null || echo TRUE)
if [ "${HOMENET_SMB:-1}" = 1 ] && [ "$SAMBA_ON" = TRUE ] && ! pidof smbd >/dev/null 2>&1; then
  sleep 20
  if ! pidof smbd >/dev/null 2>&1; then
    chown -R 0:0 /usr/local/samba/var/
    /etc/init.d/smb.sh start </dev/null >/dev/null 2>&1
    echo "$(date '+%Y-%m-%d %H:%M:%S') smbd lief nicht, neu gestartet" >>/share/CACHEDEV1_DATA/scripts/state/homenet.log
  fi
fi
