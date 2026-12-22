# 005. Restore is a command, and it's practised

**Status:** accepted

## Context
The original had its restore command in a comment. On a new server the database users were missing, so the tables ended up with the wrong owner. psql printed the errors and still ended as a success.

## Decision
`restore` checks that the file is whole, refuses a database that isn't empty, stops at the first error and runs as one transaction. The users are saved every night, with their passwords as Postgres stores them, encrypted like the rest. `drill` restores the newest night of every database into a temporary one and counts what came back.

## Consequences
Saving passwords needs a superuser. The drill runs on the same server, so it needs free disk space, and it doesn't prove that a new server could be set up. The [restore guide](../restore.md) covers that, and it's worth doing by hand once.
