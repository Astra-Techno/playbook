-- Schema v50: businesses priced per job (caterers, decorators, photographers…,
-- BusinessCategory model 'quote'). They use the hall tables: a booking profile, one shared
-- space whose capacity is how many events they cover at once, and enquiries.
-- A starting price and how far the business travels, for its listing:
ALTER TABLE booking_profiles ADD COLUMN price_from_paise INT NULL DEFAULT NULL;
ALTER TABLE booking_profiles ADD COLUMN service_area_km INT NULL DEFAULT NULL;
-- Where the event is: a place in the app, or an address the family typed.
ALTER TABLE hall_enquiries ADD COLUMN venue_court_id INT NULL DEFAULT NULL;
ALTER TABLE hall_enquiries ADD COLUMN venue_text VARCHAR(200) NULL DEFAULT NULL;
