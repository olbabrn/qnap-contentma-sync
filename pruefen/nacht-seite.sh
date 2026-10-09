#!/bin/sh
# Read-only report for one NAS. nachtcheck.sh runs it here and on the other NAS.
# nacht-seite.sh <name> <scripts dir> <share> <since YYYY-MM-DD_HHMMSS> <minutes> <u301: 1>
n=$1 d=$2 s=$3 cut=$4 min=$5 ad=$6
echo
echo "################ $n ################"
echo "Uhrzeit jetzt: $(date '+%Y-%m-%d %H:%M:%S'), ausgewertet ab $cut"
echo "--- Cron"
crontab -l 2>/dev/null | grep sync-contentma || echo "FEHLER: keine Cron-Zeile mit sync-contentma"
echo "--- Letzter guter Abgleich (state wird am Ende jedes guten Laufs geschrieben, egal von welcher Seite)"
stat -c '%y  %n' "$d/state/state.local" 2>/dev/null || echo "FEHLER: keine $d/state/state.local"
echo "--- Lock"
if [ -d /tmp/sync-contentma.lock ]; then
  echo "Lock gesetzt seit $(date -d "@$(cat /tmp/sync-contentma.lock/t 2>/dev/null || echo 0)" '+%Y-%m-%d %H:%M'): ein Sync laeuft gerade (oder ein abgebrochener hat ihn liegen lassen)"
else
  echo "kein Lock, gerade laeuft kein Sync"
fi
echo "--- Log seit $cut"
echo "    (jeder Lauf endet mit "end rc=...", rc=0 ist gut; local = dieses NAS, remote = das andere)"
if [ -f "$d/state/sync.log" ]; then
  # rsync/ssh messages have no time stamp; they belong to the next stamped line.
  awk -v c="$cut" '
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_[0-9]+ / {
      if ($1 >= c) { for (i = 1; i <= np; i++) print "    " p[i]; print "    " $0; k++ }
      np = 0; next
    }
    { p[++np] = $0 }
    END { for (i = 1; i <= np; i++) print "    " p[i]; if (!k && !np) print "    (keine Eintraege)" }' "$d/state/sync.log" >/tmp/nacht.log
  head -60 /tmp/nacht.log
  t=$(wc -l </tmp/nacht.log); [ "$t" -gt 60 ] && echo "    ... $t Zeilen, ganz: awk-Ausgabe in /tmp/nacht.log"
  e=$(grep -ciE 'failed|stopped|could not|rsync error|denied|not found|timed out|refused' /tmp/nacht.log)
  if [ "$e" -gt 0 ]; then echo "FEHLER: $e Fehlerzeilen im Log seit $cut"; else echo "OK: keine Fehlerzeilen im Log seit $cut"; fi
else
  echo "    kein Log $d/state/sync.log"
fi
echo "--- .sync-recycle seit $cut (ein Ordner je Lauf, der hier etwas ersetzt oder geloescht hat)"
ls "$s/.sync-recycle" 2>/dev/null | awk -v c="$cut" '$0 >= c' >/tmp/nacht.bin
if [ -s /tmp/nacht.bin ]; then
  while IFS= read -r r; do echo "    $r: $(find "$s/.sync-recycle/$r" -type f | wc -l) Dateien"; done </tmp/nacht.bin
else
  echo "    keine"
fi
echo "--- Dateien, die seit $cut hier angekommen oder geaendert sind (ctime)"
find "$s" \( -name @Recently-Snapshot -o -name @Recycle -o -name .sync-recycle -o -name .@__thumb -o -name .@upload_cache \) -prune -o \
  -type f -cmin -"$min" -print 2>/dev/null >/tmp/nacht.files
echo "    $(wc -l </tmp/nacht.files) Dateien, die ersten 40 (Datum = Aenderungszeit der Datei selbst):"
head -40 /tmp/nacht.files | while IFS= read -r f; do
  echo "    $(stat -c '%y' "$f" | cut -c1-16) $(stat -c '%s' "$f") ${f#$s/}"
done
if [ "$ad" = 1 ]; then
  echo "--- Besitzer: Dateien, die root, jbadmin, 1001 bzw. administrators/everyone gehoeren (AD-User kommen da nicht ran)"
  find "$s" \( -name @Recently-Snapshot -o -name @Recycle -o -name .sync-recycle \) -prune -o \
    ! -type l \( -user 0 -o -user 1000 -o -user 1001 -o -group 0 -o -group 100 \) -print 2>/dev/null >/tmp/nacht.own
  if [ -s /tmp/nacht.own ]; then
    echo "FEHLER: $(wc -l </tmp/nacht.own) Eintraege, z.B.:"
    head -5 /tmp/nacht.own | while IFS= read -r f; do echo "    $(ls -lnd "$f")"; done
  else
    echo "OK: alle haben AD-Besitzer und AD-Gruppe"
  fi
fi
