CREATE TABLE academy_admin_class_edit_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    class_id INTEGER NOT NULL REFERENCES academy_classes(id),
    old_revision INTEGER NOT NULL,
    new_revision INTEGER NOT NULL,
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
