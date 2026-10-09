#!/bin/sh
# Checks the test files people put in _synctest on both NAS (see NACHTTEST.md).
# Run as admin on the TS-216; it reads nas-trm-u301 over the sync's own key.
#   synctest.sh 1   after step 1 and one sync: all 6 files on both sides
#   synctest.sh 2   the next morning: edits, new files and deletes arrived
# Exit 0 = OK, 1 = FEHLER, 2 = wrong call.
D=$(cd "$(dirname "$0")" && pwd)
STEP=$1
case $STEP in 1 | 2) ;; *) echo "Aufruf: $0 1|2"; exit 2 ;; esac
SSH="ssh -i $D/ssh/id_ed25519 -o BatchMode=yes -o ConnectTimeout=10 -o UserKnownHostsFile=$D/ssh/known_hosts -o StrictHostKeyChecking=yes"
L=/share/CACHEDEV1_DATA/Public
R=/share/ZFS18_DATA/Data-ContentMA
SNAP=$D/state/synctest.snap
T=$D/state/tmp/synctest
mkdir -p "$T" || exit 2
FILES="von-u301.txt u301-aendern.txt u301-loeschen.txt u301-neu.txt von-u302.txt u302-aendern.txt u302-loeschen.txt u302-neu.txt"

# One line per file: name md5 uid gid mode copies-in-.sync-recycle owner:group
INFO='b=$1; shift
for n in "$@"; do
  f=$b/_synctest/$n
  if [ -f "$f" ]; then
    m=$(md5sum <"$f" | cut -c1-32); set -- $(stat -c "%u %g %a" "$f"); w=$(stat -c "%U:%G" "$f")
  else
    m=- w=-; set -- - - -
  fi
  echo "$n $m $1 $2 $3 $(ls -d "$b"/.sync-recycle/*/_synctest/"$n" 2>/dev/null | wc -l) $w"
done'
sh -c "$INFO" x "$L" $FILES >"$T/ts" || exit 1
printf '%s\n' "set -- $R $FILES" "$INFO" | $SSH admin@10.0.0.1 sh -s >"$T/u301" || { echo "FEHLER: nas-trm-u301 nicht erreichbar"; exit 1; }
[ "$STEP" = 2 ] && [ ! -f "$SNAP" ] && { echo "FEHLER: erst 'synctest.sh 1' nach Schritt 1 laufen lassen"; exit 1; }
[ -f "$SNAP" ] || : >"$SNAP"

# what each file must look like after this step:
#   both = on both sides, same content; changed = also different from step 1;
#   gone = on neither side, the side that didn't delete it has it in .sync-recycle
awk -v step="$STEP" '
  BEGIN {
    want["von-u301.txt"] = want["von-u302.txt"] = want["u301-aendern.txt"] = want["u302-aendern.txt"] = step == 1 ? "both" : "changed"
    want["u301-loeschen.txt"] = want["u302-loeschen.txt"] = step == 1 ? "both" : "gone"
    want["u301-neu.txt"] = want["u302-neu.txt"] = step == 1 ? "skip" : "both"
    printf "%-18s %-9s %-9s %s\n", "Datei", "TS-216", "u301", "Ergebnis"
  }
  FILENAME == ARGV[1] { snap[$1] = $2; next }
  FILENAME == ARGV[2] { ts[$1] = $0; next }
  {
    n = $1; split(ts[n], a, " "); split($0, b, " ")
    w = $0; for (i = 0; i < 6; i++) sub(/^[^ ]+ /, "", w)
    tm = a[2]; um = b[2]; res = ""; ok = 1
    if (want[n] == "skip") next
    if (want[n] == "gone") {
      if (tm != "-" || um != "-") { ok = 0; res = "noch da, Loeschung nicht angekommen" }
      else if ((n ~ /^u301/ ? a[6] : b[6]) == 0) { ok = 0; res = "weg, aber nicht in .sync-recycle der Gegenseite" }
      else res = "auf beiden Seiten weg, Kopie in .sync-recycle"
    } else if (tm == "-" || um == "-") { ok = 0; res = "fehlt auf " (tm == "-" ? "TS-216" : "u301") }
    else if (tm != um) { ok = 0; res = "Inhalt verschieden" }
    else if (want[n] == "changed" && snap[n] == tm) { ok = 0; res = "Aenderung fehlt (gleicher Inhalt wie nach Schritt 1)" }
    else {
      res = want[n] == "changed" ? "geaendert, beide gleich" : "beide gleich"
      if (b[3] < 10000001 || b[4] < 10000001) { ok = 0; res = res ", aber u301-Besitzer kein AD-Konto" }
      else if (substr(b[5], length(b[5]) - 1, 1) !~ /[67]/) { ok = 0; res = res ", aber AD-Gruppe darf auf u301 nicht schreiben" }
      if (a[3] != b[3] || a[4] != b[4]) res = res " (Besitzer TS-216 " a[3] ":" a[4] ", gleicht der naechste Lauf an)"
      res = res "; u301: " w " " b[5]
    }
    printf "%-18s %-9s %-9s %s %s\n", n, substr(tm, 1, 8), substr(um, 1, 8), ok ? "OK    " : "FEHLER", res
    if (!ok) bad++
  }
  END { exit (bad > 0) }' "$SNAP" "$T/ts" "$T/u301"
rc=$?
if [ "$STEP" = 1 ] && [ $rc = 0 ]; then
  cp "$T/ts" "$SNAP"
  echo
  echo "Stand gespeichert. Jetzt Schritt 2 machen (aendern, loeschen, neu anlegen) und bis morgen warten."
fi
echo
[ $rc = 0 ] && echo "ERGEBNIS synctest $STEP: OK" || echo "ERGEBNIS synctest $STEP: FEHLER"
exit $rc
