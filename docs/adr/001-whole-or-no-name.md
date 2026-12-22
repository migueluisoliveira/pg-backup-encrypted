# 001. Only a whole dump gets its real name

**Status:** accepted

## Context
In the original, a dump that broke halfway stayed in the folder under its normal name. That night failed, and the next good night pushed the half file off-site with the rest. It decrypted, unpacked and restored without an error, with 1,579 of 5,000 rows. Encryption doesn't help: it seals whatever it's given, half a dump included.

## Decision
A dump is written as `.partial`. It's then decrypted again, and the line that pg_dump writes at the very end has to be there. Only then is it renamed. A `.partial` never goes off-site and never counts as a night.

## Consequences
Every file is read twice. A dump that ends early is caught even if pg_dump claims it went well. It proves that the dump is complete, not that it can be restored: that's what the drill is for.
