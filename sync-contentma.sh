#!/bin/sh
# Two-way sync between this QNAP and 10.0.0.1 (Data-ContentMA).
#
# Deletes are tracked with a state file: the list of entries both sides had
# after the last good run. An entry that was in that list, is now gone on one
# side, and is unchanged on the other side was deleted on purpose. It is moved
# into .sync-recycle/<run>/ on the other side instead of being copied back.
# Then push, then pull, as before.
H=$(eval echo ~jbadmin)
for k in id_ed25519 id_ecdsa id_rsa; do [ -f "$H/.ssh/$k" ] && KEY="$H/.ssh/$k" && break; done
SSH=${SYNC_SSH:-"ssh -i $KEY -o BatchMode=yes -o ConnectTimeout=10 -o UserKnownHostsFile=$H/.ssh/known_hosts -o StrictHostKeyChecking=yes"}
RSYNC=${SYNC_RSYNC:-/usr/bin/rsync}
RHOST=${SYNC_RHOST:-jbadmin@10.0.0.1}
RDIR=${SYNC_RDIR:-/share/ZFS18_DATA/Data-ContentMA}
L=${SYNC_LDIR:-/share/CACHEDEV1_DATA/Public}
S=${SYNC_STATE:-/share/CACHEDEV1_DATA/.sync-contentma}
PING=${SYNC_PING-10.0.0.1}
# More file deletes than this in one run stops the run (exit 5).
MAX_DELETE=${SYNC_MAX_DELETE:-1000}
BIN=.sync-recycle
R=$RHOST:$RDIR/
EXCL="--exclude=/$BIN/ --exclude=/@Recycle/"
RUN=$(date +%Y-%m-%d_%H%M%S)
T=$S/tmp

mkdir -p "$T" || exit 6
exec >>"$S/sync.log" 2>&1
log() { echo "$RUN $*"; }
mkdir /tmp/sync-contentma.lock 2>/dev/null || exit 0
trap 'rmdir /tmp/sync-contentma.lock' EXIT
if [ -n "$PING" ]; then ping -c1 -W3 "$PING" >/dev/null || exit 1; fi
$SSH "$RHOST" true || { log "ssh login failed"; exit 2; }

# list <src> <out>: one line per entry, "type<TAB>size<TAB>mtime<TAB>path".
list() {
	$RSYNC -r --list-only $EXCL -e "$SSH" "$1" >"$T/raw" || return 1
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
while IFS= read -r e; do
	t=${e%%	*}; p=${e#*	}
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
$RSYNC -aqu --partial $EXCL -e "$SSH" "$L/" "$R" || { log "push failed"; exit 3; }
# A local file the pull overwrites is kept in the recycle folder. This saves a
# file copied in with an old date while the other side has a newer version.
$RSYNC -aqu --partial $EXCL --backup --backup-dir="$L/$BIN/$RUN" -e "$SSH" "$R" "$L/" || { log "pull failed"; exit 4; }

# New state: what both sides have now.
: >"$T/state.local"; : >"$T/state.remote"
list "$L/" "$T/local" && list "$R" "$T/remote" || { log "listing after sync failed"; exit 4; }
awk -F'\t' -v fl="$T/state.local" -v fr="$T/state.remote" '
	FILENAME == ARGV[1] { lo[$4] = $0; next }
	($4 in lo) && substr(lo[$4], 1, 1) == $1 { print lo[$4] > fl; print > fr }
' "$T/local" "$T/remote" || { log "state update failed"; exit 6; }
mv "$T/state.local" "$S/state.local" && mv "$T/state.remote" "$S/state.remote"
tail -n 5000 "$S/sync.log" >"$T/log" && cat "$T/log" >"$S/sync.log"
