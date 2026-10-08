# qnap-contentma-sync

Syncs `/share/ZFS18_DATA/Data-ContentMA` on nas-trm-u301 (10.0.0.1) with `/share/CACHEDEV1_DATA/Public` on the TS-216 nas-trm-u302 (10.0.0.101).

Both NAS run the sync. The TS-216 runs `sync-contentma.sh` every 30 minutes. nas-trm-u301 runs `sync-contentma-u301.sh` every 8 hours, which is the same script with the two sides swapped. If one NAS has a broken cron or a dead script, the other one still syncs.

Each run pushes local changes to the other side, then pulls. With `rsync -u` the newer file wins. A file with the same size and mtime on both sides is skipped.

## Deletes

After each good run the script saves what both sides have in `~jbadmin/.sync-contentma/state.local` and `state.remote`, and copies the same list (swapped) to the other NAS. Whichever NAS runs next starts from the newest list. On the next run, a file that was in that list, is now missing on one side, and is unchanged on the other side counts as deleted. It is moved to `.sync-recycle/<date_time>/` in the share root on the other side, keeping its folder path. Folders that become empty that way are removed.

So a file deleted on the TS-216 while it was away is moved to the recycle folder on 10.0.0.1 when it is back, and the other way round.

- If the other side changed the file since the last run, the change wins and the file comes back.
- The first run after install only builds the list. Deletes start syncing from the second run.
- When a sync replaces a file with a newer one from the other side, the old copy is kept in `.sync-recycle/<date_time>/` on its own side. That catches a file copied in from the laptop with an old date while the other NAS has a newer version: rsync sees it as older and replaces it. Every updated file ends up there once, so empty the folder from time to time.
- `.sync-recycle` and `@Recycle` are not synced. Empty `.sync-recycle` by hand when you no longer need it.
- More than 1000 file deletes in one run, or one side with no files at all, stops the run with exit code 5 and syncs nothing. Check that both shares are mounted. To let a large delete through once, run `SYNC_ALLOW_MASS_DELETE=1 /share/CACHEDEV1_DATA/scripts/sync-contentma.sh`.
- To start over, delete `state.local` and `state.remote` on both NAS. The next run then works like the first one.

The log is `~jbadmin/.sync-contentma/sync.log` on each NAS. It lists every recycled file and why a run stopped. `local` lines are files on that NAS, `remote` lines are files on the other one.

## Lock

A run holds `/tmp/sync-contentma.lock` on both NAS, so the two scripts never sync at the same time. A run that finds the lock exits with 0 and logs `other side is syncing`. A lock older than 12 hours is treated as left over (a killed run, or the cable pulled during a sync) and removed.

## Rollout

Do this with both NAS in the office and the 10.0.0.x cable plugged in. Log in to each NAS with ssh as `admin`, since cron and `/etc/config/crontab` need admin. The sync itself logs in to the other NAS as `jbadmin` with that user's key in `~jbadmin/.ssh`.

1. **TS-216 (nas-trm-u302), as admin.** Copy the files over first, for example with `scp sync-contentma.sh crontab.example admin@192.168.16.188:/share/CACHEDEV1_DATA/` from a checkout of this repo. Then:

   ```sh
   mkdir -p /share/CACHEDEV1_DATA/scripts
   mv /share/CACHEDEV1_DATA/sync-contentma.sh /share/CACHEDEV1_DATA/scripts/
   chmod 755 /share/CACHEDEV1_DATA/scripts/sync-contentma.sh
   ```

2. **TS-216 test run.** Comment out the old cron line in `/etc/config/crontab` if an older version is already installed. Then run it twice by hand. The first run builds the file list, the second one should change nothing:

   ```sh
   /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo $?
   /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo $?
   tail ~jbadmin/.sync-contentma/sync.log
   ```

   Both should print 0.

3. **TS-216 cron.** Add the line from `crontab.example` (or uncomment the old one, the path is the same):

   ```sh
   cat /share/CACHEDEV1_DATA/crontab.example >> /etc/config/crontab
   crontab /etc/config/crontab && /etc/init.d/crond.sh restart
   ```

4. **Key from nas-trm-u301 to the TS-216.** As admin on nas-trm-u301, check that jbadmin has a key, then add it to jbadmin on the TS-216 the same way it was done the other way round, and accept the TS-216's host key once:

   ```sh
   ls ~jbadmin/.ssh/id_*
   cat ~jbadmin/.ssh/id_ed25519.pub   # or id_ecdsa.pub / id_rsa.pub
   # append that line to ~jbadmin/.ssh/authorized_keys on the TS-216, then:
   sudo -u jbadmin ssh jbadmin@10.0.0.101 true
   ```

   The last command must return without asking for a password. If `sudo` is missing, use `su jbadmin -c 'ssh jbadmin@10.0.0.101 true'`. On QNAP, ssh logins only work for users in the administrators group.

5. **nas-trm-u301, as admin.** Copy `sync-contentma.sh`, `sync-contentma-u301.sh` and `crontab-u301.example` to `/share/ZFS18_DATA/`. Check with `ls -d /share/ZFS18_DATA` that the path exists; if your scripts live elsewhere, change the path in `crontab-u301.example`. Both scripts must sit in the same folder. Then:

   ```sh
   mkdir -p /share/ZFS18_DATA/scripts
   mv /share/ZFS18_DATA/sync-contentma*.sh /share/ZFS18_DATA/scripts/
   chmod 755 /share/ZFS18_DATA/scripts/sync-contentma*.sh
   /share/ZFS18_DATA/scripts/sync-contentma-u301.sh; echo $?
   tail ~jbadmin/.sync-contentma/sync.log
   cat /share/ZFS18_DATA/crontab-u301.example >> /etc/config/crontab
   crontab /etc/config/crontab && /etc/init.d/crond.sh restart
   ```

6. **Check after a day.** On both NAS, `tail ~jbadmin/.sync-contentma/sync.log` should show no `failed` or `stopped` lines.

Use `/etc/config/crontab`. Entries added with `crontab -e` are gone after a reboot.

## Exit codes

| Code | Meaning |
|------|---------|
| 0 | OK, or a sync is already running on either NAS |
| 1 | the other NAS doesn't answer ping |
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
- If the other NAS blocks ICMP, remove the `ping` line.
- A run killed with `kill -9` leaves `/tmp/sync-contentma.lock` behind for up to 12 hours. Remove it with `rm -r /tmp/sync-contentma.lock` to sync sooner.
- After a firmware update, check that the line is still in `/etc/config/crontab`.
