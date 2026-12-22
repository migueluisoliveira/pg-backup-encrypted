#!/usr/bin/env bash
# Lint and tests in a container with its own Postgres. Usage: test/run.sh [postgres version] [command...]
set -euo pipefail
cd "$(dirname "$0")/.."
pg=${1:-16}
shift || true
docker build -q --build-arg PG="$pg" -t "pg-backup-test:$pg" test >/dev/null
[ $# -gt 0 ] || set -- sh -c 'shellcheck pg-backup test/*.sh test/*.bash examples/*.sh && bats test'
exec docker run --rm -v "$PWD":/repo:ro "pg-backup-test:$pg" "$@"
