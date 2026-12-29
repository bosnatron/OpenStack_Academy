-- Existing identities are not implicitly approved for independent study.
CREATE TABLE academy_independent_admission (
    learner_id INTEGER PRIMARY KEY REFERENCES academy_learners(id),
    status TEXT NOT NULL CHECK(status IN ('approved','revoked')),
    revision INTEGER NOT NULL CHECK(revision > 0),
    reviewed_by INTEGER NOT NULL REFERENCES academy_accounts(id),
    reviewed_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
CREATE TABLE academy_admission_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    learner_id INTEGER NOT NULL REFERENCES academy_learners(id),
    old_status TEXT NOT NULL CHECK(old_status IN ('pending','approved','revoked')),
    new_status TEXT NOT NULL CHECK(new_status IN ('approved','revoked')),
    revision INTEGER NOT NULL,
    changed_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
