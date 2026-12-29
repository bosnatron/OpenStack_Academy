-- Internal, inactive foundation only. No account is provisioned here.
CREATE TABLE academy_local_identities (
    account_id INTEGER PRIMARY KEY REFERENCES academy_accounts(id),
    username TEXT NOT NULL COLLATE NOCASE UNIQUE,
    contact_email TEXT NOT NULL COLLATE NOCASE UNIQUE,
    password_hash TEXT,
    enabled INTEGER NOT NULL DEFAULT 1 CHECK(enabled IN (0,1))
);
