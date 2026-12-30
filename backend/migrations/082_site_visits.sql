-- Doc item 10: a site visit before the quote, for painters, masons, interior designers, CCTV, solar and other home work.
-- The customer asks for a day and a part of the day; the business confirms a visit time, then sends the price.
ALTER TABLE hall_enquiries ADD COLUMN visit_on DATE NULL DEFAULT NULL;
ALTER TABLE hall_enquiries ADD COLUMN visit_window VARCHAR(10) NULL DEFAULT NULL;
ALTER TABLE hall_enquiries ADD COLUMN visit_at DATETIME NULL DEFAULT NULL;
