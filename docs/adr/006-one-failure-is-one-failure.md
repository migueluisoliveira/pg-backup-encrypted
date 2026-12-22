# 006. One failure is one failure, and silence is one too

**Status:** accepted

## Context
In the original, the first database that failed stopped the whole night: the others weren't saved and nothing went off-site. The alert said "line 35".

## Decision
Each database is saved on its own. The run goes on, ends as failed, and the alert names what's missing. The heartbeat is sent last, only if nothing went wrong and the off-site copy was confirmed. Whoever receives it should raise the alarm when it stops coming.

## Consequences
A night can be partly good, and it still counts as failed. If the server is off, no alert is sent, so the missing heartbeat is the only sign. Without a heartbeat address that case goes unnoticed.
