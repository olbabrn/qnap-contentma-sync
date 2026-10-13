#!/bin/sh
# Gives the local user marketing read and write on Public on the TS-216
# through the group: files there belong to group 10000514 (AD Domain Users,
# kept by the sync with group read and write), and the TS-216 is not in the
# domain, so it gets a local group with that ID and marketing in it.
# Running it again is safe. New SMB sessions pick it up; reconnect the drive.
P=/share/CACHEDEV1_DATA/Public
U=${1:-marketing}
GID=10000514
id "$U" >/dev/null 2>&1 || { echo "FEHLER: kein User $U"; exit 1; }
for f in /etc/config/group /etc/group; do
  [ -f "$f" ] || continue
  if grep -q "^[^:]*:[^:]*:$GID:" "$f"; then
    grep "^[^:]*:[^:]*:$GID:" "$f" | grep -qE "[:,]$U(,|\$)" ||
      sed -i "/^[^:]*:[^:]*:$GID:/ { s/:\$/:$U/; t; s/\$/,$U/ }" "$f"
  else
    echo "ad-domain-users:x:$GID:$U" >>"$f"
  fi
done
echo "Gruppe: $(grep ":$GID:" /etc/group)"

# Check from the owners and rights (no su on QTS): marketing needs r and w
# on every file and also x on every folder, as owner, through one of its
# groups (/etc/group) or as other. Snapshots, the recycle bin and the sync's
# own .sync-recycle (old versions, readable for everyone, emptied by admin)
# are left out.
uid=$(id -u "$U")
gids=$({ id -g "$U"; grep -E "^[^:]*:[^:]*:[0-9]+:(.*,)?$U(,|\$)" /etc/group | cut -d: -f3; } | sort -un | tr '\n' ' ')
echo "Gruppen-IDs von $U: $gids"
for e in "$P"/* "$P"/.[!.]* "$P"/..?*; do
  [ -e "$e" ] || continue
  case ${e##*/} in @Recently-Snapshot | @Recycle | .sync-recycle) continue ;; esac
  echo "@TOP"; ls -lndR "$e" 2>/dev/null; [ -d "$e" ] && ls -lnR "$e" 2>/dev/null
done | awk -v uid="$uid" -v gids=" $gids " '
  $0 == "@TOP" { dir = ""; next }
  /^\// && /:$/ { dir = substr($0, 1, length($0) - 1); next }
  NF < 8 || $1 !~ /^[-d]/ { next }
  {
    p = $1
    if ($3 == uid) b = substr(p, 2, 3)
    else if (index(gids, " " $4 " ")) b = substr(p, 5, 3)
    else b = substr(p, 8, 3)
    ok = substr(b, 1, 1) == "r" && substr(b, 2, 1) == "w"
    if (substr(p, 1, 1) == "d") ok = ok && substr(b, 3, 1) ~ /[xst]/
    n++
    if (!ok) { bad++; if (bad <= 5) print "  " $0 (dir == "" ? "" : "   in " dir) }
  }
  END { print "GEPRUEFT " n + 0 " " bad + 0 }' >/tmp/marketing.check
set -- $(sed -n 's/^GEPRUEFT //p' /tmp/marketing.check)
if [ "${1:-0}" = 0 ]; then echo "FEHLER: nichts geprueft, ist $P leer oder nicht lesbar?"
elif [ "$2" = 0 ]; then echo "OK: $U kann alle $1 Eintraege in Public lesen und schreiben"
else
  echo "FEHLER: $U kommt an $2 von $1 Eintraegen nicht ran, z.B.:"
  grep -v '^GEPRUEFT ' /tmp/marketing.check
fi
