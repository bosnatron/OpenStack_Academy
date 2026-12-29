-- Revocation counters are consulted by the future server-side session guard.
ALTER TABLE academy_accounts ADD COLUMN auth_generation INTEGER NOT NULL DEFAULT 0;
CREATE TRIGGER academy_generation_on_account_state
AFTER UPDATE OF active,identity_verified ON academy_accounts
WHEN OLD.active IS NOT NEW.active OR OLD.identity_verified IS NOT NEW.identity_verified
BEGIN
    UPDATE academy_accounts SET auth_generation=auth_generation+1 WHERE id=NEW.id;
END;
CREATE TRIGGER academy_generation_on_local_identity
AFTER UPDATE OF username,password_hash,contact_email,enabled ON academy_local_identities
WHEN OLD.password_hash IS NOT NEW.password_hash OR
     OLD.username COLLATE BINARY IS NOT NEW.username COLLATE BINARY OR
     OLD.contact_email COLLATE BINARY IS NOT NEW.contact_email COLLATE BINARY OR
     OLD.enabled IS NOT NEW.enabled
BEGIN
    UPDATE academy_accounts SET auth_generation=auth_generation+1 WHERE id=NEW.account_id;
END;
CREATE TRIGGER academy_generation_on_local_identity_delete
AFTER DELETE ON academy_local_identities
BEGIN
    UPDATE academy_accounts SET auth_generation=auth_generation+1 WHERE id=OLD.account_id;
END;
