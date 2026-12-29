-- Authorization records contain session ID digests, never passwords or tokens.
CREATE TABLE academy_authenticated_sessions (
    id_digest TEXT PRIMARY KEY,
    account_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    generation INTEGER NOT NULL CHECK(generation>=0),
    issued_at INTEGER NOT NULL,
    last_seen INTEGER NOT NULL,
    revoked INTEGER NOT NULL DEFAULT 0 CHECK(revoked IN (0,1))
);
