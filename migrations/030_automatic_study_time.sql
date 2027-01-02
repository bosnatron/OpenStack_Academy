-- Preserve the total the old timer would have reported at migration time,
-- then stop projecting unconfirmed time. Earlier offline time cannot be
-- reconstructed from the old records.
UPDATE academy_study_time
SET accumulated_seconds=accumulated_seconds+MAX(0,CAST(strftime('%s','now') AS INTEGER)-running_since),
    running_since=NULL, revision=revision+1
WHERE running_since IS NOT NULL;

CREATE TABLE academy_study_activity_tabs (
  learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
  lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
  tab_token TEXT NOT NULL,
  last_seen INTEGER NOT NULL,
  last_interaction INTEGER NOT NULL,
  sequence INTEGER NOT NULL,
  closed INTEGER NOT NULL DEFAULT 0 CHECK(closed IN (0,1)),
  PRIMARY KEY (learner_id, tab_token)
);
CREATE INDEX academy_study_activity_last_seen ON academy_study_activity_tabs(last_seen);
CREATE TABLE academy_study_activity_clock (
  learner_id INTEGER PRIMARY KEY REFERENCES academy_learners(id),
  last_accounted INTEGER NOT NULL
);
