# Authentication and school foundation — incomplete prototype

This material is disabled in the default Academy configuration and is not a
release. The existing site's chess gate and lesson locks remain in force.
Provisioning, database changes, provider activation and production publication
require their existing authorizations.

The current isolated fixture used Dancer2 2.3.1; Auth::Extensible 0.714;
Auth::Extensible::Provider::DBIC 0.624; Dancer2::Plugin::DBIC 0.0100;
Dancer2::Session::DBIC 0.120; Dancer2::Plugin::OIDC 1.03; OIDC::Client 1.08;
DBI 1.656; DBD::SQLite 1.79; Crypt::Argon2 0.033; Crypt::URandom 0.55;
Email::Address::XS 1.06; Email::MIME 1.956; Email::Sender 2.604;
Plack::Middleware::XSRFBlock 0.0.20; Crypt::JWT 0.039; Mojolicious 9.57; and
Test::MockModule 0.185.3. They were installed in a private workspace with
dependency tests skipped. Selected upstream and application fixtures have run;
the minimum versions are recorded in cpanfile and Makefile.PL, but this list is
not a reproducible dependency lock or a completed security review. PDF::API2
2.049 and Text::CSV_XS 1.65 were subsequently installed with tests skipped.

The tested Crypt::JWT 0.039 and Mojolicious 9.57 minimums are declared as
runtime requirements in both distribution manifests. OIDC::Client 1.08's own
minimums are older, so test-only declarations would not protect a runtime-only
installation. These minimums do not replace a lockfile, a complete advisory
review or independent qualification.

The conference reference used Auth::Extensible's DBIC provider and DBIC
sessions. Its older recovery flow is not copied. The current provider's
password-writing method does not use the custom Argon2 verifier. Recovery must
use a reviewed one-time flow; fixed canonical origins and trusted proxy
configuration are required if any plugin-generated links are enabled. Review
the applicable Auth::Extensible and OAuth advisories and later releases before
deployment.

On 2026-12-28 a targeted advisory review used the CPAN Security Advisory data
at `briandfoy/cpan-security-advisory` commit
`f2add28bb91079ab9ada0e2ab52bf4e2cea0279a`. The installed candidate versions
were Dancer2 2.3.1, Auth::Extensible 0.714, Crypt::Argon2 0.033, Plack 1.0057,
XSRFBlock 0.0.20, Email::Sender 2.604 and DBD::SQLite 1.79 (SQLite 3.55.0).
The cited Dancer2, Argon2, XSRFBlock, Email::Sender and HTTP::Server::PSGI
advisories identify older affected versions. A Plack XSendfile advisory has no
fixed version listed in that dataset; this application does not explicitly
enable XSendfile, and deployment must not assume it is safe. The dataset does
not establish complete coverage of OIDC::Client, its dependencies, SQLite or
all transitives. Its latest-version metadata can lag CPAN and the review must
be refreshed before release.

The Auth::Extensible advisory `CPANSA-Dancer2-Plugin-Auth-Extensible-2026-15689`
contains inconsistent version metadata and narrative. Inspection of installed
0.714 confirms its default email helpers still fall back to the request base
when `uri_base` is unset. The candidate now fails startup unless the plugin's
actual `no_default_pages` and `no_login_handler` settings are enabled, its
default reset handler is disabled and `uri_base` equals the fixed canonical
origin. It does not call the plugin's welcome-email path. Before this fix a
fictional local test reached the plugin's default login page; that first
observation and the successful checks are preserved in the private evidence.
These measures are not a substitute for independent security review.

The fixtures exercise a local one-time code through an in-memory email
transport and an OIDC authorization-code flow with PKCE and signed fictional
tokens. The opt-in Web OIDC route uses the same identity and session boundary;
it requires an explicitly configured issuer, runtime secret, PKCE S256, fixed
callback and ephemeral token storage. OIDC identity binding uses issuer and
subject, never email-based automatic linking or provider-supplied Academy roles.
Real contact delivery and external provider setup are inactive. Live provider
interoperability and complete TLS/dependency qualification remain unverified
and are required before release.

An explicitly enabled registration mode can construct an SMTP verification
transport from trusted configuration and runtime-only credentials. It requires
an explicit CA file, certificate and hostname verification, bounded timeout,
and either implicit TLS or mandatory STARTTLS; opportunistic plaintext is
rejected. The current adapter supports SMTP PLAIN authentication only inside
TLS, so providers requiring a different mechanism need separate integration.
No real service is configured or activated. A local fictional SMTP server
exercised registration, one-time verification, password recovery, session
revocation and rejection of untrusted peers. That does not establish live
provider, platform or production interoperability.

For local TLS evaluation, Net::SSLeay 2.00 and IO::Socket::SSL 2.100 were
installed into the workspace; their local test suites passed with external
network tests excluded. Authen::SASL 2.2100 passed its tests. Their selected
source hashes, advisory records, build logs and limitations are preserved in
private evidence. Package signatures, native-platform qualification and a
complete transitive security review remain outstanding.

The CSRF wrapper is provisional: it uses XSRFBlock with an explicitly supplied
secret, covers unsafe methods and rejects the token parameter in URL queries.
The upstream middleware generates tokens with Perl `rand`; the private candidate
overrides generation with Crypt::URandom while retaining its signed-token
validation. This change and the middleware signature handling still require
independent security review. The production secret
must be generated and stored privately, and HTTPS and trusted host/proxy rules
must be configured. Local HTTP mode is for a loopback-only environment. Existing
chess JSON submissions in the local candidate send the token header when it is
present. Explicit foundation mode wraps the PSGI entry point and requires a
configured secret and cookie-security mode; insecure-cookie mode is guarded by
a direct loopback/host check. Production deployment is not qualified, and
alternate PSGI entry points must not bypass the wrapper.

The optional local-login API uses the actual Auth::Extensible DBIC provider,
requires the chess session and CSRF wrapper, rotates sessions, and uses explicit
rate-limit configuration. The optional logout revokes the registered session.
The separately enabled local-login candidate includes a bilingual sign-in page
and requires an authenticated learner session for the first lesson after chess.
Registration and recovery routes are connected only in explicitly enabled
registration mode with trusted configuration; they are disabled by default.
Missing and unverified accounts perform a dummy Argon2 verification;
this reduces one work-factor discrepancy but does not establish uniform timing
or prevent all forms of account enumeration.

The internal verification workflow supports retrying the same pending
registration without creating another identity and issuing a recovery code for
an eligible contact. Reissuing invalidates the earlier code. Any eventual web
adapter must rate-limit these operations, return non-enumerating responses and
handle delivery failure without exposing codes; no transport has been activated.
The internal RegistrationFlow provides the same public result for matching,
conflicting and unknown contacts and supports retry after delivery failure. It
requires an explicitly supplied delivery adapter, code lifetime and a failure
reporter that receives only the operation type. Timing, concurrent delivery
ordering and transport policy still need qualification. The candidate installs registration, reset and confirmation routes only when
explicitly enabled and supplied with trusted configuration. The local SMTP TLS
fixture exercised those routes; no real provider has been activated.

The SQLite limiter has no production defaults. Its fixed windows allow bursts
at boundaries, and policy changes and trusted source-address selection need
qualification. It does not replace infrastructure traffic controls or storage
monitoring. Login errors require non-enumerating responses and timing review.

The opt-in candidate derives identity from server-side Dancer DBIC sessions and
uses the same SQLite transaction for each protected operation. The older unguarded service methods
are not suitable as HTTP boundaries. The session-registry fixture verifies
rotation, revocation and a fresh-process read; production cookie settings,
expiration, concurrency and process failures still need end-to-end testing.
The Portal dispatches an explicit operation allowlist through that registry,
rejects payload-supplied session identifiers, and the opt-in HTTP adapter obtains
the session ID from Dancer and enforces CSRF. Independent security review and
full deployment qualification remain outstanding.
An isolated Dancer/DBIC fixture exercises portal reads after fictional OIDC
and local Auth::Extensible login, rotates the local session, and denies
anonymous and wrong-role requests. A fixture POST additionally requires both
the registered learner session and a valid CSRF token. Experimental Web routes
for progress and class-list reads require the existing chess flag, DBIC session
and matching portal database. The local Web candidate registers them only when
`PERLACADEMY_FOUNDATION_MODE=1` and explicit valid session configuration is
provided; otherwise existing behavior is unchanged. These routes have only
been exercised with isolated fictional fixtures. This does not establish
security or functionality of the unfinished Academy application.
The overview derives initial first-lesson availability without creating a
progress record. A study or assessment action creates that record only for an
active verified learner when the lesson is available, without overwriting an
existing record. An explicit, audited administrator operation can initialize
the eleven existing lesson positions with only the first available and all
assessments disabled. It installs no questions and rejects a partial or
conflicting existing course rather than overwriting it. An administrator UI invokes this operation. Later student lesson routes remain
locked until their content and progression are approved and integrated.

The offline first-administrator operation assumes the operator already controls
the database and its owner-only directory. It provisions an existing verified
account and creates no default credentials. Native operating-system permission
handling, lost-administrator recovery and Windows behavior remain unqualified.
Professor institutional verification policy and evidence are also outstanding.
The opt-in candidate provides an explicit administrator sign-in and
lesson/assessment previews without requiring chess. Each preview rechecks the
administrator session and role and does not create learner progress or an
attempt. Administrative management screens are not yet complete.
The administrator inventory API provides explicit paginated projections of
accounts, professor requests, classes, invitations, lessons, question metadata
and assessment results; it omits password hashes and invitation digests. The
administrator role is rechecked on each request. A bilingual dashboard can page
through these inventories; manage accounts, administrator and professor roles,
class state, invitations, first-assessment activation and timing; and create,
edit, approve or withdraw bilingual questions and teaching material. All of
these remain a private prototype subject to independent review.
Administrator class-detail edits record the actor, revisions and old/new class
field values in the same transaction. Earlier audit records have unknown
snapshots and are not reconstructed. Audit retention, access controls and
tamper resistance require deployment-specific qualification.
Registration, password-recovery and code-confirmation page templates are
available only when a trusted verification flow is explicitly installed. They
have been exercised against fictional delivery; no real provider is configured
and these pages are not active by default. Live SMTP/TLS qualification and
provider configuration remain outstanding.
The opt-in API now exposes class creation and updates, invitations, membership,
and reports through the existing session-bound services. Mutations require the
CSRF wrapper; professor/class ownership is rechecked by the service. A bilingual professor page can list and create classes, inspect class reports,
issue and revoke invitations, remove members, and link to CSV/PDF exports. A
learner form can redeem an invitation. Class editing and archival controls use
the same ownership checks. Further learner screens remain unfinished. When a class
creation response is lost, its interface reports an unknown outcome and asks
the professor to check the list before retrying; idempotent creation is not yet
implemented.
Assessment study, attempt, presentation, answer and grading APIs use the same
session and CSRF boundaries. Presentation uses POST because it records timing.
No assessment is enabled or populated by the default course setup. A student
page is available only when a lesson and its assessment are enabled; approved
questions, later-lesson integration and comprehensive UI verification remain
outstanding.
A bilingual practice-terminal page sends input to a fixed in-process lookup;
input is never executed as an operating-system command. The page and API
require the first lesson to be available and unlocked. This is a practice
fixture, not a real terminal or a Linux-readiness assessment.
The teaching-material prototype stores no initial content. Administrators can
create, revise, publish and withdraw bilingual plain text with revision checks
and an audit trail; verified professors can read published entries. The opt-in HTTP routes and rendered professor view use plain-text rendering;
independent review of these boundaries remains required.

The report prototype generates CSV and Unicode PDF from a professor's own
class and uses a configured font. Session-bound download routes now exist and
include local usernames where available; externally authenticated learners
have no display name yet. Font distribution, platform behavior and final export
security remain unqualified.

Academy SQLite service and DBIC schema connections use strict Unicode text
decoding. Invalid UTF-8 fails rather than being silently converted; existing
databases need a backed-up data audit and migration plan before any activation.
Custom DBIC connection hooks and additional serializers remain unqualified.
The professor material route returns plain text inside JSON; the current
rendered view uses text nodes and the route rechecks the professor role.

Remaining work includes defining and preparing the separate Linux readiness
check, resolving institutional verification policy, later-lesson progression,
approved question material, externally authenticated learner display names,
complete browser and security verification, provider and platform qualification,
dependency packaging, administrator recovery and independent review. No actual student records or real providers have been used.
# Professor verification request interface

Signed-in, chess-cleared learners may submit a request from the first lesson.
Their own current status is included in the protected progress response; the
interface re-reads that status after submitting and disables duplicate requests
while pending or verified. A lost or unavailable response is not reported as
approval. Verification remains an independent administrator decision; the
institutional evidence and review policy are still unresolved. No real user or
provider has been used in these tests.

# Administrator timing configuration

The private candidate permits an active administrator to change the study and
answer waits using the protected timing endpoint. The update compares the
previously viewed values and timing revision in the same transaction, records old and new values,
and does not change lesson or assessment availability. Existing open attempts
retain their previously snapshotted answer wait. The configured numeric maximum
is an implementation bound, not a prescribed study duration. Assessment
activation and later student lesson access remain separate unfinished work.

# Professor teaching materials

Verified professors may list lesson identities and view published teaching
materials and solutions in the selected language. Draft and withdrawn material
remains unavailable through the professor service; learner access is denied.
Displayed content is text, not executable markup. An administrator can create, edit, publish and withdraw bilingual materials;
edits return published content to draft, and revision checks reject stale saves.

# Learner progress view

The signed-in first lesson displays the session owner's lesson availability and
assessment attempts from the protected progress response. The interface keeps
later lessons labeled locked because their routes remain locked in this
candidate; it does not treat a progress flag as permission to open them.

# Administrator account state

An active administrator can suspend or reactivate an account using a
revision-like expected-state check. Changes are audited, advance the existing
authentication generation and do not revive old sessions after reactivation.
The last active verified administrator cannot be suspended. The prototype is
private and remains subject to independent security review.

# First assessment activation

An administrator can explicitly enable the first assessment only when its
lesson is available and exactly ten questions are approved. A bank change
that breaks that requirement automatically disables it in the same
transaction, and restoring the bank requires a new explicit activation.
Changes and automatic holds are audited. Later assessments remain locked.
No approved teaching questions or real student data are supplied.

# Course setup interface

An administrator may prepare the eleven-lesson structure using the audited
course setup operation. Repeating setup is a no-op; an inconsistent existing
course is rejected. Setup provides no question content, keeps assessments and
later lessons locked, and does not alter learner progress.

# Question revision and attempt preservation

Migration 018 adds a question revision and preserves existing attempt records.
Question edits and approvals require the previously observed revision. Editing
an approved question returns it to draft and, within the same transaction,
marks affected open attempts as interrupted and holds an incomplete assessment.
Interrupted attempts remain in history; once a complete bank is explicitly
approved and enabled, a learner can start a fresh attempt. Graded attempts are
not altered. A version-17 migration fixture verifies preserved attempts and
the replacement uniqueness rule. This remains pending independent review.

# Class and invitation administration

An administrator may archive or restore a class and revoke an invitation;
these actions are audited. Archiving by either the professor or administrator
revokes outstanding invitations. Restoration also revokes any legacy open
invitation so archived tokens cannot silently become usable again. Students,
other professors and stale administrator actions remain blocked.

# Administrator role changes

The administrator dashboard can grant or revoke administrator status only
for eligible accounts, using an expected-status check and an explicit warning.
An actual role change increments the target account's authentication generation,
so existing sessions do not silently gain or regain elevated access. The last
active verified administrator remains protected. New administrators must sign
in again; bootstrap remains an offline operation without default credentials.

# Professor withdrawal and sessions

The earlier private candidate allowed an existing professor session to regain
access if verification was withdrawn and later approved again. The candidate
now advances the target's authentication generation when verification is
withdrawn. A fresh sign-in is required; an older elevated session stays invalid
after reapproval. The original failing fixture and subsequent verification are
preserved for independent review.

Professor verification changes also require both the reviewed role status and
account authentication generation. This rejects an earlier withdrawal after
a newer request or reapproval, including when the role status later matches
again. The earlier failing case and the corrected tests are preserved.

Account suspension and administrator-role decisions also require the observed
authentication generation as well as the visible status. This prevents a stale
decision from applying after a role or account cycles back to the same status.
The initial two failing cases and corrected test results are preserved.

# Class revisions

Migration 020 adds a revision to each class and advances it for changes to
class details, invitation state or class membership. Professor edits and
archival, and administrator archive/restore operations, require the observed
revision. This prevents an earlier action from overwriting a newer edit or
archiving a restored class. Refreshing class details reloads the edit fields.
The previous failing cases and a version-19 upgrade test are preserved.

# Assessment bank revision

Migration 021 adds an assessment revision that advances when its questions,
approvals or availability change. First-assessment activation and withdrawal
require the observed revision as well as the visible state. An earlier enable
decision therefore cannot activate a different ten-question bank. Existing
questions are preserved by the upgrade; approved real questions are not
supplied. The initial failing case and successful checks are preserved.
