#!/bin/sh
# Gives the local user marketing read and write on everything in Public on
# the TS-216, with an ACL entry, so the AD owner and group the sync keeps
# stay as they are. The default ACL on each folder passes the entry on to
# new files, also to files the sync copies in. The sync doesn't copy ACLs
# (no rsync -A), so nas-trm-u301 never sees them. Running it again is safe.
P=/share/CACHEDEV1_DATA/Public
U=${1:-marketing}
id "$U" >/dev/null 2>&1 || { echo "FEHLER: kein User $U"; exit 1; }
t=/share/CACHEDEV1_DATA/scripts/.acltest
touch "$t" && setfacl -m "u:$U:rw" "$t" 2>/dev/null
ok=$?; rm -f "$t"
if [ $ok != 0 ]; then
  echo "FEHLER: setfacl geht hier nicht. In QTS: Systemsteuerung > Freigabeordner > Erweiterte Berechtigungen >"
  echo "'Erweiterte Ordnerberechtigungen aktivieren' anhaken, dann diesen Block nochmal einfuegen."
  exit 1
fi
echo "setze ACL fuer $U auf $P, das dauert ein paar Minuten ..."
setfacl -m "u:$U:rwx,d:u:$U:rwx" "$P" || exit 1
for e in "$P"/* "$P"/.[!.]* "$P"/..?*; do
  [ -e "$e" ] || continue
  case ${e##*/} in @Recently-Snapshot | @Recycle) continue ;; esac
  setfacl -R -m "u:$U:rwX,d:u:$U:rwX" "$e" 2>>/tmp/marketing-acl.err
done
[ -s /tmp/marketing-acl.err ] && { echo "Meldungen von setfacl:"; head -5 /tmp/marketing-acl.err; }
rm -f /tmp/marketing-acl.err

# Check as the user itself: every file readable and writable, every folder
# also enterable.
su "$U" -s /bin/sh -c "cd $P && find . \( -name @Recently-Snapshot -o -name @Recycle \) -prune -o -print 2>/dev/null |
  while IFS= read -r f; do
    if [ -d \"\$f\" ]; then [ -r \"\$f\" ] && [ -w \"\$f\" ] && [ -x \"\$f\" ] || echo \"\$f\"
    else [ -r \"\$f\" ] && [ -w \"\$f\" ] || echo \"\$f\"; fi
  done" >/tmp/marketing-acl.bad
n=$(wc -l </tmp/marketing-acl.bad)
if [ "$n" = 0 ]; then echo "OK: $U kann alles in Public lesen und schreiben"
else echo "FEHLER: $U kommt an $n Eintraege nicht ran, z.B.:"; head -5 /tmp/marketing-acl.bad; fi
