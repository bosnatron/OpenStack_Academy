-- Previous records did not retain snapshots; NULL preserves that uncertainty.
ALTER TABLE academy_admin_class_edit_audit ADD COLUMN old_values TEXT;
ALTER TABLE academy_admin_class_edit_audit ADD COLUMN new_values TEXT;
