-- Reorder only lessons already bound to permanent competencies. Incomplete or
-- ambiguous existing courses stop the migration; they are never guessed.
CREATE TEMP TABLE academy_order_guard (ok INTEGER NOT NULL CHECK(ok=1));
INSERT INTO academy_order_guard(ok)
SELECT CASE WHEN (SELECT COUNT(*) FROM academy_lessons)=0 OR
 ((SELECT COUNT(*) FROM academy_lessons)=11 AND
  (SELECT COUNT(*) FROM academy_competency_bindings)=11) THEN 1 ELSE 0 END;
DROP TABLE academy_order_guard;
UPDATE academy_lessons SET position=position+(SELECT MAX(position)+11 FROM academy_lessons)
WHERE (SELECT COUNT(*) FROM academy_competency_bindings)=11;
UPDATE academy_lessons SET position=(SELECT CASE b.competency_id
 WHEN 'linux.safe_start' THEN 1 WHEN 'linux.pathfinder' THEN 2
 WHEN 'vim.text_editor' THEN 3 WHEN 'tmux.session_manager' THEN 4
 WHEN 'lynx.terminal_explorer' THEN 5 WHEN 'perl.first_programs' THEN 6
 WHEN 'cpan.module_explorer' THEN 7 WHEN 'git.version_keeper' THEN 8
 WHEN 'web.local_server' THEN 9 WHEN 'database.builder' THEN 10
 WHEN 'dancer2.web_app_builder' THEN 11 END
 FROM academy_competency_bindings b WHERE b.lesson_id=academy_lessons.id)
WHERE (SELECT COUNT(*) FROM academy_competency_bindings)=11;
UPDATE academy_lessons SET next_lesson_id=(SELECT n.id FROM academy_lessons n WHERE n.position=academy_lessons.position+1)
WHERE (SELECT COUNT(*) FROM academy_competency_bindings)=11;
