-- Keys are keyed digests; raw usernames and network addresses are not stored.
CREATE TABLE academy_auth_rate_limits (
    bucket_digest TEXT PRIMARY KEY,
    window_start INTEGER NOT NULL,
    expires_at INTEGER NOT NULL,
    request_count INTEGER NOT NULL CHECK(request_count>=0)
);
CREATE INDEX academy_auth_rate_limits_expiry ON academy_auth_rate_limits(expires_at);
