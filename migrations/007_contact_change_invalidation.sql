-- Execute as one SQL statement; the trigger body includes a semicolon.
CREATE TRIGGER academy_invalidate_challenges_on_contact_change
AFTER UPDATE OF contact_email ON academy_local_identities
WHEN OLD.contact_email COLLATE BINARY IS NOT NEW.contact_email COLLATE BINARY
BEGIN
    UPDATE academy_verification_challenges SET state='revoked'
      WHERE account_id=NEW.account_id AND state='open';
END;
