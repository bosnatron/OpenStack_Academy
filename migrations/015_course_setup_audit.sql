-- Metadata only; course setup itself is an explicit administrator action.
CREATE TABLE academy_course_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    action TEXT NOT NULL CHECK(action IN ('initialize')),
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
