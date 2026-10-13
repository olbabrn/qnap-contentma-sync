#!/bin/sh
# Shows one or more paths (relative to the share) on both NAS side by side.
# Run as admin on the TS-216, quote names with spaces:
#   vergleich.sh "_synctest/test 1.txt" _synctest
[ $# -gt 0 ] || { echo "Aufruf: $0 \"Pfad/in/der/Share\" ..."; exit 2; }
D=/share/CACHEDEV1_DATA/scripts
SSH="ssh -i $D/ssh/id_ed25519 -o BatchMode=yes -o ConnectTimeout=10 -o UserKnownHostsFile=$D/ssh/known_hosts -o StrictHostKeyChecking=yes"
T=/tmp/vgl.$$
printf '%s\n' "$@" | sh "$D/vgl-seite.sh" /share/CACHEDEV1_DATA/Public >$T.ts
printf '%s\n' "$@" >$T.paths
$SSH admin@10.0.0.1 "cat >/tmp/vgl-seite.sh" <"$D/vgl-seite.sh" &&
  $SSH admin@10.0.0.1 sh /tmp/vgl-seite.sh /share/ZFS18_DATA/Data-ContentMA <$T.paths >$T.u301 ||
  { echo "FEHLER: keine ssh-Verbindung zu nas-trm-u301"; rm -f $T.*; exit 1; }
awk -F'|' '
  FILENAME == ARGV[1] { ts[FNR] = $0; next }
  {
    split(ts[FNR], a, "|")
    print $1
    printf "  TS-216 : %-6s %-32s %10s %s  %s %s%s\n", a[2], a[3], a[4], a[5], a[6], a[7], a[8] == "" ? "" : "  in .sync-recycle: " a[8]
    printf "  u301   : %-6s %-32s %10s %s  %s %s%s\n", $2, $3, $4, $5, $6, $7, $8 == "" ? "" : "  in .sync-recycle: " $8
    if (a[2] == "fehlt" && $2 == "fehlt") print "  => auf beiden Seiten weg"
    else if (a[2] != $2) print "  => UNTERSCHIED: nur auf einer Seite"
    else if (a[3] != $3) print "  => UNTERSCHIED: Inhalt verschieden"
    else print "  => gleich"
    print ""
  }' $T.ts $T.u301
rm -f $T.*
