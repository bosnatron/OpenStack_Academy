-- Class invitation storage; accounts, classes and membership are in migration 001.
CREATE TABLE academy_invitations (
    id INTEGER PRIMARY KEY,
    class_id INTEGER NOT NULL REFERENCES academy_classes(id),
    token_digest TEXT NOT NULL UNIQUE,
    expires_at INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'open' CHECK(state IN ('open','used','revoked')),
    used_by INTEGER REFERENCES academy_learners(id),
    CHECK ((state='used' AND used_by IS NOT NULL) OR (state<>'used' AND used_by IS NULL))
);
