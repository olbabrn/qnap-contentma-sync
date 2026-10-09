#!/bin/sh
# vgl-seite.sh <share>, paths on stdin: one line per path with
# path|state|md5|size|mtime|uid:gid (names)|mode|copies in .sync-recycle
b=$1
while IFS= read -r p; do
  f="$b/$p"
  if [ -f "$f" ]; then
    st=Datei m=$(md5sum <"$f" | cut -c1-32) z="$(stat -c %s "$f")|$(stat -c %y "$f" | cut -c1-16)"
  elif [ -d "$f" ]; then
    st=Ordner m="$(find "$f" -type f | wc -l) Dateien" z="|"
  else
    st=fehlt m=- z="|"
  fi
  [ "$st" = fehlt ] && o="|" || o="$(stat -c '%u:%g (%U:%G)|%a' "$f")"
  r=$(ls -d "$b"/.sync-recycle/*/"$p" 2>/dev/null | sed "s|^$b/.sync-recycle/||; s|/.*||" | tr '\n' ' ')
  echo "$p|$st|$m|$z|$o|$r"
done
