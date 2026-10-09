#!/bin/sh
# Checks the sync on this NAS and prints OK, WARNUNG or FEHLER per point.
#   check-sync.sh [hours]   looks at the last <hours> of sync.log (default 12)
# Then it compares both shares with an rsync dry run (copies nothing).
# Exit 0 = OK (maybe with warnings), 1 = FEHLER, 2 = wrong call.
D=$(cd "$(dirname "$0")" && pwd)
H=${1:-12}
case $H in '' | *[!0-9]*) echo "Aufruf: $0 [Stunden]"; exit 2 ;; esac
if [ -d /share/ZFS18_DATA/Data-ContentMA ]; then
  NAME=nas-trm-u301 OTHER=TS-216 JOB=sync-contentma-u301.sh MAXAGE=540
  L=/share/ZFS18_DATA/Data-ContentMA RHOST=admin@10.0.0.101 RDIR=/share/CACHEDEV1_DATA/Public
else
  NAME=TS-216 OTHER=nas-trm-u301 JOB=sync-contentma.sh MAXAGE=90
  L=/share/CACHEDEV1_DATA/Public RHOST=admin@10.0.0.1 RDIR=/share/ZFS18_DATA/Data-ContentMA
fi
S=$D/state
G=$S/sync.log
K=/tmp/sync-contentma.lock
SSH="ssh -i $D/ssh/id_ed25519 -o BatchMode=yes -o ConnectTimeout=10 -o UserKnownHostsFile=$D/ssh/known_hosts -o StrictHostKeyChecking=yes"
EXCL="--exclude=/.sync-recycle/ --exclude=/@Recycle/ --exclude=/@Recently-Snapshot/ --exclude=/.@upload_cache/ --exclude=.@__thumb/ --exclude=.streams/ --exclude=~\$*"
T=$S/tmp/check
mkdir -p "$T" || exit 2

BAD=0 WARN=0
ok() { echo "OK       $*"; }
warn() { echo "WARNUNG  $*"; WARN=$((WARN + 1)); }
bad() { echo "FEHLER   $*"; BAD=$((BAD + 1)); }
NOW=$(date +%s)
CUT=$(date -d "@$((NOW - H * 3600))" +%Y-%m-%d_%H%M%S)
# epoch <YYYY-MM-DD_HHMMSS>
epoch() { date -d "${1%_*} $(echo "${1#*_}" | sed 's/\(..\)\(..\)\(..\)/\1:\2:\3/')" +%s; }
echo "== Sync-Pruefung $NAME, letzte $H Stunden (seit $CUT) =="

# 1. Cron
c=$(crontab -l 2>/dev/null | grep "/$JOB")
if [ -n "$c" ]; then ok "Cron: $c"; else bad "keine Cron-Zeile fuer $JOB (crontab -l), paste-Block nochmal einfuegen"; fi

# 2. Runs in the log. Each run ends with "end rc=N ..."; rsync and ssh
# messages without a time stamp belong to the next run's end line.
if [ ! -f "$G" ]; then
  bad "kein Log $G"
  set -- 0 0 0 0 0 0 0 0 0 -
else
  awk -v c="$CUT" '
    function why(rc) {
      return rc == 2 ? "ssh-Login fehlgeschlagen" : rc == 3 ? "Push oder lokale Liste fehlgeschlagen" :
        rc == 4 ? "Pull oder Liste der Gegenseite fehlgeschlagen" : rc == 5 ? "Sicherheitsstopp (zu viele Loeschungen oder leere Seite)" :
        rc == 6 ? "State-Datei-Problem" : "unbekannt"
    }
    function add(r) { if (!(r in seen)) { seen[r] = 1; order[++n] = r } }
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_[0-9][0-9][0-9][0-9][0-9][0-9] / {
      r = $1
      if (r < c) { np = 0; next }
      for (i = 1; i <= np; i++) { err[++ne] = r "  " pend[i]; erun[ne] = r; bad_run[r] = 1; add(r) }
      np = 0
      if ($2 == "end") {
        add(r); v = $3; sub(/^rc=/, "", v); end[r] = v
        for (i = 4; i <= NF; i++) { split($i, kv, "="); sum[kv[1]] += kv[2] }
      } else if ($0 ~ /skipped: lock held|other side is syncing/) { add(r); skip[r] = 1 }
      else if (($2 == "local" || $2 == "remote") && ($3 == "recycled" || $3 == "removed")) { }
      else if ($0 ~ /no state yet/) { }
      else { err[++ne] = $0; erun[ne] = r; bad_run[r] = 1; add(r) }
      next
    }
    NF { pend[++np] = $0 }
    END {
      for (i = 1; i <= n; i++) {
        r = order[i]
        if (skip[r] && (!(r in end) || end[r] == "0")) sk++
        else if (end[r] == "0" && !bad_run[r]) { good++; last = r }
        else if (end[r] == "1") un++
        else { fail++; print "  Lauf " r ": rc=" (r in end ? end[r] : "?") " " (r in end ? why(end[r]) : "") }
      }
      # ping messages of a run that only found the other NAS away are no error
      for (i = 1; i <= ne; i++) if (end[erun[i]] != "1" && ++shown <= 20) print "  " err[i]
      if (shown > 20) print "  ... und " shown - 20 " weitere Zeilen, siehe Log"
      printf "STAT %d %d %d %d %d %d %d %d %d %s\n", good, sk, un, fail, shown,
        sum["pushed"], sum["pulled"], sum["recycled_local"], sum["recycled_remote"], last == "" ? "-" : last
    }' "$G" >"$T/runs"
  # shellcheck disable=SC2046
  set -- $(sed -n 's/^STAT //p' "$T/runs")
fi
GOOD=$1 SKIP=$2 UNREACH=$3 FAIL=$4 ERRS=$5 LAST=${10}
echo "         Laeufe: $GOOD ok, $SKIP uebersprungen (Lock), $UNREACH Gegenseite nicht erreichbar, $FAIL fehlgeschlagen"
echo "         Dateien: $6 nach $OTHER kopiert, $7 von $OTHER geholt, $8 hier und $9 dort in .sync-recycle verschoben"
if [ "$FAIL" -gt 0 ] || [ "$ERRS" -gt 0 ]; then
  bad "$FAIL fehlgeschlagene Laeufe, $ERRS Fehlerzeilen im Log:"
  grep -v '^STAT ' "$T/runs"
fi
[ "$UNREACH" -gt 0 ] && warn "$UNREACH mal $OTHER nicht per Ping erreichbar (normal, wenn der TS-216 nicht im Buero haengt)"
if [ "$LAST" = - ]; then
  if [ "$SKIP" -gt 0 ]; then warn "kein eigener Lauf mit Sync, nur uebersprungene (der $OTHER hat gerade gesynct)"
  else bad "kein erfolgreicher Lauf in den letzten $H Stunden (Cron? Log?)"; fi
else
  age=$(((NOW - $(epoch "$LAST")) / 60))
  if [ "$age" -gt "$MAXAGE" ] && [ "$SKIP" -gt 0 ]; then warn "letzter eigener Lauf vor $age Minuten ($LAST), danach nur uebersprungene (der $OTHER hat gesynct)"
  elif [ "$age" -gt "$MAXAGE" ]; then bad "letzter erfolgreicher Lauf vor $age Minuten ($LAST), erwartet hoechstens $MAXAGE"
  else ok "letzter erfolgreicher Lauf vor $age Minuten ($LAST)"; fi
fi

# 3. State: written by every good run on either NAS.
if [ -f "$S/state.local" ]; then
  age=$(((NOW - $(stat -c %Y "$S/state.local")) / 60))
  if [ "$age" -gt 90 ]; then warn "letzter Abgleich (von egal welcher Seite) vor $age Minuten"
  else ok "letzter Abgleich (von egal welcher Seite) vor $age Minuten, $(grep -c '^f' "$S/state.local") Dateien in der Liste"; fi
else
  bad "keine State-Datei $S/state.local"
fi

# 4. Lock
if [ -d "$K" ]; then
  age=$(((NOW - $(cat "$K/t" 2>/dev/null || echo 0)) / 60))
  if [ "$age" -gt 120 ]; then warn "Lock $K ist $age Minuten alt, haengt ein Lauf? Ab 12 Stunden wird er entfernt"
  else ok "ein Sync laeuft gerade (seit $age Minuten), Vergleich wird uebersprungen"; fi
fi

# 5. Dry run both ways, the same as the sync does it. Lists what would still
# be copied: >f / <f is content, .f is only owner or rights.
if [ ! -d "$K" ]; then
  echo "         vergleiche beide Shares (Trockenlauf, kann ein paar Minuten dauern) ..."
  if /usr/bin/rsync -rltgoD -inu8 --numeric-ids $EXCL -e "$SSH" "$L/" "$RHOST:$RDIR/" >"$T/push" 2>"$T/err" &&
    /usr/bin/rsync -rltgoD -inu8 --numeric-ids $EXCL -e "$SSH" "$RHOST:$RDIR/" "$L/" >"$T/pull" 2>>"$T/err"; then
    p=$(grep -c '^[<>]f' "$T/push") q=$(grep -c '^[<>]f' "$T/pull")
    a=$(cat "$T/push" "$T/pull" | grep -c '^\.f')
    if [ $((p + q)) = 0 ]; then ok "beide Shares haben dieselben Dateien und Staende"
    else
      warn "noch nicht synchron: $p Dateien neuer hier, $q neuer auf $OTHER (seit dem letzten Lauf geaendert? Nach dem naechsten Lauf nochmal pruefen)"
      grep -h '^[<>]f' "$T/push" "$T/pull" | head -10 | sed 's/^/           /'
    fi
    if [ "$a" -gt 0 ]; then
      warn "$a Dateien mit gleichem Inhalt, aber anderem Besitzer oder anderen Rechten (gleicht der naechste Lauf an):"
      cat "$T/push" "$T/pull" | grep '^\.f' | head -10 | sed 's/^/           /'
    fi
  else
    bad "Trockenlauf gegen $OTHER fehlgeschlagen:"
    head -10 "$T/err" | sed 's/^/           /'
  fi
fi

# 6. On nas-trm-u301 no file may belong to a local user (root, jbadmin) or
# group (administrators, everyone): AD users couldn't open it.
if [ "$NAME" = nas-trm-u301 ]; then
  n=$(find "$L" \( -name @Recently-Snapshot -o -name @Recycle -o -name .sync-recycle \) -prune -o \
    ! -type l \( -user 0 -o -user 1000 -o -user 1001 -o -group 0 -o -group 100 \) -print 2>/dev/null | tee "$T/owners" | wc -l)
  if [ "$n" = 0 ]; then ok "keine Datei in Data-ContentMA gehoert root, jbadmin, administrators oder everyone"
  else
    bad "$n Eintraege gehoeren root/jbadmin statt einem AD-Konto, z.B.:"
    head -5 "$T/owners" | while IFS= read -r f; do ls -lnd "$f"; done | sed 's/^/           /'
  fi
fi

echo
if [ "$BAD" -gt 0 ]; then echo "ERGEBNIS $NAME: FEHLER ($BAD Fehler, $WARN Warnungen)"; exit 1; fi
if [ "$WARN" -gt 0 ]; then echo "ERGEBNIS $NAME: OK mit $WARN Warnungen"; else echo "ERGEBNIS $NAME: OK"; fi
exit 0
