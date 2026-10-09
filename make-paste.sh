#!/bin/sh
# Writes paste-ts216.txt and paste-u301.txt: blocks to paste into an ssh
# session as admin on each NAS. They write the scripts and run install.sh.
cd "$(dirname "$0")" || exit 1
block() { # dir files...
  d=$1; shift
  echo "set +H 2>/dev/null; D=$d; mkdir -p \$D"
  for f in "$@"; do
    # Write next to it and rename, so a sync that is running keeps its old copy.
    echo "cat >\$D/$f.new <<'__SYNC_SCRIPT__'"
    cat "$f"
    echo "__SYNC_SCRIPT__"
    echo "mv -f \$D/$f.new \$D/$f"
  done
  echo "sh \$D/install.sh"
}
block /share/CACHEDEV1_DATA/scripts sync-contentma.sh check-sync.sh synctest.sh install.sh >paste-ts216.txt
block /share/ZFS18_DATA/scripts sync-contentma.sh sync-contentma-u301.sh check-sync.sh install.sh >paste-u301.txt
