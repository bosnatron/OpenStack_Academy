CREATE TABLE academy_admin_school_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    class_id INTEGER NOT NULL REFERENCES academy_classes(id),
    invitation_id INTEGER REFERENCES academy_invitations(id),
    action TEXT NOT NULL CHECK(action IN ('class_archive','class_restore','invitation_revoke')),
    revoked_invitations INTEGER NOT NULL DEFAULT 0 CHECK(revoked_invitations >= 0),
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
