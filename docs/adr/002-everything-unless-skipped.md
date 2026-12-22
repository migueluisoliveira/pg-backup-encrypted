# 002. Everything is saved unless it's on the skip list

**Status:** accepted

## Context
The original had a list of databases to save. When a new one was created, somebody had to remember to add it, and nothing said so when they didn't.

## Decision
The names come from Postgres. The settings only say what to leave out. A name that can't be a file name is reported as a problem.

## Consequences
Forgetting something now costs disk space instead of data. A typo in the skip list has the same cheap result. A test database left lying around is saved too.
