# qnap-contentma-sync

Syncs `/share/ZFS18_DATA/Data-ContentMA` on 10.0.0.1 with `/share/CACHEDEV1_DATA/Public` on nas-trm-u302, every 30 minutes from cron.

Each run pushes local changes up, then pulls from 10.0.0.1. With `rsync -u` the newer file wins. A file with the same size and mtime on both sides is skipped.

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
| 3 | push failed |
| 4 | pull failed |

Output is discarded. To test by hand:

```sh
/share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo $?
```

## Limits

- Deletes don't sync. A file deleted on one side comes back from the other.
- If both sides change the same file between runs, the newer mtime wins and the other edit is lost.
- Both NAS need correct time (NTP).
- If 10.0.0.1 blocks ICMP, remove the `ping` line.
- A run killed with `kill -9` leaves `/tmp/sync-contentma.lock` behind and blocks syncing until reboot. Remove it with `rmdir`.
- After a firmware update, check that the line is still in `/etc/config/crontab`.
