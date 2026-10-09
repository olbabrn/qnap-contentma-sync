#!/bin/sh
# Installs or updates the sync on this NAS and its cron line. Run as admin
# from the folder the scripts are in. Running it again is safe.
D=$(cd "$(dirname "$0")" && pwd)
C=/etc/config/crontab
[ "$(id -u)" = 0 ] || { echo "run this as admin"; exit 1; }
if [ -d /share/ZFS18_DATA/Data-ContentMA ]; then
  # At :15, so it doesn't start together with the TS-216's :00 run.
  JOB="15 */8 * * * $D/sync-contentma-u301.sh"
  OTHER=10.0.0.101
elif [ -d /share/CACHEDEV1_DATA/Public ]; then
  JOB="*/30 * * * * $D/sync-contentma.sh"
  OTHER=10.0.0.1
else
  echo "no Data-ContentMA or Public share here"; exit 1
fi
chmod 755 "$D"/*.sh || exit 1

# Replace any old sync line, keep everything else.
cp "$C" "$C.bak" || exit 1
grep -v sync-contentma "$C.bak" >/tmp/crontab.new
echo "$JOB" >>/tmp/crontab.new
cat /tmp/crontab.new >"$C" && rm /tmp/crontab.new
crontab "$C" && /etc/init.d/crond.sh restart >/dev/null
echo "installed in $D, cron line:"
crontab -l | grep sync-contentma

# Files copied to nas-trm-u301 by older versions, or by a local user, belong
# to root, jbadmin (1000), the local user 1001 or the group everyone (100).
# Give them to the AD owner so AD users can open them.
if [ -d /share/ZFS18_DATA/Data-ContentMA ]; then
  echo "fixing owners of files the old sync copied, this can take a while..."
  find /share/ZFS18_DATA/Data-ContentMA \( -name @Recently-Snapshot -o -name @Recycle -o -name .sync-recycle \) -prune -o \
    \( -user 0 -o -user 1000 -o -user 1001 -o -group 0 -o -group 100 \) -print | while IFS= read -r f; do
    [ -L "$f" ] && continue
    chown 10022127:10000514 "$f" && if [ -d "$f" ]; then chmod ug+rwx "$f"; else chmod ug+rw "$f"; fi && echo "fixed $f"
  done | wc -l | sed 's/$/ entries fixed/'
fi

# The sync's own ssh key, used only to log in to the other NAS as admin.
mkdir -p "$D/ssh" && chmod 700 "$D/ssh"
[ -f "$D/ssh/id_ed25519" ] || ssh-keygen -q -t ed25519 -N "" -C "sync-contentma@$(hostname)" -f "$D/ssh/id_ed25519" || exit 1
echo
echo "=== 1. Paste these 2 lines on the OTHER NAS as admin ==="
printf "%s\n" "K='from=\"10.0.0.*\" $(cat "$D/ssh/id_ed25519.pub")'"
cat <<'EOF'
for f in /etc/config/ssh/authorized_keys /share/homes/admin/.ssh/authorized_keys; do mkdir -p "${f%/*}"; grep -qF "$K" "$f" 2>/dev/null || echo "$K" >>"$f"; chmod 600 "$f"; done; chmod 700 /share/homes/admin/.ssh; chmod go-w /share/homes/admin; echo "key added"
EOF
echo "=== 2. Then back here, answer yes once, it must print 0 ==="
echo "ssh -i $D/ssh/id_ed25519 -o UserKnownHostsFile=$D/ssh/known_hosts admin@$OTHER true; echo \$?"
