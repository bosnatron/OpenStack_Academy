-- External subjects are scoped to the issuer, not joined by email address.
CREATE TABLE academy_external_identities (
    issuer TEXT NOT NULL,
    subject TEXT NOT NULL,
    account_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    PRIMARY KEY(issuer,subject)
);
