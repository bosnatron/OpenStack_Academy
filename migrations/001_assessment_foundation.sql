-- Assessment-only foundation. No accounts or assessments are provisioned here.
-- The caller must enable SQLite foreign_keys on every connection.
CREATE TABLE academy_accounts (
    id INTEGER PRIMARY KEY,
    active INTEGER NOT NULL DEFAULT 1 CHECK(active IN (0,1)),
    identity_verified INTEGER NOT NULL DEFAULT 0 CHECK(identity_verified IN (0,1))
);
CREATE TABLE academy_account_roles (
    account_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    role TEXT NOT NULL CHECK(role IN ('learner','professor','administrator')),
    status TEXT NOT NULL CHECK(status IN ('pending','active','revoked')),
    PRIMARY KEY(account_id,role)
);
CREATE TABLE academy_learners (
    id INTEGER PRIMARY KEY REFERENCES academy_accounts(id)
);
CREATE TABLE academy_classes (
    id INTEGER PRIMARY KEY,
    professor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    school TEXT NOT NULL, city TEXT NOT NULL, grade TEXT NOT NULL,
    academic_year TEXT NOT NULL, language TEXT NOT NULL CHECK(language IN ('bs','en')),
    course TEXT NOT NULL, capacity INTEGER NOT NULL CHECK(capacity > 0),
    active INTEGER NOT NULL DEFAULT 1 CHECK(active IN (0,1))
);
CREATE TABLE academy_class_members (
    class_id INTEGER NOT NULL REFERENCES academy_classes(id),
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    joined_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
    PRIMARY KEY(class_id,learner_id)
);
CREATE TABLE academy_professor_verifications (
    professor_id INTEGER PRIMARY KEY REFERENCES academy_accounts(id),
    status TEXT NOT NULL CHECK(status IN ('pending','verified','revoked')),
    reviewed_by INTEGER REFERENCES academy_accounts(id),
    reviewed_at INTEGER,
    CHECK (status <> 'verified' OR (reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL))
);
CREATE TABLE academy_lessons (
    id INTEGER PRIMARY KEY,
    position INTEGER NOT NULL UNIQUE CHECK(position > 0),
    next_lesson_id INTEGER REFERENCES academy_lessons(id),
    assessment_enabled INTEGER NOT NULL DEFAULT 0 CHECK(assessment_enabled IN (0,1)),
    student_available INTEGER NOT NULL DEFAULT 0 CHECK(student_available IN (0,1)),
    study_wait_seconds INTEGER NOT NULL DEFAULT 0 CHECK(study_wait_seconds >= 0),
    answer_wait_seconds INTEGER NOT NULL DEFAULT 0 CHECK(answer_wait_seconds >= 0)
);
CREATE TABLE academy_progress (
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
    unlocked INTEGER NOT NULL DEFAULT 0 CHECK(unlocked IN (0,1)),
    PRIMARY KEY(learner_id,lesson_id)
);
CREATE TABLE academy_study_sessions (
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
    started_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
    PRIMARY KEY(learner_id,lesson_id)
);
CREATE TABLE assessment_questions (
    id INTEGER PRIMARY KEY,
    lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
    prompt_bs TEXT NOT NULL, prompt_en TEXT NOT NULL,
    choice1_bs TEXT NOT NULL, choice1_en TEXT NOT NULL,
    choice2_bs TEXT NOT NULL, choice2_en TEXT NOT NULL,
    choice3_bs TEXT NOT NULL, choice3_en TEXT NOT NULL,
    choice4_bs TEXT NOT NULL, choice4_en TEXT NOT NULL,
    correct_choice INTEGER NOT NULL CHECK(correct_choice BETWEEN 1 AND 4),
    approved INTEGER NOT NULL DEFAULT 0 CHECK(approved IN (0,1))
);
CREATE TABLE assessment_attempts (
    id INTEGER PRIMARY KEY,
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
    class_id INTEGER REFERENCES academy_classes(id),
    state TEXT NOT NULL DEFAULT 'open' CHECK(state IN ('open','graded')),
    answer_wait_seconds INTEGER NOT NULL DEFAULT 0 CHECK(answer_wait_seconds >= 0),
    score INTEGER CHECK(score BETWEEN 0 AND 10),
    result TEXT CHECK(result IN ('FAIL','PASS','ALMOST PERFECT','PERFECT')),
    started_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
    graded_at INTEGER,
    CHECK ((state='open' AND score IS NULL AND result IS NULL AND graded_at IS NULL)
        OR (state='graded' AND score IS NOT NULL AND result IS NOT NULL AND graded_at IS NOT NULL))
);
CREATE UNIQUE INDEX assessment_one_open_attempt ON assessment_attempts(learner_id,lesson_id,COALESCE(class_id,0)) WHERE state='open';
CREATE TABLE assessment_attempt_items (
    attempt_id INTEGER NOT NULL REFERENCES assessment_attempts(id),
    sequence INTEGER NOT NULL CHECK(sequence BETWEEN 1 AND 10),
    question_id INTEGER NOT NULL REFERENCES assessment_questions(id),
    prompt_bs TEXT NOT NULL, prompt_en TEXT NOT NULL,
    choice1_bs TEXT NOT NULL, choice1_en TEXT NOT NULL,
    choice2_bs TEXT NOT NULL, choice2_en TEXT NOT NULL,
    choice3_bs TEXT NOT NULL, choice3_en TEXT NOT NULL,
    choice4_bs TEXT NOT NULL, choice4_en TEXT NOT NULL,
    correct_choice INTEGER NOT NULL CHECK(correct_choice BETWEEN 1 AND 4),
    selected_choice INTEGER CHECK(selected_choice BETWEEN 1 AND 4),
    presented_at INTEGER, answered_at INTEGER,
    PRIMARY KEY(attempt_id,sequence), UNIQUE(attempt_id,question_id)
);
