#!/bin/sh
# Installs or updates the sync on this NAS and its cron line. Run as admin
# from the folder the scripts are in. Running it again is safe.
D=$(cd "$(dirname "$0")" && pwd)
C=/etc/config/crontab
[ "$(id -u)" = 0 ] || { echo "run this as admin"; exit 1; }
if [ -d /share/ZFS18_DATA/Data-ContentMA ]; then
  JOB="0 */8 * * * $D/sync-contentma-u301.sh"
elif [ -d /share/CACHEDEV1_DATA/Public ]; then
  JOB="*/30 * * * * $D/sync-contentma.sh"
else
  echo "no Data-ContentMA or Public share here"; exit 1
fi
chmod 755 "$D"/sync-contentma*.sh || exit 1
# Replace any old sync line, keep everything else.
cp "$C" "$C.bak" || exit 1
grep -v sync-contentma "$C.bak" >/tmp/crontab.new
echo "$JOB" >>/tmp/crontab.new
cat /tmp/crontab.new >"$C" && rm /tmp/crontab.new
crontab "$C" && /etc/init.d/crond.sh restart >/dev/null
echo "installed in $D, cron line:"
crontab -l | grep sync-contentma
