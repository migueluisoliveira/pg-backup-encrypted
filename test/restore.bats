#!/usr/bin/env bats
# A backup is only worth what comes back out of it.

setup_file() {
  load helpers
  export PGHOST=/tmp PGPORT=5434 PGUSER=postgres
  stand_ins "$BATS_FILE_TMPDIR/bin"
  export PATH="$BATS_FILE_TMPDIR/bin:$BATS_TEST_DIRNAME/..:$PATH"
  start_postgres "$BATS_FILE_TMPDIR/pg" 5434
  start_postgres "$BATS_FILE_TMPDIR/new" 5435
  fill
  new_folders "$BATS_FILE_TMPDIR"
  night 2026-01-01
}
teardown_file() {
  pg_ctl -D "$BATS_FILE_TMPDIR/pg" -m immediate stop >/dev/null
  pg_ctl -D "$BATS_FILE_TMPDIR/new" -m immediate stop >/dev/null
}
setup() { load helpers; SHOP=$BACKUPS/2026-01-01.shop.sql.gz.gpg; }

one() { psql -XAtd "$1" -c "$2"; }

# Cut between two rows: it decrypts, unpacks and even restores without an error, and most rows are missing.
half_of_shop() {
  open_file "$SHOP" | sed '1500q' | gzip |
    gpg --batch --yes --pinentry-mode loopback --passphrase 'invented passphrase' --symmetric -o "$1"
}

# The first two share the new server, in this order.
@test "a new server without the users: the restore stops, instead of giving the tables to somebody else" {
  export PGPORT=5435
  createdb shop
  run pg-backup restore "$SHOP" shop
  tables=$(one shop "select count(*) from pg_tables where schemaname = 'public'")
  dropdb shop
  [ "$status" -ne 0 ]
  [ "$tables" -eq 0 ]
}

@test "a new server with the users: the rows, the owners and the passwords come back" {
  export PGPORT=5435
  run pg-backup restore-users "$BACKUPS/2026-01-01.@users.sql.gz.gpg"
  [ "$status" -eq 0 ]
  [[ "$output" == *"createdb -O shop shop"* ]]
  createdb -O shop shop
  run pg-backup restore "$SHOP" shop
  [ "$status" -eq 0 ]
  [ "$(one shop 'select count(*) from orders')" -eq 5000 ]
  [ "$(one shop "select tableowner from pg_tables where tablename = 'orders'")" = shop ]
  [ "$(one shop "select rolpassword is not null from pg_authid where rolname = 'shop'")" = t ]
}

@test "restoring the users doesn't touch the ones that exist" {
  one postgres "alter role shop password 'changed since'"
  before=$(one postgres "select rolpassword from pg_authid where rolname = 'shop'")
  pg-backup restore-users "$BACKUPS/2026-01-01.@users.sql.gz.gpg"
  [ "$(one postgres "select rolpassword from pg_authid where rolname = 'shop'")" = "$before" ]
}

@test "a database with something in it is never restored over" {
  run pg-backup restore "$SHOP" notes
  [ "$status" -ne 0 ]
  [[ "$output" == *"isn't empty"* ]]
  [ "$(one notes 'select count(*) from pages')" -eq 2 ]
}

@test "half a backup isn't restored, though psql alone takes it without an error" {
  half_of_shop "$BATS_TEST_TMPDIR/half.gpg"
  createdb target
  open_file "$BATS_TEST_TMPDIR/half.gpg" | psql -Xq -v ON_ERROR_STOP=1 -d target >/dev/null
  [ "$(one target 'select count(*) < 5000 from orders')" = t ]
  dropdb target
  createdb target
  run pg-backup restore "$BATS_TEST_TMPDIR/half.gpg" target
  tables=$(one target "select count(*) from pg_tables where schemaname = 'public'")
  dropdb target
  [ "$status" -ne 0 ]
  [ "$tables" -eq 0 ]
}

@test "the wrong passphrase is refused" {
  echo 'another one' >"$BATS_TEST_TMPDIR/passphrase"
  cp "$PG_BACKUP_SETTINGS" "$BATS_TEST_TMPDIR/settings"
  echo "PASSPHRASE_FILE=$BATS_TEST_TMPDIR/passphrase" >>"$BATS_TEST_TMPDIR/settings"
  PG_BACKUP_SETTINGS="$BATS_TEST_TMPDIR/settings" run pg-backup verify "$SHOP"
  [ "$status" -ne 0 ]
}

@test "the drill counts what came back, and leaves no database behind" {
  run pg-backup drill
  [ "$status" -eq 0 ]
  [[ "$output" == *"shop, night 2026-01-01: 2 tables, 5300 rows"* ]]
  [[ "$output" == *"notes, night 2026-01-01: 1 tables, 2 rows"* ]]
  [ "$(one postgres "select count(*) from pg_database where datname like 'pg_backup_drill%'")" -eq 0 ]
}

@test "the drill fails on half a backup, and still checks the others" {
  cp -r "$BACKUPS" "$BATS_TEST_TMPDIR/copy"
  half_of_shop "$BATS_TEST_TMPDIR/copy/2026-01-02.shop.sql.gz.gpg"
  cp "$PG_BACKUP_SETTINGS" "$BATS_TEST_TMPDIR/settings"
  echo "BACKUP_DIR=$BATS_TEST_TMPDIR/copy" >>"$BATS_TEST_TMPDIR/settings"
  PG_BACKUP_SETTINGS="$BATS_TEST_TMPDIR/settings" run pg-backup drill
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAILED  shop"* ]]
  [[ "$output" == *"ok      notes"* ]]
}

@test "the drill fails when a database has no backup" {
  createdb forgotten
  run pg-backup drill
  dropdb forgotten
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAILED  forgotten: there's no backup of it"* ]]
}

@test "the drill fails when the users weren't saved" {
  cp -r "$BACKUPS" "$BATS_TEST_TMPDIR/copy"
  rm "$BATS_TEST_TMPDIR/copy/2026-01-01.@users.sql.gz.gpg"
  cp "$PG_BACKUP_SETTINGS" "$BATS_TEST_TMPDIR/settings"
  echo "BACKUP_DIR=$BATS_TEST_TMPDIR/copy" >>"$BATS_TEST_TMPDIR/settings"
  PG_BACKUP_SETTINGS="$BATS_TEST_TMPDIR/settings" run pg-backup drill
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAILED  users"* ]]
}

@test "the drill is stopped halfway: its database doesn't stay behind" {
  # A psql that stops the drill at the moment it starts loading.
  mkdir "$BATS_TEST_TMPDIR/bin"
  cat >"$BATS_TEST_TMPDIR/bin/psql" <<'S'
#!/bin/bash
[[ " $* " != *" --single-transaction "* ]] || { pkill -TERM -f 'pg-backup drill'; exit 1; }
exec /usr/bin/psql "$@"
S
  chmod +x "$BATS_TEST_TMPDIR/bin/psql"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" run pg-backup drill
  [ "$status" -ne 0 ]
  [[ "$output" != *"ok      notes"* ]]
  [ "$(one postgres "select count(*) from pg_database where datname like 'pg_backup_drill%'")" -eq 0 ]
}
