-- Gym plans by months, freezing and trial passes (docs/services/CLASSES.md §6): a batch can sell
-- 3, 6 or 12 months at once, let a paid member freeze for some days, and offer one trial day.
ALTER TABLE class_batches ADD COLUMN plans VARCHAR(100) NOT NULL DEFAULT '';
ALTER TABLE class_batches ADD COLUMN freeze_days SMALLINT NOT NULL DEFAULT 0;
ALTER TABLE class_batches ADD COLUMN trial_fee_paise INT NULL;
ALTER TABLE class_students ADD COLUMN plan_months TINYINT NOT NULL DEFAULT 1;
ALTER TABLE class_students ADD COLUMN frozen_from DATE NULL;
ALTER TABLE class_students ADD COLUMN frozen_until DATE NULL;
ALTER TABLE class_students ADD COLUMN freeze_used SMALLINT NOT NULL DEFAULT 0;
CREATE TABLE IF NOT EXISTS class_trials (
    id INT AUTO_INCREMENT PRIMARY KEY,
    batch_id INT NOT NULL,
    court_id INT NOT NULL,
    user_id INT NOT NULL,
    name VARCHAR(60) NOT NULL,
    on_date DATE NOT NULL,
    state VARCHAR(10) NOT NULL DEFAULT 'booked',
    created_at TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP,
    KEY idx_class_trials_batch (batch_id, on_date),
    KEY idx_class_trials_user (user_id, court_id)
);
