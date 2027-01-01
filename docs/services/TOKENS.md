# Tokens for clinics

Clinics, dentists, eye clinics, Siddha clinics and vets in Tamil Nadu mostly do not give exact
times. A patient takes a **token number** for a **session** (morning or evening), comes a little
before their estimated time, and waits to be called. This adds that way of booking, in the
customer app, the business app and the website, with Tamil.

## 1. For the patient

- The clinic page shows **Choose a session** in place of times. Each session card says its hours,
  the next token, its estimated time and how many are left: "Next: token 13 · about 11 AM · 17 left".
  A full or finished session says so and cannot be chosen.
- Services are optional (a clinic may list "Consultation ₹300", or nothing).
- **Take token** asks for a note for the doctor. Nothing is paid online: the fee is paid at the
  clinic.
- The ticket shows the **token number**, **about** (the estimated time) and a live line:
  "Evening · Now serving token 2 · 4 ahead of you", or "Your turn now". Refresh updates it.
- Notifications: **"your turn, token 7"** when the clinic calls them, and **"token 7 soon"** when
  3 patients are ahead, so they can start coming.
- Up to 7 days ahead, one token per session for each patient.

## 2. For the clinic

- **Business setup → Give tokens instead of times** (only for the five clinic kinds). Minutes per
  patient (3 to 60, used only for the estimate) and up to 3 sessions, each with a name, start, end
  and how many tokens (1 to 200). Turning it off goes back to exact times.
- **The day's list** shows a card for each session: "Now serving 7 · 13 given", with
  **Call next** (calls the next waiting token, skipping cancelled ones, and tells the patient) and
  **Walk-in** (gives the next token to someone at the desk, by name).
- Each token is still an appointment in the list ("Token 7 · about 6 PM"), with check-in, done
  and missed as before.

## 3. Rules

- Token numbers are never given twice in a session, even after a cancellation.
- Estimated time = session start + (token − 1) × minutes per patient. Once calling has started,
  it is never earlier than now + (tokens ahead) × minutes.
- Patients see today and up to 7 days ahead; the clinic's team can also look back at past days.
- Exact-time booking is refused at a token clinic ("This clinic gives tokens. Choose a session.").

## 4. How it is built

- Migration `075_clinic_tokens.sql` (schema v68): `booking_profiles.token_setup` (JSON),
  `bookings.token_no / token_session / token_date`, and a `token_queue` table holding who is being
  served in each session.
- `backend/src/ClinicToken.php`: setup cleaning, estimates, the day's sessions, booking, Call next.
- Routes: `GET /places/:id/tokens?date=` (public), `POST /places/:id/tokens` (a patient, or the team
  for a walk-in with `customer_name`), `POST /places/:id/tokens/next` (team).
- `GET /places/:id/appointments` adds `queues`; each appointment's view adds `token`
  `{no, session, serving, ahead, estimate}`.
- Tests: `backend/tests/clinic_token_test.php` and `clinic_token_mysql_test.php`, plus app tests.
