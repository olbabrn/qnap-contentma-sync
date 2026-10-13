#!/bin/sh
# Two-way sync between this QNAP and 10.0.0.1 (Data-ContentMA).
# nas-trm-u301 runs the same script the other way round through
# sync-contentma-u301.sh, so either side can sync when the other is down.
#
# Deletes are tracked with a state file: the list of entries both sides had
# after the last good run. An entry that was in that list, is now gone on one
# side, and is unchanged on the other side was deleted on purpose. It is moved
# into .sync-recycle/<run>/ on the other side instead of being copied back.
# Then push, then pull, as before.
#
# Both ends run as admin with a key used only by this sync, so every file can
# be read and owners are kept as numeric IDs. nas-trm-u301 is in the AD
# domain: a file that arrives there with a non-AD owner (marketing's files on
# the TS-216 are root's) is given to $OWNER with group read and write.
D=$(cd "$(dirname "$0")" && pwd)
KEY=${SYNC_KEY:-$D/ssh/id_ed25519}
SSH=${SYNC_SSH:-"ssh -i $KEY -o BatchMode=yes -o ConnectTimeout=10 -o UserKnownHostsFile=$D/ssh/known_hosts -o StrictHostKeyChecking=yes"}
RSYNC=${SYNC_RSYNC:-/usr/bin/rsync}
RHOST=${SYNC_RHOST:-admin@10.0.0.1}
RDIR=${SYNC_RDIR:-/share/ZFS18_DATA/Data-ContentMA}
L=${SYNC_LDIR:-/share/CACHEDEV1_DATA/Public}
# State folder here, and the other side's one.
S=${SYNC_STATE:-$D/state}
RS=${SYNC_RSTATE-/share/ZFS18_DATA/scripts/state}
PING=${SYNC_PING-10.0.0.1}
# Which side is nas-trm-u301 (remote, local or none), and the AD owner to use.
FIX=${SYNC_FIX_OWNER-remote}
OWNER=${SYNC_OWNER:-10022127:10000514}
AD_MIN=10000001
# More file deletes than this in one run stops the run (exit 5).
MAX_DELETE=${SYNC_MAX_DELETE:-1000}
BIN=.sync-recycle
R=$RHOST:$RDIR/
# QNAP's own folders (recycle bin, snapshots, thumbnails, upload cache) and
# Office lock files (~$name), which only mean "open on this NAS".
EXCL="--exclude=/$BIN/ --exclude=/@Recycle/ --exclude=/@Recently-Snapshot/ --exclude=/.@upload_cache/ --exclude=.@__thumb/ --exclude=.streams/ --exclude=~\$*"
RUN=$(date +%Y-%m-%d_%H%M%S)
T=$S/tmp

mkdir -p "$T" || exit 6
# Keep the log to the last 14 days and at most 10 MB.
G=$S/sync.log
if [ -f "$G" ]; then
  CUT=$(date -d "@$(($(date +%s) - 14 * 86400))" +%Y-%m-%d 2>/dev/null)
  [ -n "$CUT" ] && awk -v c="$CUT" 'k || (/^[0-9][0-9][0-9][0-9]-/ && substr($0, 1, 10) >= c) { k = 1; print }' "$G" >"$T/log" && cat "$T/log" >"$G"
  [ "$(wc -c <"$G")" -gt 10000000 ] && tail -c 10000000 "$G" | sed 1d >"$T/log" && cat "$T/log" >"$G"
fi
exec >>"$G" 2>&1
log() { echo "$RUN $*"; }
# Every run that gets the lock ends with one "end rc=..." line, so
# check-sync.sh can count runs and exit codes.
rm -f "$T/pushed" "$T/pulled" "$T/pushed.i" "$T/pulled.i"
nl=0; nr=0
files() { { grep '^[<>]f' "$1" 2>/dev/null || :; } | wc -l | tr -d ' '; }
fin() {
  r=$?
  log "end rc=$r pushed=$(files "$T/pushed.i") pulled=$(files "$T/pulled.i") recycled_local=$nl recycled_remote=$nr"
}

# The lock is held on both NAS, so the two scripts never run at once. A lock
# older than 12 hours is left over from a killed run or a pulled cable.
K=${SYNC_LOCK:-/tmp/sync-contentma.lock}
LOCK="l=$K; "'n=$(date +%s)
if ! mkdir $l 2>/dev/null; then
  t=$(cat $l/t 2>/dev/null || echo 0)
  [ $((n - t)) -gt 43200 ] || exit 1
  rm -rf $l; mkdir $l || exit 1
fi
echo $n >$l/t'
UNLOCK="rm -rf $K"
sh -c "$LOCK" || { log "skipped: lock held, a run is going on here or from the other NAS"; exit 0; }
trap 'fin; sh -c "$UNLOCK"' EXIT
if [ -n "$PING" ]; then ping -c1 -W3 "$PING" >/dev/null || exit 1; fi
$SSH "$RHOST" true || { log "ssh login failed"; exit 2; }
$SSH "$RHOST" "$LOCK" || { log "other side is syncing"; exit 0; }
trap 'fin; $SSH "$RHOST" "$UNLOCK"; sh -c "$UNLOCK"' EXIT

# The other side's state is newer if it ran last. Use it.
if [ -n "$RS" ]; then
  $RSYNC -tq -e "$SSH" "$RHOST:$RS/state.local" "$RHOST:$RS/state.remote" "$T/" 2>/dev/null &&
  { [ ! -f "$S/state.remote" ] || [ "$T/state.local" -nt "$S/state.remote" ]; } &&
  mv "$T/state.local" "$S/state.remote" && mv "$T/state.remote" "$S/state.local"
fi

# Copy like -a but without -p: rights (and the ACLs QTS and Windows keep in
# them) stay as each NAS has them. Existing files keep their rights when
# updated; a new file gets the sender's rights plus group read and write,
# without rights for others (umask 007 on both ends).
COPY="-rltgoDu -8 --chmod=Dug+rwx,Fug+rw --numeric-ids"
umask 007

# list <src> <out>: one line per entry, "type<TAB>size<TAB>mtime<TAB>path".
# -8 here and below: rsync writes names with umlauts as they are, not as
# \#303\#244, so the recycle and owner scripts find the files.
list() {
  $RSYNC -r -8 --list-only $EXCL -e "$SSH" "$1" >"$T/raw" || return 1
  awk '{
    t = substr($1, 1, 1); s = $2; gsub(",", "", s); m = $3 " " $4
    p = $0; sub(/^[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ /, "", p)
    if (p == ".") next
    if (t == "d") print "d\t-\t-\t" p
    else if (t == "-") print "f\t" s "\t" m "\t" p
  }' "$T/raw" | sort >"$2"
}

# recycle <base> <list>: prints a sh script that moves each listed file of
# <base> into the recycle folder, then removes listed dirs that are now empty.
recycle() {
  echo "base='$1'; bin='$1/$BIN/$RUN'"
  cat <<'EOF'
tab=$(printf '\t')
while IFS= read -r e; do
  t=${e%%"$tab"*}; p=${e#*"$tab"}
  if [ "$t" = f ]; then
    [ -f "$base/$p" ] || continue
    mkdir -p "$bin/$(dirname "$p")" && mv "$base/$p" "$bin/$p" && echo "recycled $p"
  else
    rmdir "$base/$p" 2>/dev/null && echo "removed empty dir $p"
  fi
done <<'__SYNC_EOF__'
EOF
  sort -r "$2" | cut -f1,4-
  echo __SYNC_EOF__
}

# fixown <base> <list>: prints a sh script that gives each listed entry of
# <base> with a non-AD owner or group to $OWNER. Rights stay as they are.
fixown() {
  echo "base='$1'; own='$OWNER'; min=$AD_MIN"
  cat <<'EOF'
while IFS= read -r p; do
  f="$base/${p%/}"
  [ -e "$f" ] && [ ! -L "$f" ] || continue
  [ "$(stat -c %u "$f")" -ge "$min" ] && [ "$(stat -c %g "$f")" -ge "$min" ] && continue
  chown "$own" "$f"
done <<'__SYNC_EOF__'
EOF
  cat "$2"
  echo __SYNC_EOF__
}

list "$L/" "$T/local" || { log "local listing failed"; exit 3; }
list "$R" "$T/remote" || { log "remote listing failed"; exit 4; }

if [ -s "$S/state.local" ] && [ -s "$S/state.remote" ]; then
  # Gone here but unchanged there: deleted here, so recycle it there.
  : >"$T/del_remote"; : >"$T/del_local"
  awk -F'\t' -v dr="$T/del_remote" -v dl="$T/del_local" '
    FILENAME == ARGV[1] { sl[$4] = $1 FS $2 FS $3; next }
    FILENAME == ARGV[2] { sr[$4] = $1 FS $2 FS $3; next }
    FILENAME == ARGV[3] { lo[$4] = $1 FS $2 FS $3; next }
    { re[$4] = $1 FS $2 FS $3 }
    END {
      for (p in sl) {
        if (!(p in sr)) continue
        if (!(p in lo) && (p in re) && re[p] == sr[p]) print re[p] FS p > dr
        else if (!(p in re) && (p in lo) && lo[p] == sl[p]) print lo[p] FS p > dl
      }
    }' "$S/state.local" "$S/state.remote" "$T/local" "$T/remote" || { log "delete check failed"; exit 6; }
  nl=$(grep -c '^f' "$T/del_local"); nr=$(grep -c '^f' "$T/del_remote")
  # An empty side is more likely an unmounted share than a real delete-all.
  if grep -q '^f' "$S/state.local" && { ! grep -q '^f' "$T/local" || ! grep -q '^f' "$T/remote"; }; then
    log "stopped: one side has no files"
    exit 5
  fi
  if [ $((nl + nr)) -gt "$MAX_DELETE" ] && [ -z "$SYNC_ALLOW_MASS_DELETE" ]; then
    log "stopped: would recycle $nl local and $nr remote files (limit $MAX_DELETE)"
    exit 5
  fi
  if [ -s "$T/del_remote" ]; then
    recycle "$RDIR" "$T/del_remote" | $SSH "$RHOST" sh -s | sed "s|^|$RUN remote |"
  fi
  if [ -s "$T/del_local" ]; then
    recycle "$L" "$T/del_local" | sh -s | sed "s|^|$RUN local |"
  fi
else
  log "no state yet, deletes are not synced this run"
fi

# Push first so local edits reach the source before the pull can overwrite them.
# A file either copy overwrites is kept in the recycle folder on its side.
# This saves a file copied in with an old date while the other side has a
# newer version. Owners on nas-trm-u301 are fixed even after a partial copy,
# since the next run won't copy those files again. %i makes rsync also list
# files it only gave another owner: the owner from the other side (say a
# local user on the TS-216) would otherwise stay on nas-trm-u301 unfixed.
$RSYNC $COPY --rsync-path="umask 007; rsync" --partial $EXCL --backup --backup-dir="$BIN/$RUN" --out-format='%i %n' -e "$SSH" "$L/" "$R" >"$T/pushed.i"
rc=$?
cut -c13- "$T/pushed.i" >"$T/pushed"
# grouprw <base> <list>: prints a sh script that gives the group read and
# write (folders also x) on each listed entry of <base> that lacks it. Run
# on the TS-216 only: a file marketing made there comes back with the AD
# owner, and marketing then gets in through the group 10000514.
grouprw() {
  echo "base='$1'"
  cat <<'EOF'
while IFS= read -r p; do
  f="$base/${p%/}"
  [ -e "$f" ] && [ ! -L "$f" ] || continue
  g=$(stat -c %A "$f" | cut -c5-7)
  if [ -d "$f" ]; then [ "$g" = rwx ] || chmod g+rwx "$f"
  else case $g in rw?) ;; *) chmod g+rw "$f" ;; esac; fi
done <<'__SYNC_EOF__'
EOF
  cat "$2"
  echo __SYNC_EOF__
}

[ -s "$T/pushed" ] && case $FIX in
  remote) fixown "$RDIR" "$T/pushed" | $SSH "$RHOST" sh -s ;;
  # A local user's file here went out as it is; give it the AD owner here too.
  # The TS-216 gets that owner on its next run.
  local) fixown "$L" "$T/pushed" | sh -s; grouprw "$RDIR" "$T/pushed" | $SSH "$RHOST" sh -s ;;
esac
[ $rc = 0 ] || { log "push failed"; exit 3; }
$RSYNC $COPY --rsync-path="umask 007; rsync" --partial $EXCL --backup --backup-dir="$L/$BIN/$RUN" --out-format='%i %n' -e "$SSH" "$R" "$L/" >"$T/pulled.i"
rc=$?
cut -c13- "$T/pulled.i" >"$T/pulled"
[ -s "$T/pulled" ] && case $FIX in
  local) fixown "$L" "$T/pulled" | sh -s ;;
  remote) grouprw "$L" "$T/pulled" | sh -s ;;
esac
[ $rc = 0 ] || { log "pull failed"; exit 4; }

# New state: what both sides have now.
: >"$T/state.local"; : >"$T/state.remote"
list "$L/" "$T/local" && list "$R" "$T/remote" || { log "listing after sync failed"; exit 4; }
awk -F'\t' -v fl="$T/state.local" -v fr="$T/state.remote" '
  FILENAME == ARGV[1] { lo[$4] = $0; next }
  ($4 in lo) && substr(lo[$4], 1, 1) == $1 { print lo[$4] > fl; print > fr }
' "$T/local" "$T/remote" || { log "state update failed"; exit 6; }
mv "$T/state.local" "$S/state.local" && mv "$T/state.remote" "$S/state.remote"
# Give the other side the same state, with local and remote swapped.
if [ -n "$RS" ]; then
  mkdir -p "$T/peer" && cp -p "$S/state.local" "$T/peer/state.remote" && cp -p "$S/state.remote" "$T/peer/state.local" &&
  $SSH "$RHOST" "mkdir -p $RS/tmp" &&
  $RSYNC -tq -e "$SSH" "$T/peer/state.local" "$T/peer/state.remote" "$RHOST:$RS/tmp/" &&
  $SSH "$RHOST" "cd $RS && mv tmp/state.local state.local && mv tmp/state.remote state.remote" ||
  log "could not copy state to the other side"
fi
