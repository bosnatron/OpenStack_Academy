CREATE TABLE academy_assessment_state_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
    old_enabled INTEGER NOT NULL CHECK(old_enabled IN (0,1)),
    new_enabled INTEGER NOT NULL CHECK(new_enabled IN (0,1)),
    reason TEXT NOT NULL CHECK(reason IN ('administrator','bank_changed')),
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
