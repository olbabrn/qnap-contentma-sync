#!/bin/sh
# Two-way sync between this QNAP and 10.0.0.1 (Data-ContentMA).
# Push first so local edits reach the source before the pull can overwrite them.
H=$(eval echo ~jbadmin)
for k in id_ed25519 id_ecdsa id_rsa; do [ -f "$H/.ssh/$k" ] && KEY="$H/.ssh/$k" && break; done
SSH="ssh -i $KEY -o BatchMode=yes -o ConnectTimeout=10 -o UserKnownHostsFile=$H/.ssh/known_hosts -o StrictHostKeyChecking=yes"
R=jbadmin@10.0.0.1:/share/ZFS18_DATA/Data-ContentMA/
L=/share/CACHEDEV1_DATA/Public/
exec >/dev/null 2>&1
mkdir /tmp/sync-contentma.lock || exit 0
trap 'rmdir /tmp/sync-contentma.lock' EXIT
ping -c1 -W3 10.0.0.1 || exit 1
$SSH jbadmin@10.0.0.1 true || exit 2
/usr/bin/rsync -aquz --partial -e "$SSH" "$L" "$R" || exit 3
/usr/bin/rsync -aquz --partial -e "$SSH" "$R" "$L" || exit 4
