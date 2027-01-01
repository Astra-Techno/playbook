-- Courses (docs/services/CLASSES.md §7): a batch can be a course of a set number of classes for one
-- price, like 15 driving classes with the learner's licence included. The team marks each class done.
ALTER TABLE class_batches ADD COLUMN course_sessions SMALLINT NULL;
ALTER TABLE class_batches ADD COLUMN course_note VARCHAR(120) NULL;
ALTER TABLE class_students ADD COLUMN sessions_done SMALLINT NOT NULL DEFAULT 0;
ALTER TABLE class_students ADD COLUMN finished_on DATE NULL;
