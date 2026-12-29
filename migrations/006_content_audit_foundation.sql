-- Audit metadata only; question text and answer keys are not copied here.
CREATE TABLE academy_content_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    action TEXT NOT NULL CHECK(action IN ('question_create','question_approve','question_withdraw')),
    question_id INTEGER NOT NULL REFERENCES assessment_questions(id),
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
