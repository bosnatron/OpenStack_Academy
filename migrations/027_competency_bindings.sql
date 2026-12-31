-- Bind each permanent competency to an existing lesson identity once. The
-- relationship never depends on the lesson's subsequent display position.
CREATE TABLE academy_competency_bindings (
    competency_id TEXT PRIMARY KEY CHECK(competency_id IN (
      'linux.safe_start','linux.pathfinder','vim.text_editor',
      'tmux.session_manager','lynx.terminal_explorer','web.local_server',
      'database.builder','perl.first_programs','cpan.module_explorer',
      'dancer2.web_app_builder','git.version_keeper')),
    lesson_id INTEGER NOT NULL UNIQUE REFERENCES academy_lessons(id) ON DELETE CASCADE
);
-- Existing installations contain no lesson names in their database. Bind only
-- a complete original eleven-lesson linked course; leave partial/changed courses
-- unbound rather than infer their identity from incomplete data.
WITH original(competency_id,initial_position) AS (VALUES
 ('linux.safe_start',1),('linux.pathfinder',2),('vim.text_editor',3),
 ('tmux.session_manager',4),('lynx.terminal_explorer',5),('web.local_server',6),
 ('database.builder',7),('perl.first_programs',8),('cpan.module_explorer',9),
 ('dancer2.web_app_builder',10),('git.version_keeper',11))
INSERT INTO academy_competency_bindings(competency_id,lesson_id)
SELECT original.competency_id,lesson.id FROM original JOIN academy_lessons lesson ON lesson.position=original.initial_position
WHERE (SELECT COUNT(*) FROM academy_lessons)=11
  AND (SELECT COUNT(*) FROM academy_lessons current JOIN academy_lessons next
       ON next.position=current.position+1 AND current.next_lesson_id=next.id
       WHERE current.position BETWEEN 1 AND 10)=10
  AND (SELECT COUNT(*) FROM academy_lessons WHERE position=11 AND next_lesson_id IS NULL)=1;

-- Rubrics are versioned. New versions require explicit administrator approval;
-- no practical exercise is pre-approved by this migration.
CREATE TABLE academy_practical_rubrics (
    id INTEGER PRIMARY KEY,
    competency_id TEXT NOT NULL REFERENCES academy_competency_bindings(competency_id),
    version INTEGER NOT NULL CHECK(version>0),
    revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
    instructions_bs TEXT NOT NULL,
    instructions_en TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','approved','withdrawn')),
    authored_by INTEGER NOT NULL REFERENCES academy_accounts(id),
    approved_by INTEGER REFERENCES academy_accounts(id),
    approved_at INTEGER,
    UNIQUE(competency_id,version),
    CHECK((status='draft' AND approved_by IS NULL AND approved_at IS NULL)
       OR (status IN ('approved','withdrawn') AND approved_by IS NOT NULL AND approved_at IS NOT NULL))
);
CREATE UNIQUE INDEX academy_one_approved_rubric ON academy_practical_rubrics(competency_id) WHERE status='approved';
CREATE UNIQUE INDEX academy_one_draft_rubric ON academy_practical_rubrics(competency_id) WHERE status='draft';
CREATE TABLE academy_rubric_audit (
    id INTEGER PRIMARY KEY,
    rubric_id INTEGER NOT NULL REFERENCES academy_practical_rubrics(id),
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    action TEXT NOT NULL CHECK(action IN ('draft','update','approve','withdraw')),
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
-- Only work voluntarily submitted for review is recorded; no device activity is collected.
CREATE TABLE academy_practical_submissions (
    id INTEGER PRIMARY KEY,
    competency_id TEXT NOT NULL REFERENCES academy_competency_bindings(competency_id),
    rubric_id INTEGER NOT NULL REFERENCES academy_practical_rubrics(id),
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    class_id INTEGER NOT NULL REFERENCES academy_classes(id),
    submitted_work TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','approved','rejected','superseded')),
    revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
    submitted_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
    reviewed_by INTEGER REFERENCES academy_accounts(id),
    reviewed_at INTEGER,
    CHECK((status IN ('pending','superseded') AND reviewed_by IS NULL AND reviewed_at IS NULL)
       OR (status IN ('approved','rejected') AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL))
);
CREATE UNIQUE INDEX academy_one_pending_practical ON academy_practical_submissions(learner_id,competency_id,class_id) WHERE status='pending';
CREATE TABLE academy_achievements (
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    competency_id TEXT NOT NULL REFERENCES academy_competency_bindings(competency_id),
    submission_id INTEGER NOT NULL REFERENCES academy_practical_submissions(id),
    assessment_attempt_id INTEGER NOT NULL REFERENCES assessment_attempts(id),
    awarded_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
    PRIMARY KEY(learner_id,competency_id)
);
CREATE TABLE academy_achievement_medals (
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    medal_id TEXT NOT NULL CHECK(medal_id IN ('medal.linux_foundations','medal.terminal_and_systems','medal.perl_builder','medal.perlacademy_graduate')),
    awarded_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
    PRIMARY KEY(learner_id,medal_id)
);
