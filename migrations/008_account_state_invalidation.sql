-- Apply in full on the dedicated migration connection.
CREATE TRIGGER academy_invalidate_challenges_on_account_disable
AFTER UPDATE OF active,identity_verified ON academy_accounts
WHEN (OLD.active=1 AND NEW.active=0) OR (OLD.identity_verified=1 AND NEW.identity_verified=0)
BEGIN
    UPDATE academy_verification_challenges SET state='revoked'
      WHERE account_id=NEW.id AND state='open';
END;
CREATE TRIGGER academy_invalidate_challenges_on_identity_disable
AFTER UPDATE OF enabled ON academy_local_identities
WHEN OLD.enabled=1 AND NEW.enabled=0
BEGIN
    UPDATE academy_verification_challenges SET state='revoked'
      WHERE account_id=NEW.account_id AND state='open';
END;
