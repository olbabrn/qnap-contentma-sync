# qnap-contentma-sync

Syncs `/share/ZFS18_DATA/Data-ContentMA` on 10.0.0.1 with `/share/CACHEDEV1_DATA/Public` on nas-trm-u302, every 30 minutes from cron.

Each run pushes local changes up, then pulls from 10.0.0.1. With `rsync -u` the newer file wins. A file with the same size and mtime on both sides is skipped.

## Deletes

After each good run the script saves what both sides have in `/share/CACHEDEV1_DATA/.sync-contentma/state.local` and `state.remote`. On the next run, a file that was in that list, is now missing on one side, and is unchanged on the other side counts as deleted. It is moved to `.sync-recycle/<date_time>/` in the share root on the other side, keeping its folder path. Folders that become empty that way are removed.

So a file deleted on the TS-216 while it was away is moved to the recycle folder on 10.0.0.1 when it is back, and the other way round.

- If the other side changed the file since the last run, the change wins and the file comes back.
- The first run after install only builds the list. Deletes start syncing from the second run.
- When the pull replaces a file on the TS-216 with a newer one from 10.0.0.1, the old TS-216 copy is kept in `.sync-recycle/<date_time>/` on the TS-216 too. That catches a file copied in from the laptop with an old date while 10.0.0.1 has a newer version: rsync sees it as older, so it is not pushed, and the pull replaces it. Every file updated from the office ends up there once, so empty the folder from time to time.
- `.sync-recycle` and `@Recycle` are not synced. Empty `.sync-recycle` by hand when you no longer need it.
- More than 1000 file deletes in one run, or one side with no files at all, stops the run with exit code 5 and syncs nothing. Check that both shares are mounted. To let a large delete through once, run `SYNC_ALLOW_MASS_DELETE=1 /share/CACHEDEV1_DATA/scripts/sync-contentma.sh`.
- To start over, delete `state.local` and `state.remote`. The next run then works like the first one.

The log is `/share/CACHEDEV1_DATA/.sync-contentma/sync.log`. It lists every recycled file and why a run stopped.

## Install

As admin on the QNAP:

```sh
mkdir -p /share/CACHEDEV1_DATA/scripts
cp sync-contentma.sh /share/CACHEDEV1_DATA/scripts/
chmod 755 /share/CACHEDEV1_DATA/scripts/sync-contentma.sh
cat crontab.example >> /etc/config/crontab
crontab /etc/config/crontab && /etc/init.d/crond.sh restart
```

Use `/etc/config/crontab`. Entries added with `crontab -e` are gone after a reboot.

The script logs in as `jbadmin` with that user's existing key from `/share/homes/jbadmin/.ssh`.

## Exit codes

| Code | Meaning |
|------|---------|
| 0 | OK, or previous run still active |
| 1 | 10.0.0.1 doesn't answer ping |
| 2 | ssh login failed |
| 3 | push failed, or local listing failed |
| 4 | pull failed, or remote listing failed |
| 5 | stopped before deleting too much (see Deletes) |
| 6 | state folder or state file problem |

To test by hand:

```sh
/share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo $?
```

## Limits

- A file deleted on one side and changed on the other comes back.
- Symlinks are copied but deletes of symlinks don't sync.
- If both sides change the same file between runs, the newer mtime wins and the other edit is lost.
- Both NAS need correct time (NTP).
- If 10.0.0.1 blocks ICMP, remove the `ping` line.
- A run killed with `kill -9` leaves `/tmp/sync-contentma.lock` behind and blocks syncing until reboot. Remove it with `rmdir`.
- After a firmware update, check that the line is still in `/etc/config/crontab`.
