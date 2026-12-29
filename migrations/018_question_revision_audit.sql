ALTER TABLE assessment_questions ADD COLUMN revision INTEGER NOT NULL DEFAULT 1 CHECK(revision > 0);
ALTER TABLE assessment_attempts ADD COLUMN invalidated INTEGER NOT NULL DEFAULT 0 CHECK(invalidated IN (0,1));
DROP INDEX assessment_one_open_attempt;
CREATE UNIQUE INDEX assessment_one_open_attempt ON assessment_attempts(learner_id,lesson_id,COALESCE(class_id,0)) WHERE state='open' AND invalidated=0;
CREATE TABLE academy_question_revision_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    question_id INTEGER NOT NULL REFERENCES assessment_questions(id),
    old_revision INTEGER NOT NULL,
    new_revision INTEGER NOT NULL,
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
