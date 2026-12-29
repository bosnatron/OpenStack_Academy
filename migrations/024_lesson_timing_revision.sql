ALTER TABLE academy_lessons ADD COLUMN timing_revision INTEGER NOT NULL DEFAULT 1 CHECK(timing_revision > 0);
CREATE TRIGGER academy_lesson_timing_revision AFTER UPDATE OF study_wait_seconds,answer_wait_seconds ON academy_lessons
WHEN OLD.study_wait_seconds IS NOT NEW.study_wait_seconds OR OLD.answer_wait_seconds IS NOT NEW.answer_wait_seconds
BEGIN UPDATE academy_lessons SET timing_revision=timing_revision+1 WHERE id=NEW.id; END;
