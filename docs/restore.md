# Restoring on a new server

Do this once before you need it.

You need three things that aren't on the lost server: access to the private repository, the passphrase, and this script.

1. Install Postgres, the same major version or a newer one, and start it. Put the settings and the passphrase file in place.
2. Get the files. They're the off-site branch itself:
   ```
   git clone -b db git@github.com:example/private-backups.git /var/backups/restore
   ```
3. Check the ones you want. `NOT whole` means a damaged file or the wrong passphrase:
   ```
   pg-backup verify /var/backups/restore/2027-03-04.shop.sql.gz.gpg
   ```
4. Bring back the users. It prints the commands for the next step:
   ```
   pg-backup restore-users "/var/backups/restore/2027-03-04.@users.sql.gz.gpg"
   ```
5. Create each database with its owner, then restore it:
   ```
   createdb -O shop shop
   pg-backup restore /var/backups/restore/2027-03-04.shop.sql.gz.gpg shop
   ```

If a restore fails, nothing of it stays behind. Fix the cause and run it again.

Users that exist already on the new server are left alone, so `postgres` keeps the password you gave it.

Two things aren't in the backup: Postgres's own settings files, and the rows of the tables in `SKIP_ROWS`. Those tables come back empty.
