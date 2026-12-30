-- Existing account registration dates are unknown; never infer historical dates.
ALTER TABLE academy_accounts ADD COLUMN registered_at INTEGER;
CREATE TRIGGER academy_record_registration AFTER INSERT ON academy_accounts
BEGIN
  UPDATE academy_accounts SET registered_at=CAST(strftime('%s','now') AS INTEGER) WHERE id=NEW.id;
END;
CREATE TABLE academy_study_time (
  id INTEGER PRIMARY KEY,
  learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
  lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
  started_at INTEGER NOT NULL,
  accumulated_seconds INTEGER NOT NULL DEFAULT 0 CHECK(accumulated_seconds >= 0),
  running_since INTEGER,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision > 0),
  UNIQUE(learner_id,lesson_id)
);
