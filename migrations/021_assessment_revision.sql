ALTER TABLE academy_lessons ADD COLUMN assessment_revision INTEGER NOT NULL DEFAULT 1 CHECK(assessment_revision > 0);
CREATE TRIGGER academy_assessment_revision_question_insert AFTER INSERT ON assessment_questions
BEGIN UPDATE academy_lessons SET assessment_revision=assessment_revision+1 WHERE id=NEW.lesson_id; END;
CREATE TRIGGER academy_assessment_revision_question_delete AFTER DELETE ON assessment_questions
BEGIN UPDATE academy_lessons SET assessment_revision=assessment_revision+1 WHERE id=OLD.lesson_id; END;
CREATE TRIGGER academy_assessment_revision_question_update AFTER UPDATE OF lesson_id,approved,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice ON assessment_questions
WHEN OLD.lesson_id IS NOT NEW.lesson_id OR OLD.approved IS NOT NEW.approved OR OLD.prompt_bs IS NOT NEW.prompt_bs OR OLD.prompt_en IS NOT NEW.prompt_en
 OR OLD.choice1_bs IS NOT NEW.choice1_bs OR OLD.choice1_en IS NOT NEW.choice1_en OR OLD.choice2_bs IS NOT NEW.choice2_bs OR OLD.choice2_en IS NOT NEW.choice2_en
 OR OLD.choice3_bs IS NOT NEW.choice3_bs OR OLD.choice3_en IS NOT NEW.choice3_en OR OLD.choice4_bs IS NOT NEW.choice4_bs OR OLD.choice4_en IS NOT NEW.choice4_en OR OLD.correct_choice IS NOT NEW.correct_choice
BEGIN UPDATE academy_lessons SET assessment_revision=assessment_revision+1 WHERE id IN (OLD.lesson_id,NEW.lesson_id); END;
CREATE TRIGGER academy_assessment_revision_lesson_update AFTER UPDATE OF assessment_enabled,student_available ON academy_lessons
WHEN OLD.assessment_enabled IS NOT NEW.assessment_enabled OR OLD.student_available IS NOT NEW.student_available
BEGIN UPDATE academy_lessons SET assessment_revision=assessment_revision+1 WHERE id=NEW.id; END;
