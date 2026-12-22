#!/usr/bin/env bash
# Four invented nights, on a real Postgres. Run it with: test/run.sh 16 examples/demo.sh
set -euo pipefail
cd "$(dirname "$0")/.."
. test/helpers.bash
export PGHOST=/tmp PGPORT=5440 PGUSER=postgres
D=$(mktemp -d)
stand_ins "$D/bin"
export PATH="$D/bin:$PWD:$PATH"
start_postgres "$D/pg" 5440
fill
new_folders "$D"

show() { echo; echo "# $*"; }
show "Night 1. Two databases"
night 2027-03-01
show "Night 2. The dump of shop breaks halfway"
BREAK=shop night 2027-03-02 || true
show "Night 3. A new database, and nobody told the backup"
createdb newapp
night 2027-03-03
show "Night 4. The disk was replaced, so the local folder is gone"
mv "$BACKUPS" "$D/old-disk"
night 2027-03-04
show "Can it be restored?"
pg-backup drill
pg_ctl -D "$D/pg" -m immediate stop >/dev/null
