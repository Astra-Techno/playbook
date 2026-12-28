-- Schema v59: a double tap on Pay never starts two payments.
-- Each checkout sends one idempotency_key. A repeat with the same key from the same person
-- gets the order already made (and its Cashfree session) instead of a second order.
ALTER TABLE payments ADD COLUMN idempotency_key VARCHAR(64) NULL DEFAULT NULL;
ALTER TABLE payments ADD COLUMN payment_session_id VARCHAR(255) NULL DEFAULT NULL;
CREATE UNIQUE INDEX uq_payments_user_idempotency ON payments (user_id, idempotency_key);
