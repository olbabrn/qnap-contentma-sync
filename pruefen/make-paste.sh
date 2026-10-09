#!/bin/sh
# Writes paste-pruefen-ts216.txt: paste it as admin on the TS-216. It only
# writes these read-only check scripts next to the sync, nothing else.
cd "$(dirname "$0")" || exit 1
{
  echo "set +H 2>/dev/null; D=/share/CACHEDEV1_DATA/scripts"
  for f in nachtcheck.sh nacht-seite.sh vergleich.sh vgl-seite.sh; do
    echo "cat >\$D/$f <<'__SYNC_SCRIPT__'"
    cat "$f"
    echo "__SYNC_SCRIPT__"
  done
  echo "chmod 755 \$D/nachtcheck.sh \$D/nacht-seite.sh \$D/vergleich.sh \$D/vgl-seite.sh && echo 'Pruef-Skripte installiert'"
} >paste-pruefen-ts216.txt
