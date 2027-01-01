-- Schema v66. A hall session can start the day before its date: a wedding package from the
-- reception (3 PM the day before) to after the muhurtham (2 PM on the wedding day). The session
-- shows and is priced on the wedding date, so muhurtham-day prices apply to it.
ALTER TABLE hall_sessions ADD COLUMN starts_day_before TINYINT(1) NOT NULL DEFAULT 0;
