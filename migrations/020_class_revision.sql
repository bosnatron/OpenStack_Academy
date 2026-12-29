ALTER TABLE academy_classes ADD COLUMN revision INTEGER NOT NULL DEFAULT 1 CHECK(revision > 0);
CREATE TRIGGER academy_class_revision_details AFTER UPDATE OF active,school,city,grade,academic_year,language,course,capacity ON academy_classes
WHEN OLD.active IS NOT NEW.active OR OLD.school IS NOT NEW.school OR OLD.city IS NOT NEW.city OR OLD.grade IS NOT NEW.grade
 OR OLD.academic_year IS NOT NEW.academic_year OR OLD.language IS NOT NEW.language OR OLD.course IS NOT NEW.course OR OLD.capacity IS NOT NEW.capacity
BEGIN UPDATE academy_classes SET revision=revision+1 WHERE id=NEW.id; END;
CREATE TRIGGER academy_class_revision_invite_insert AFTER INSERT ON academy_invitations
BEGIN UPDATE academy_classes SET revision=revision+1 WHERE id=NEW.class_id; END;
CREATE TRIGGER academy_class_revision_invite_update AFTER UPDATE OF state,expires_at,used_by ON academy_invitations
WHEN OLD.state IS NOT NEW.state OR OLD.expires_at IS NOT NEW.expires_at OR OLD.used_by IS NOT NEW.used_by
BEGIN UPDATE academy_classes SET revision=revision+1 WHERE id=NEW.class_id; END;
CREATE TRIGGER academy_class_revision_invite_move AFTER UPDATE OF class_id ON academy_invitations
WHEN OLD.class_id IS NOT NEW.class_id
BEGIN UPDATE academy_classes SET revision=revision+1 WHERE id IN (OLD.class_id,NEW.class_id); END;
CREATE TRIGGER academy_class_revision_invite_delete AFTER DELETE ON academy_invitations
BEGIN UPDATE academy_classes SET revision=revision+1 WHERE id=OLD.class_id; END;
CREATE TRIGGER academy_class_revision_member_insert AFTER INSERT ON academy_class_members
BEGIN UPDATE academy_classes SET revision=revision+1 WHERE id=NEW.class_id; END;
CREATE TRIGGER academy_class_revision_member_delete AFTER DELETE ON academy_class_members
BEGIN UPDATE academy_classes SET revision=revision+1 WHERE id=OLD.class_id; END;
