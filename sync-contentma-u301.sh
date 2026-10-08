#!/bin/sh
# Runs sync-contentma.sh on nas-trm-u301, the other way round: here is
# Data-ContentMA, the other side is the TS-216 (nas-trm-u302) at 10.0.0.101.
export SYNC_RHOST=admin@10.0.0.101
export SYNC_PING=10.0.0.101
export SYNC_LDIR=/share/ZFS18_DATA/Data-ContentMA
export SYNC_RDIR=/share/CACHEDEV1_DATA/Public
export SYNC_RSTATE=/share/CACHEDEV1_DATA/scripts/state
export SYNC_FIX_OWNER=local
exec /bin/sh "$(dirname "$0")/sync-contentma.sh"
