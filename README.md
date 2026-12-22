# pg-backup-encrypted

Saves every Postgres database at night, encrypts it, keeps the last good nights, and puts a copy off the server. Then it does the part most backup scripts leave out: it restores them, to see if they work. One Bash file.

A broken backup is easy to miss. If a dump stops halfway, the half file still decrypts and unpacks, and it can even restore without an error. The missing rows only show when somebody looks for them.

It started as the nightly script on my own server. It ran every night, and when I went through it afterwards I found nine problems like that one. This is a rewrite that closes them. **The databases and rows here are invented.**

## Four invented nights

From `test/run.sh 16 examples/demo.sh`, shortened:

```
# Night 1. Two databases
saved: notes
saved: shop
backup 2027-03-01 is done

# Night 2. The dump of shop breaks halfway
saved: notes
PROBLEM: shop wasn't saved

# Night 3. A new database, and nobody told the backup
saved: newapp
saved: notes
saved: shop
backup 2027-03-03 is done

# Night 4. The disk was replaced, so the local folder is gone
saved: newapp
saved: notes
saved: shop
brought back from off-site: 2027-03-01.shop.sql.gz.gpg
brought back from off-site: 2027-03-03.shop.sql.gz.gpg
[7 more]
backup 2027-03-04 is done

# Can it be restored?
ok      users
ok      newapp, night 2027-03-04: 0 tables, 0 rows
ok      notes, night 2027-03-04: 1 tables, 2 rows
ok      shop, night 2027-03-04: 2 tables, 5300 rows
```

Nothing of `shop` came back for 2 March, because that night was never whole.

## How it works

```mermaid
flowchart LR
    P[(Postgres)] -->|each database<br/>on its own| D[.partial]
    D --> W{Opens, and has<br/>its last line?}
    W -->|no| A[Alert]
    W -->|yes| L[Local folder]
    O[(Off-site)] -->|nights missing here| L
    L -->|keep the last N<br/>good nights| O
    O -->|confirmed, and<br/>no problems| H[Heartbeat]
```

| What went wrong in the original | What happens here |
|---|---|
| Half a dump was pushed off-site the next night, as if it were good | No real name until it's whole ([ADR 001](docs/adr/001-whole-or-no-name.md)) |
| A new database wasn't saved until somebody added it to a list | Everything is saved unless skipped ([ADR 002](docs/adr/002-everything-unless-skipped.md)) |
| Ten days without backups, then one good night: the old ones were deleted | Counts good nights, not days ([ADR 003](docs/adr/003-good-nights-not-days.md)) |
| Age was counted per file, so the oldest night was kept in part | Same |
| The local folder was lost, and the next run emptied the off-site copy | Brings nights back before it pushes ([ADR 004](docs/adr/004-offsite-never-shrinks-by-accident.md)) |
| The restored tables had the wrong owner, and it ended as a success | Users are saved, and the first error stops a restore ([ADR 005](docs/adr/005-restore-is-a-command.md)) |
| Nothing ever tested a restore | `drill` |
| One failed database stopped the whole night, and the alert said "line 35" | The others go on, and the alert names it ([ADR 006](docs/adr/006-one-failure-is-one-failure.md)) |
| Two runs could work on the same folder | A lock |

Six of these were shown by running the original script on invented data. One was seen on the server, and two were only read in the code. The server's log has no failed night, so half a dump isn't known to have gone off-site for real.

## Use

You need a Linux server with Bash 4.4 or newer, `git`, `gpg`, `flock` and the Postgres client programs, and a **private** repository.

```
install -m 755 pg-backup /usr/local/bin/pg-backup
install -d -m 700 /etc/pg-backup
install -m 600 examples/settings /etc/pg-backup/settings     # then edit it
openssl rand -base64 32 > /etc/pg-backup/passphrase          # and keep a copy somewhere else
pg-backup run
pg-backup drill
```

Then in cron, with the drill once a week:

```
20 3 * * *  pg-backup run   >> /var/log/pg-backup.log 2>&1
50 3 * * 0  pg-backup drill >> /var/log/pg-backup.log 2>&1 || your-alert "the backup drill failed"
```

It connects like `psql` does, through `PGHOST`, `PGUSER` and the rest, and needs a superuser to save the users. `pg-backup help` lists the other commands. [Restoring on a new server](docs/restore.md) is a page of its own.

**Without the passphrase the backups can't be opened.** If the only copy is on the server, they're lost together.

## Limits

- **For small databases.** The off-site copy is a git branch, downloaded and replaced on each run. A file over 95 MB stays local and is reported, because GitHub refuses files over 100 MB.
- You can go back to a night, not to a minute. For that, use a tool that archives the write-ahead log, such as pgBackRest.
- The off-site copy is safe from accidents, not from somebody who has the server's key.
- GitHub may keep replaced commits for a while, so "deleted" nights can still exist there, encrypted.
- `PG_RUN`, for Postgres inside Docker, is tested with a stand-in, not with Docker.
- It hasn't replaced the script on my server.

## Tests

```
test/run.sh 16
```

39 tests on a real Postgres in a container, with shellcheck first. Only Docker is needed. CI runs them on Postgres 16 and 17. The tests are named after what goes wrong without them. To check the tests, I took 52 rules out of the script, one at a time. Six went unnoticed at first, so I added tests for them. Now a test fails for each of the 52.

## Non-goals

Going back to a point in time, S3 and other storage, databases too big for git, a web page.

## How this was built

I built the original, and this repo is a clean-room rewrite of it: no code, names or data were copied. I used Claude Code as a pair programmer.

## License

MIT
