-- Schema v52: one family's enquiry sent to several businesses of one kind at once
-- ("send to 3 caterers"). Each business gets its own enquiry; they share a request key, and
-- paying one quote withdraws the others.
ALTER TABLE hall_enquiries ADD COLUMN request_key VARCHAR(32) NULL DEFAULT NULL;
ALTER TABLE hall_enquiries ADD INDEX idx_enquiry_request (request_key);
