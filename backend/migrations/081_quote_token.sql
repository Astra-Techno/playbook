-- Longer date holds and a token advance (docs/services/WEDDING_SERVICES.md §10): a quote can hold
-- the dates for 7 or 14 days, and ask a small token instead of the usual advance to block a date.
ALTER TABLE hall_enquiries ADD COLUMN token_paise INT NULL;
