#!/bin/sh
# Writes paste-zuhause-ts216.txt: paste it as admin on the TS-216. It writes
# homenet.sh and marketing-gruppe.sh, adds homenet.sh to cron (every minute),
# runs both once and shows the result.
cd "$(dirname "$0")" || exit 1
{
  echo "set +H 2>/dev/null"
  for f in homenet.sh marketing-gruppe.sh; do
    echo "cat >/share/CACHEDEV1_DATA/scripts/$f.new <<'__SYNC_SCRIPT__'"
    cat "$f"
    echo "__SYNC_SCRIPT__"
    echo "mv -f /share/CACHEDEV1_DATA/scripts/$f.new /share/CACHEDEV1_DATA/scripts/$f && chmod 755 /share/CACHEDEV1_DATA/scripts/$f"
  done
  cat <<'EOF2'
cp /etc/config/crontab /etc/config/crontab.bak && grep -v homenet.sh /etc/config/crontab.bak >/tmp/crontab.new && echo "* * * * * /share/CACHEDEV1_DATA/scripts/homenet.sh" >>/tmp/crontab.new && cat /tmp/crontab.new >/etc/config/crontab && rm /tmp/crontab.new && crontab /etc/config/crontab && /etc/init.d/crond.sh restart >/dev/null
echo "=== Cron"; crontab -l | grep -e homenet -e sync-contentma
/share/CACHEDEV1_DATA/scripts/homenet.sh
echo "=== NAT"; iptables -t nat -S POSTROUTING | grep 10.0.0.0; iptables -S FORWARD | grep 10.0.0.0; cat /proc/sys/net/ipv4/ip_forward
echo "=== marketing"; rm -f /share/CACHEDEV1_DATA/scripts/marketing-acl.sh
/share/CACHEDEV1_DATA/scripts/marketing-gruppe.sh
EOF2
} >paste-zuhause-ts216.txt

# paste-homenet-ts216.txt: only homenet.sh plus its cron line, for updates.
{
  echo "set +H 2>/dev/null"
  echo "cat >/share/CACHEDEV1_DATA/scripts/homenet.sh.new <<'__SYNC_SCRIPT__'"
  cat homenet.sh
  echo "__SYNC_SCRIPT__"
  echo "mv -f /share/CACHEDEV1_DATA/scripts/homenet.sh.new /share/CACHEDEV1_DATA/scripts/homenet.sh && chmod 755 /share/CACHEDEV1_DATA/scripts/homenet.sh"
  cat <<'EOF2'
grep -q /share/CACHEDEV1_DATA/scripts/homenet.sh /etc/config/crontab || { echo "* * * * * /share/CACHEDEV1_DATA/scripts/homenet.sh" >>/etc/config/crontab && crontab /etc/config/crontab && /etc/init.d/crond.sh restart >/dev/null; }
/share/CACHEDEV1_DATA/scripts/homenet.sh
echo "=== Cron"; crontab -l | grep -e homenet -e sync-contentma
echo "=== NAT"; iptables -t nat -S POSTROUTING | grep 10.0.0.0; cat /proc/sys/net/ipv4/ip_forward
echo "=== SMB"; pidof smbd >/dev/null && echo "smbd laeuft" || echo "FEHLER: smbd laeuft nicht"
EOF2
} >paste-homenet-ts216.txt
