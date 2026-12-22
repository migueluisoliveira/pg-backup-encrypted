# 004. The off-site copy never shrinks by accident

**Status:** accepted

## Context
The original replaced the off-site copy with whatever was in the local folder. If the disk was replaced, the first good night left one night off-site instead of seven. The copy meant for the day the server is lost was only as good as the server's own folder.

## Decision
Before a push, nights that are only off-site are brought back. If the same night exists in both places and differs, the local file wins only if it's whole. The push goes through only if the off-site copy hasn't changed since it was read. A branch that holds anything other than backups is never touched, in case the settings name the wrong one.

## Consequences
Each run downloads the off-site copy, which is fine for the small databases this is for. If the off-site copy can't be read, tonight's backup stays local and the run fails. Somebody with the server's key can still replace the copy on purpose.
