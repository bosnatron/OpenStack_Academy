-- Existing authenticated session history suppresses a first-login notice for
-- accounts that have already signed in. New first logins are claimed atomically.
CREATE TABLE academy_learner_first_login (
 account_id INTEGER PRIMARY KEY REFERENCES academy_accounts(id)
);
INSERT INTO academy_learner_first_login(account_id)
SELECT DISTINCT account_id FROM academy_authenticated_sessions;
