# qnap-contentma-sync

Syncs `/share/ZFS18_DATA/Data-ContentMA` on nas-trm-u301 (10.0.0.1) with `/share/CACHEDEV1_DATA/Public` on the TS-216 nas-trm-u302 (10.0.0.101).

Both NAS run the sync. The TS-216 runs `sync-contentma.sh` every 30 minutes. nas-trm-u301 runs `sync-contentma-u301.sh` every 8 hours at :15 (so it doesn't start together with the TS-216), which is the same script with the two sides swapped. If one NAS has a broken cron or a dead script, the other one still syncs.

Each run pushes local changes to the other side, then pulls. With `rsync -u` the newer file wins. A file with the same size and mtime on both sides is skipped.

## Deletes

After each good run the script saves what both sides have in `scripts/state/state.local` and `state.remote`, and copies the same list (swapped) to the other NAS. Whichever NAS runs next starts from the newest list. On the next run, a file that was in that list, is now missing on one side, and is unchanged on the other side counts as deleted. It is moved to `.sync-recycle/<date_time>/` in the share root on the other side, keeping its folder path. Folders that become empty that way are removed.

So a file deleted on the TS-216 while it was away is moved to the recycle folder on 10.0.0.1 when it is back, and the other way round.

- If the other side changed the file since the last run, the change wins and the file comes back.
- The first run after install only builds the list. Deletes start syncing from the second run.
- When a sync replaces a file with a newer one from the other side, the old copy is kept in `.sync-recycle/<date_time>/` on its own side. That catches a file copied in from the laptop with an old date while the other NAS has a newer version: rsync sees it as older and replaces it. Every updated file ends up there once, so empty the folder from time to time.
- `.sync-recycle` and `@Recycle` are not synced. Empty `.sync-recycle` by hand when you no longer need it.
- More than 1000 file deletes in one run, or one side with no files at all, stops the run with exit code 5 and syncs nothing. Check that both shares are mounted. To let a large delete through once, run `SYNC_ALLOW_MASS_DELETE=1 /share/CACHEDEV1_DATA/scripts/sync-contentma.sh`.
- To start over, delete `state.local` and `state.remote` on both NAS. The next run then works like the first one.

The log is `scripts/state/sync.log` on each NAS (`/share/CACHEDEV1_DATA/scripts` on the TS-216, `/share/ZFS18_DATA/scripts` on nas-trm-u301). It keeps the last 14 days and at most 10 MB. It lists every recycled file and why a run stopped, and each run ends with a line like `end rc=0 pushed=3 pulled=1 recycled_local=0 recycled_remote=0`. `local` lines are files on that NAS, `remote` lines are files on the other one.

## Logins and owners

Each NAS logs in to the other as `admin` with its own key in `scripts/ssh/`, accepted there only from 10.0.0.x. Owner IDs are copied as numbers. nas-trm-u301 is in the AD domain JBNET; a file that arrives there owned by a non-AD user (marketing's files on the TS-216 belong to root) is given to `10022127:10000514` (svc-contentma-sync / Domänen-Benutzer) with group read and write, so AD users can open it.

## Lock

A run holds `/tmp/sync-contentma.lock` on both NAS, so the two scripts never sync at the same time. A run that finds the lock exits with 0 and logs `other side is syncing`. A lock older than 12 hours is treated as left over (a killed run, or the cable pulled during a sync) and removed.

## Rollout and updates

Everything goes in over ssh as `admin`. Do it with both NAS in the office and the 10.0.0.x cable plugged in.

1. **TS-216.** `ssh admin@192.168.16.188`, then paste all of `paste-ts216.txt`. It writes the script to `/share/CACHEDEV1_DATA/scripts` and sets the cron line (every 30 minutes) in `/etc/config/crontab`.
2. **nas-trm-u301.** `ssh admin@192.168.16.221`, then paste all of `paste-u301.txt`. It writes both scripts to `/share/ZFS18_DATA/scripts` and sets the cron line (every 8 hours).
3. **Keys.** Each paste ends by printing two lines. Paste them on the other NAS as admin: they let this NAS's sync key log in there as admin, only from the 10.0.0.x link. Then run the printed `ssh ... true` once on this NAS, answer yes, and check it prints 0.

4. **First run**, by hand on the TS-216: `/share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo $?`, then `tail /share/CACHEDEV1_DATA/scripts/state/sync.log`. It prints 0 and builds the file list. Deletes sync from the next run on.

To update later, paste the new `paste-*.txt` again. `install.sh` replaces the old sync line in `/etc/config/crontab` and keeps everything else; the previous file is saved as `/etc/config/crontab.bak`. After a firmware update, check with `crontab -l | grep sync-contentma`, and paste again if the line is gone.

`make-paste.sh` rebuilds both paste files from the scripts in this repo.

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

## Checking

`check-sync.sh [hours]` on either NAS reads the last hours of the log (default 12) and prints OK, WARNUNG or FEHLER for: the cron line, runs and their exit codes, rsync errors, the age of the last good run and of the state, a stale lock, and an rsync dry run in both directions that lists what is still not the same on both shares. On nas-trm-u301 it also looks for files owned by root or jbadmin. Exit code 1 means FEHLER.

`pruefen/` holds read-only checks run from the TS-216 for both NAS: `nachtcheck.sh [hours]` reports what the sync did (cron, state age, log, recycle folders, changed files, AD owners on nas-trm-u301, dry run) and `vergleich.sh <path>...` shows paths side by side with checksum, owner and recycle copies. `pruefen/PRUEFEN.md` (German) has the steps and SMB test cases from a user PC; paste `pruefen/paste-pruefen-ts216.txt` to install them.

## Limits

- A file deleted on one side and changed on the other comes back.
- Symlinks are copied but deletes of symlinks don't sync.
- Rights (modes) are not synced, only owners: QTS and Windows ACLs on each NAS keep their own. New files get group read and write on the other side, and on the TS-216 a file that comes back with the AD owner gets group read and write so marketing (in a local group 10000514) keeps access.
- Office lock files (`~$name`) are not synced: they only say a file is open on that NAS.
- If both sides change the same file between runs, the newer mtime wins and the other edit is lost.
- Both NAS need correct time (NTP).
- If the other NAS blocks ICMP, remove the `ping` line.
- A run killed with `kill -9` leaves `/tmp/sync-contentma.lock` behind for up to 12 hours. Remove it with `rm -r /tmp/sync-contentma.lock` to sync sooner.
- After a firmware update, check that the line is still in `/etc/config/crontab`.
