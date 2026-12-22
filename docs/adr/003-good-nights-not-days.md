# 003. Count good nights, not days

**Status:** accepted

## Context
The original deleted files older than seven days. After ten days without backups, the first good night deleted all the others.

## Decision
For each database, the newest N whole nights stay, whatever their age. A database that wasn't saved tonight has nothing deleted.

## Consequences
"Seven nights" can cover more than a week. The files of a database that no longer exists stay until somebody deletes them, here and off-site.
