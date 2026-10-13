#!/bin/sh
# Read-only: what did the sync do on both NAS in the last <hours>, and are
# both shares the same now? Run as admin on the TS-216:
#   nachtcheck.sh [hours]   default 16
H=${1:-16}
case $H in '' | *[!0-9]*) echo "Aufruf: $0 [Stunden]"; exit 2 ;; esac
D=/share/CACHEDEV1_DATA/scripts
L=/share/CACHEDEV1_DATA/Public
U=admin@10.0.0.1
RD=/share/ZFS18_DATA/scripts
R=/share/ZFS18_DATA/Data-ContentMA
SSH="ssh -i $D/ssh/id_ed25519 -o BatchMode=yes -o ConnectTimeout=10 -o UserKnownHostsFile=$D/ssh/known_hosts -o StrictHostKeyChecking=yes"
EXCL="--exclude=/.sync-recycle/ --exclude=/@Recycle/ --exclude=/@Recently-Snapshot/ --exclude=/.@upload_cache/ --exclude=.@__thumb/ --exclude=.streams/ --exclude=~\$*"
CUT=$(date -d "@$(($(date +%s) - H * 3600))" +%Y-%m-%d_%H%M%S)
M=$((H * 60))

sh "$D/nacht-seite.sh" "TS-216 (nas-trm-u302)" "$D" "$L" "$CUT" "$M" 0
$SSH "$U" sh -s -- nas-trm-u301 "$RD" "$R" "$CUT" "$M" 1 <"$D/nacht-seite.sh" ||
  echo "FEHLER: keine ssh-Verbindung zu nas-trm-u301 (Kabel 10.0.0.x? ssh-Key?)"

echo
echo "################ Vergleich jetzt (Trockenlauf, kopiert nichts) ################"
if [ -d /tmp/sync-contentma.lock ]; then
  echo "Ein Sync laeuft gerade, Vergleich uebersprungen. Spaeter nochmal."
  exit 0
fi
echo "dauert ein paar Minuten ..."
T=/tmp/nacht.$$
/usr/bin/rsync -rltgoD -inu8 --numeric-ids $EXCL -e "$SSH" "$L/" "$U:$R/" >$T.push 2>$T.err &&
  /usr/bin/rsync -rltgoD -inu8 --numeric-ids $EXCL -e "$SSH" "$U:$R/" "$L/" >$T.pull 2>>$T.err || {
  echo "FEHLER: rsync-Vergleich fehlgeschlagen:"; head -10 $T.err; rm -f $T.*; exit 1; }
p=$(grep -c '^[<>]f' $T.push) q=$(grep -c '^[<>]f' $T.pull) a=$(cat $T.push $T.pull | grep -c '^\.f')
echo "TS-216 -> u301 noch zu kopieren: $p Dateien"
grep '^[<>]f' $T.push | head -30 | sed 's/^/    /'
echo "u301 -> TS-216 noch zu kopieren: $q Dateien"
grep '^[<>]f' $T.pull | head -30 | sed 's/^/    /'
echo "gleicher Inhalt, nur Besitzer/Rechte anders: $a Dateien"
cat $T.push $T.pull | grep '^\.f' | head -10 | sed 's/^/    /'
if [ $((p + q)) = 0 ]; then echo "OK: beide Shares haben dieselben Dateien mit denselben Staenden"
else echo "Hinweis: was seit dem letzten Lauf geaendert wurde, steht hier auch. Nach dem naechsten Lauf (oder sync-contentma.sh von Hand) nochmal pruefen."; fi
rm -f $T.*
