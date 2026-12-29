CREATE TABLE academy_lesson_timing_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
    old_study_wait INTEGER NOT NULL,
    new_study_wait INTEGER NOT NULL,
    old_answer_wait INTEGER NOT NULL,
    new_answer_wait INTEGER NOT NULL,
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
