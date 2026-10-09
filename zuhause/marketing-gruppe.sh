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
echo "User:   $(id "$U")"

# Check as the user itself: every file readable and writable, every folder
# also enterable.
su "$U" -s /bin/sh -c "cd $P && find . \( -name @Recently-Snapshot -o -name @Recycle \) -prune -o -print 2>/dev/null |
  while IFS= read -r f; do
    if [ -d \"\$f\" ]; then [ -r \"\$f\" ] && [ -w \"\$f\" ] && [ -x \"\$f\" ] || echo \"\$f\"
    else [ -r \"\$f\" ] && [ -w \"\$f\" ] || echo \"\$f\"; fi
  done" >/tmp/marketing.bad
n=$(wc -l </tmp/marketing.bad)
if [ "$n" = 0 ]; then echo "OK: $U kann alles in Public lesen und schreiben"
else
  echo "FEHLER: $U kommt an $n Eintraege nicht ran, z.B.:"
  head -5 /tmp/marketing.bad | while IFS= read -r f; do ls -lnd "$P/${f#./}"; done
fi
