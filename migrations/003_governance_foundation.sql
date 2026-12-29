-- Audit records for administrative actions; credentials and tokens are excluded.
CREATE TABLE academy_admin_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    action TEXT NOT NULL,
    target_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
