-- Delivery and request endpoints are not implemented by this table.
CREATE TABLE academy_verification_challenges (
    id INTEGER PRIMARY KEY,
    account_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    purpose TEXT NOT NULL CHECK(purpose IN ('create_password','reset_password')),
    token_digest TEXT NOT NULL UNIQUE,
    delivery_email TEXT NOT NULL,
    expires_at INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'open' CHECK(state IN ('open','used','revoked')),
    consumed_at INTEGER,
    CHECK ((state='used' AND consumed_at IS NOT NULL) OR (state<>'used' AND consumed_at IS NULL))
);
CREATE UNIQUE INDEX academy_one_open_challenge ON academy_verification_challenges(account_id,purpose) WHERE state='open';
