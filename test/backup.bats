#!/usr/bin/env bats
# Each test is named after what goes wrong without it.

setup_file() {
  load helpers
  export PGHOST=/tmp PGPORT=5433 PGUSER=postgres
  stand_ins "$BATS_FILE_TMPDIR/bin"
  export PATH="$BATS_FILE_TMPDIR/bin:$BATS_TEST_DIRNAME/..:$PATH"
  start_postgres "$BATS_FILE_TMPDIR/pg" 5433
  fill
}
teardown_file() { pg_ctl -D "$BATS_FILE_TMPDIR/pg" -m immediate stop >/dev/null; }
setup() { load helpers; new_folders "$BATS_TEST_TMPDIR"; }

@test "a normal night saves every database and the users, here and off-site" {
  run night 2026-01-01
  [ "$status" -eq 0 ]
  [ "$(offsite)" = "$(cd "$BACKUPS" && LC_ALL=C ls)" ]
  [ "$(offsite | wc -l)" -eq 3 ]
  [ "$(cat "$HEARTBEATS")" = https://example.com/ping ]
  [ ! -s "$ALERTS" ]
}

@test "half a dump opens without an error, and still never gets a real name or goes off-site" {
  BREAK=shop run night 2026-01-01
  [ "$status" -eq 1 ]
  run open_file "$BACKUPS/2026-01-01.shop.sql.gz.gpg.partial"
  [ "$status" -eq 0 ]
  [ ! -e "$BACKUPS/2026-01-01.shop.sql.gz.gpg" ]
  night 2026-01-02
  [ "$(offsite_nights shop)" = "2026-01-02 " ]
  [ ! -e "$BACKUPS/2026-01-01.shop.sql.gz.gpg.partial" ]
}

@test "half a dump that claims it went well is caught by its missing last line" {
  BREAK=shop BREAK_EXIT=0 run night 2026-01-01
  [ "$status" -eq 1 ]
  [ ! -e "$BACKUPS/2026-01-01.shop.sql.gz.gpg" ]
}

@test "one broken database doesn't cost the others their night, and the alert names it" {
  BREAK=notes run night 2026-01-01
  [ "$status" -eq 1 ]
  [ "$(offsite_nights shop)" = "2026-01-01 " ]
  [ "$(offsite_nights notes)" = "" ]
  grep -q "notes wasn't saved" "$ALERTS"
  absent shop "$ALERTS"
  [ ! -s "$HEARTBEATS" ]
}

@test "a database nobody told the backup about is saved anyway" {
  createdb newapp
  run night 2026-01-01
  dropdb newapp
  [ "$status" -eq 0 ]
  [ "$(offsite_nights newapp)" = "2026-01-01 " ]
}

@test "a database name that can't be a file name is reported, not dropped in silence" {
  createdb "../up"
  createdb "odd name"   # this one could be saved, and the next night would then refuse the whole off-site copy
  run night 2026-01-01
  dropdb "../up"
  dropdb "odd name"
  [ "$status" -eq 1 ]
  grep -q "../up wasn't saved" "$ALERTS"
  grep -q "odd name wasn't saved" "$ALERTS"
  [ "$(offsite_nights shop)" = "2026-01-01 " ]
  offsite >"$BATS_TEST_TMPDIR/files"
  absent odd "$BATS_TEST_TMPDIR/files"
}

@test "the last nights are kept, and only those" {
  for day in 1 2 3 4 5; do night 2026-01-0$day; done
  [ "$(offsite_nights shop)" = "2026-01-03 2026-01-04 2026-01-05 " ]
  [ "$(offsite_nights @users)" = "2026-01-03 2026-01-04 2026-01-05 " ]
}

@test "a long gap doesn't make the old nights expire" {
  for day in 1 2 3; do night 2026-01-0$day; done
  touch -d '40 days ago' "$BACKUPS"/*
  night 2026-02-20
  [ "$(offsite_nights shop)" = "2026-01-02 2026-01-03 2026-02-20 " ]
}

@test "a database that keeps failing keeps its old nights" {
  for day in 1 2 3; do night 2026-01-0$day; done
  for day in 4 5 6 7; do BREAK=shop night 2026-01-0$day || true; done
  [ "$(offsite_nights shop)" = "2026-01-01 2026-01-02 2026-01-03 " ]
  [ "$(offsite_nights notes)" = "2026-01-05 2026-01-06 2026-01-07 " ]
}

@test "fewer nights to keep, on a night when one database fails: nothing of that one is deleted" {
  for day in 1 2 3; do night 2026-01-0$day; done
  setting "KEEP=2"
  BREAK=shop run night 2026-01-04
  [ "$status" -eq 1 ]
  [ "$(offsite_nights notes)" = "2026-01-03 2026-01-04 " ]
  [ "$(offsite_nights shop)" = "2026-01-01 2026-01-02 2026-01-03 " ]
}

@test "a lost local folder comes back from off-site instead of emptying it" {
  for day in 1 2 3; do night 2026-01-0$day; done
  mv "$BACKUPS" "$BACKUPS.lost"
  night 2026-01-04
  [ "$(offsite_nights shop)" = "2026-01-02 2026-01-03 2026-01-04 " ]
  pg-backup verify "$BACKUPS/2026-01-02.shop.sql.gz.gpg"
}

@test "a night damaged on the local disk doesn't replace the good one off-site" {
  night 2026-01-01
  good=$(sha256sum <"$BACKUPS/2026-01-01.shop.sql.gz.gpg")
  printf 'damaged' | dd of="$BACKUPS/2026-01-01.shop.sql.gz.gpg" bs=1 seek=9000 conv=notrunc 2>/dev/null
  night 2026-01-02
  [ "$(git --git-dir="$REMOTE" show db:2026-01-01.shop.sql.gz.gpg | sha256sum)" = "$good" ]
}

@test "a night damaged off-site doesn't replace the good one here" {
  night 2026-01-01
  good=$(sha256sum <"$BACKUPS/2026-01-01.shop.sql.gz.gpg")
  git clone -q -b db "$REMOTE" "$BATS_TEST_TMPDIR/other"
  cd "$BATS_TEST_TMPDIR/other"
  echo damaged >2026-01-01.shop.sql.gz.gpg
  git -c user.name=x -c user.email=x@example.com commit -qam damaged
  git push -q origin db
  night 2026-01-02
  [ "$(sha256sum <"$BACKUPS/2026-01-01.shop.sql.gz.gpg")" = "$good" ]
  [ "$(git --git-dir="$REMOTE" show db:2026-01-01.shop.sql.gz.gpg | sha256sum)" = "$good" ]
}

@test "off-site out of reach: tonight is saved here, the run fails, no heartbeat" {
  night 2026-01-01
  : >"$HEARTBEATS"
  mv "$REMOTE" "$REMOTE.away"
  run night 2026-01-02
  mv "$REMOTE.away" "$REMOTE"
  [ "$status" -eq 1 ]
  [ -e "$BACKUPS/2026-01-02.shop.sql.gz.gpg" ]
  grep -q "off-site copy can't be read" "$ALERTS"
  [ ! -s "$HEARTBEATS" ]
}

@test "the wrong branch: a project that isn't a backup is never replaced" {
  git clone -q "$REMOTE" "$BATS_TEST_TMPDIR/project" 2>/dev/null
  cd "$BATS_TEST_TMPDIR/project"
  git checkout -qb db
  echo work >README.md
  git add .
  git -c user.name=x -c user.email=x@example.com commit -qm work
  git push -q origin db
  run night 2026-01-01
  [ "$status" -eq 1 ]
  [ "$(offsite)" = README.md ]
}

@test "somebody else updates the off-site copy during the run: it isn't overwritten" {
  night 2026-01-01
  # A git that lets another commit in just before the push.
  mkdir "$BATS_TEST_TMPDIR/bin"
  cat >"$BATS_TEST_TMPDIR/bin/git" <<S
#!/bin/bash
if [[ " \$* " == *" push "* ]]; then
  new=\$(/usr/bin/git --git-dir=$REMOTE -c user.name=x -c user.email=x@example.com commit-tree -m other db^{tree})
  /usr/bin/git --git-dir=$REMOTE update-ref refs/heads/db \$new
fi
exec /usr/bin/git "\$@"
S
  chmod +x "$BATS_TEST_TMPDIR/bin/git"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" run night 2026-01-02
  [ "$status" -eq 1 ]
  [ "$(offsite_nights shop)" = "2026-01-01 " ]
  grep -q "off-site copy wasn't updated" "$ALERTS"
}

@test "the off-site copy takes the push and doesn't keep it: that isn't a good night" {
  night 2026-01-01
  : >"$HEARTBEATS"
  printf '#!/bin/bash\nread -r old new ref\ngit update-ref "$ref" "$old"\n' >"$REMOTE/hooks/post-receive"
  chmod +x "$REMOTE/hooks/post-receive"
  run night 2026-01-02
  [ "$status" -eq 1 ]
  grep -q "off-site copy wasn't updated" "$ALERTS"
  [ ! -s "$HEARTBEATS" ]
}

@test "a file too big for the off-site copy is reported, and the rest still goes" {
  createdb big
  psql -Xqd big -c "create table noise as select gen_random_uuid() from generate_series(1, 80000)"
  setting MAX_FILE_MB=1
  run night 2026-01-01
  dropdb big
  [ "$status" -eq 1 ]
  grep -q "big.sql.gz.gpg is over 1 MB" "$ALERTS"
  [ -e "$BACKUPS/2026-01-01.big.sql.gz.gpg" ]
  [ "$(offsite_nights big)" = "" ]
  [ "$(offsite_nights shop)" = "2026-01-01 " ]
}

@test "two runs at once: the second one stops and says so" {
  mkdir -p "$BACKUPS"
  exec 8>"$BACKUPS/.lock"
  flock 8
  run night 2026-01-01
  exec 8>&-
  [ "$status" -eq 1 ]
  grep -q "another run is still going" "$ALERTS"
  [ -z "$(ls "$BACKUPS")" ]
}

@test "Postgres is down: the run fails, alerts, and old nights stay" {
  night 2026-01-01
  : >"$HEARTBEATS"
  PGPORT=5999 run night 2026-01-02
  [ "$status" -eq 1 ]
  grep -q "can't list the databases" "$ALERTS"
  [ "$(offsite_nights shop)" = "2026-01-01 " ]
  [ ! -s "$HEARTBEATS" ]
}

@test "the backup folder can't be made: there's still an alert" {
  touch "$BACKUPS"
  run night 2026-01-01
  [ "$status" -eq 1 ]
  grep -q "stopped before the end" "$ALERTS"
}

@test "rows of a skipped table stay out, and the table itself stays in" {
  setting 'SKIP_ROWS="visits"'
  night 2026-01-01
  open_file "$BACKUPS/2026-01-01.shop.sql.gz.gpg" >"$BATS_TEST_TMPDIR/shop.sql"
  grep -q "CREATE TABLE public.visits" "$BATS_TEST_TMPDIR/shop.sql"
  grep -q "COPY public.orders" "$BATS_TEST_TMPDIR/shop.sql"
  absent "COPY public.visits" "$BATS_TEST_TMPDIR/shop.sql"
}

@test "a setting that is missing or empty stops everything before the first dump" {
  for name in BACKUP_DIR PASSPHRASE_FILE KEEP GIT_REMOTE GIT_BRANCH; do
    cp "$PG_BACKUP_SETTINGS" "$BATS_TEST_TMPDIR/less"
    echo "$name=" >>"$BATS_TEST_TMPDIR/less"
    PG_BACKUP_SETTINGS="$BATS_TEST_TMPDIR/less" run pg-backup run
    [ "$status" -eq 2 ]
    [[ "$output" == *"$name is missing"* ]]
  done
  setting KEEP=0
  run pg-backup run
  [ "$status" -eq 2 ]
  [ ! -e "$BACKUPS" ]
}

@test "an empty passphrase is refused" {
  echo >"$BATS_TEST_TMPDIR/passphrase"
  run pg-backup run
  [ "$status" -eq 2 ]
  [ ! -e "$BACKUPS" ]
}

@test "nobody else on the machine can read the backups" {
  night 2026-01-01
  [ "$(stat -c %a "$BACKUPS")" = 700 ]
  [ "$(stat -c %a "$BACKUPS/2026-01-01.shop.sql.gz.gpg")" = 600 ]
}

@test "a database that is closed to everybody, or left by a drill, doesn't fail the night" {
  createdb closed
  createdb pg_backup_drill_1
  psql -Xqd postgres -c "alter database closed allow_connections false"
  run night 2026-01-01
  dropdb closed
  dropdb pg_backup_drill_1
  [ "$status" -eq 0 ]
  [ "$(offsite_nights pg_backup_drill_1)" = "" ]
}

@test "Postgres behind another command, such as docker exec: every call goes through it" {
  setting 'PG_RUN=(env PGPORT=5433)'
  PGPORT=5999 run night 2026-01-01
  [ "$status" -eq 0 ]
  PGPORT=5999 run pg-backup drill
  [ "$status" -eq 0 ]
}

@test "the alert can't be sent: the run still ends as failed" {
  setting ALERT_COMMAND=false
  BREAK=shop run night 2026-01-01
  [ "$status" -eq 1 ]
  [[ "$output" == *"the alert couldn't be sent"* ]]
}
