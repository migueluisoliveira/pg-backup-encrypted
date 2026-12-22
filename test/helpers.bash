# shellcheck shell=bash
# Two invented databases on a real Postgres, and an off-site copy that is a local folder.

start_postgres() {   # start_postgres <folder> <port>
  initdb -U postgres -A trust -D "$1" >/dev/null
  pg_ctl -D "$1" -o "-p $2 -k /tmp -c listen_addresses='' -c fsync=off" -l "$1.log" -w start >/dev/null
}

fill() {
  psql -Xq -d postgres -c "create role shop login password 'invented'" -c "create role notes login"
  createdb -O shop shop
  createdb -O notes notes
  psql -Xq -U shop -d shop -c "create table orders (id int primary key, item text)" \
    -c "insert into orders select n, md5(n::text) from generate_series(1, 5000) n" \
    -c "create table visits (id int)" -c "insert into visits select generate_series(1, 300)"
  psql -Xq -U notes -d notes -c "create table pages (id int, body text)" -c "insert into pages values (1, 'first'), (2, 'second')"
}

# Stand-ins that go in front of the real programs: the date, one dump that breaks, curl and the alert.
stand_ins() {
  mkdir -p "$1"
  cat >"$1/date" <<'S'
#!/bin/bash
[ "$*" = "-u +%F" ] && [ -n "${NIGHT_IS:-}" ] && { echo "$NIGHT_IS"; exit; }
exec /bin/date "$@"
S
  cat >"$1/pg_dump" <<'S'
#!/bin/bash
real=$(ls /usr/lib/postgresql/*/bin/pg_dump)
if [ -n "${BREAK:-}" ] && [ "${*: -1}" = "$BREAK" ]; then "$real" "$@" | head -c 60000; exit "${BREAK_EXIT:-1}"; fi
exec "$real" "$@"
S
  cat >"$1/curl" <<'S'
#!/bin/bash
echo "${*: -1}" >>"$HEARTBEATS"
S
  cat >"$1/alert" <<'S'
#!/bin/bash
echo "$1" >>"$ALERTS"
S
  chmod +x "$1"/*
}

new_folders() {   # new_folders <folder>
  export BACKUPS="$1/backups" REMOTE="$1/offsite.git" HEARTBEATS="$1/heartbeats" ALERTS="$1/alerts"
  export PG_BACKUP_SETTINGS="$1/settings"
  git init -q --bare "$REMOTE"
  echo 'invented passphrase' >"$1/passphrase"
  touch "$HEARTBEATS" "$ALERTS"
  cat >"$PG_BACKUP_SETTINGS" <<S
BACKUP_DIR=$BACKUPS
PASSPHRASE_FILE=$1/passphrase
KEEP=3
GIT_REMOTE=$REMOTE
GIT_BRANCH=db
SKIP_DATABASES="postgres"
HEARTBEAT_URL=https://example.com/ping
ALERT_COMMAND=alert
S
}

setting() { echo "$1" >>"$PG_BACKUP_SETTINGS"; }
night() { NIGHT_IS=$1 pg-backup run; }
offsite() { git --git-dir="$REMOTE" ls-tree -r --name-only db; }
offsite_nights() { offsite | grep -F ".$1." | cut -c1-10 | tr '\n' ' '; }
open_file() { gpg --batch --quiet --pinentry-mode loopback --passphrase 'invented passphrase' -d "$1" | gunzip; }
absent() { if grep -q "$1" "$2"; then return 1; fi; }   # "! grep" never fails a bats test unless it's the last line
