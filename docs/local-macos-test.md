# PerlAcademy local Mac test

This is a loopback-only **test profile**, not a production deployment. It uses `/usr/bin/perl` and your existing `~/perl5` modules. It creates an owner-only local database and a local CEO account. No module is installed or updated.

The local mailbox accepts only fictional `@example.test` addresses. Codes stay on this Mac; no external email is sent and the setup does not verify ownership of an email address. Do not use this profile for real student records. Production remains on HOLD.

From `~/Projects/Perl_Academy`, stop any existing Academy server before starting:

1. `PERL5LIB="$HOME/perl5/lib/perl5" /usr/bin/perl tools/academy-local.pl init`
   Choose a local username, a valid contact email and a password of at least 15 characters. The CEO contact is stored locally; no email is sent and the address is not verified. The password is hidden as you type. Success reports the number of migrations and that the CEO account was created. The setup refuses to overwrite an existing local directory. If it fails, stop and inspect the message; do not delete an existing directory or database.
2. `PERL5LIB="$HOME/perl5/lib/perl5" /usr/bin/perl tools/academy-local.pl start`
   The local launcher applies any new checked migrations to the existing local database before starting. Open `http://127.0.0.1:5001/`. After chess, the Sign in and Register controls are available to visitors; administrator sign-in uses the separate direct route. The local CEO can sign in at `http://127.0.0.1:5001/academy/admin/sign-in`. On the dashboard, **Prepare structure** initializes the lesson records without unlocking later lessons or assessments. Keep the terminal open; Control-C stops the local services.
3. To test registration, use a fictional `@example.test` email. In a second terminal, run `cd "$HOME/Projects/Perl_Academy" && PERL5LIB="$HOME/perl5/lib/perl5" /usr/bin/perl tools/academy-local.pl code`. The most recently received local code and recipient are displayed. Paste the code into the registration page. New learners wait for the CEO's approval; professor status requires its separate approval.

The private files are under `~/Library/Application Support/PerlAcademy-local`, including the database, generated secrets and test mailbox. Keep them private. The dashboard's registered-account count and the separate local page-view count measure different things. User accounts, course records and the account binding persist after restart.

For a fictional professor and student, run `PERL5LIB="$HOME/perl5/lib/perl5" /usr/bin/perl tools/academy-local.pl test-accounts` in another terminal. Choose one nonempty test password for both accounts; it may be shorter than 15 characters. The logins are `profesor_demo` and `ucenik_demo`. The professor is verified, the student has independent access, and neither is an administrator. This only works with the owner's default private local test profile. The operation refuses to overwrite matching accounts. These fictional accounts and their password hashes stay in the local test database; do not copy them or that test database into production.

For the final security review: normal registration and password recovery continue to require at least 15 characters and reject common passwords. The short-password exception is solely for the local test-account command; ordinary sign-in still accepts existing password hashes, so importing test accounts into a production database would also import their weak credentials.

After installation, the separately prepared native compatibility check is `PERL5LIB="$HOME/perl5/lib/perl5" /usr/bin/perl -Ilib t/native_material_smoke.pl`. It checks native Perl 5.34.1, DBI 1.643 and DBD::SQLite 1.64 and runs isolated fictional startup and material-readback tests. It is not a browser, live email, or production qualification.

The local setup and its test mailbox were rehearsed on Linux with DBI 1.643 and DBD::SQLite 1.64. Native macOS execution remains unverified. PDF report export requires a suitable font configuration and has not been qualified by this local procedure.
