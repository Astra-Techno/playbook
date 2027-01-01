# Visits: home services

Draft, 25 Dec 2026. The third booking method for local businesses, after quotes (`WEDDING_SERVICES.md`) and appointments (`APPOINTMENTS.md`). These are businesses that come to the customer's home for a fixed-price job: AC service, plumbing, RO service, tank cleaning, deep cleaning, battery replacement. A customer picks the services, a day and an **arrival window**, and gives the address. The booking is confirmed straight away, and they pay after the work. These are the `visit` kinds in `BusinessCategory` (see `CATEGORIES.md`).

## 1. Who it is for, first

| Sector | Kinds now bookable | Example menu |
|---|---|---|
| Home services | AC service and repair, plumber, water purifier (RO) service, water tank and sump cleaning, home deep cleaning | AC service (split) 1 h ₹599 · Gas refill 1 h 30 min ₹2,500 · Tap or leak repair 30 min ₹199 · RO service 45 min ₹399 · Tank cleaning up to 1000 L 1 h 30 min ₹800 |
| Vehicles | Vehicle battery (comes to you) | Battery check 15 min ₹0 · Battery fitting 30 min ₹150 |

**Electrician** and **pest control** use the same engine. Customers can find one only once a KoCourt admin has checked its licence (`LICENCES.md`), as for health care.

## 2. How it works for a customer

1. They find a business from Home's Home services section (or Vehicles for batteries). Only businesses that travel to where the customer is are listed.
2. The business page shows the **menu**: each job with its usual time and price, and "Extra parts or work are agreed with you before they start".
3. They pick one or more jobs (up to 5).
4. They pick a day (today up to 30 days ahead) and an **arrival window**: two-hour windows from the business's opening (9–11 AM, 11 AM–1 PM…). A window shows as full when the business has no one free then. Today's windows start an hour from now.
5. They give the **address** (house, street, area; a landmark helps) and confirm the map spot, which starts at their location. A spot outside the business's area is refused before booking.
6. **Book**. It is confirmed at once. They **pay after the work**, to the person who comes.
7. It shows in Upcoming and Bookings with the window, the jobs, the total, Call and Cancel (free, until the window starts).
8. They are told when the business marks **On the way**, and reminded two hours before the window.

## 3. How it works for the business

- **Setup** (the same Business setup screen):
  - what it is
  - **visits it can make in each window** (people or teams working)
  - **how far it travels** (1 to 50 km from the business's location)
  - working hours and closed weekdays
- **Menu:** the same menu screen as appointments. Each job has a name, usual minutes and a price.
- **Visits** (a day list):
  - each visit by window, with the customer, the address with a map link, the jobs, the total, Call
  - **On the way** (the customer is told), **Done**, or **No one home**, and Cancel with a reason (the customer is told)
  - **Add a visit** for a phone call, with the customer's name, number and address
- **Stop taking bookings on a date:** the same blocked dates as appointments.

## 4. Decisions

| Question | Decision |
|---|---|
| Payment | **Pay after the work** (`collection_method = pay_at_venue`). No platform fee. Online payment comes later. Marked **Done**, its price counts in the owner's desk total |
| Confirmation | Instant: no approval and no quote |
| Time | **Arrival windows** of 2 hours from opening, ending by closing. Not an exact time: travel varies |
| How busy | **Visits per window** (1 to 20). A window is free while fewer visits than that are booked in it. How long the jobs take is shown, not counted: the business sets the number for its usual jobs |
| Where | The customer's address (text, required) and map spot (required). The spot must be within the business's travel distance, by straight-line distance from the business's location. A business without a location on the map can't take visits until it sets one |
| Today | Windows from an hour from now. Phone bookings by the business can be in the window that is under way |
| How far ahead | Up to 30 days |
| Several jobs | Up to 5 in one visit: prices add up |
| Extra work | Agreed with the customer on the spot. The app shows the listed total |
| Limits | Up to 2 upcoming visits per customer from one business, and up to 6 in all |
| Cancelling | The customer can cancel free until the window starts. The business can cancel with a reason, and the customer is told |
| Marks | **On the way** and **Done** from two hours before the window, **No one home** once it has started |
| Privacy | The business sees the address and number only for its own visits. Other customers never see them |
| Reminder | One push and notification 2 hours before the window (the hourly reminders script) |

## 5. How it is built

### Server (PR V1, done)

- **Bookings:** each visit is one row in `bookings` with `type = 'visit'`:
  - the team space (`sub_courts`, mode `shared`, capacity = visits per window), as appointments
  - start and end are the window
  - the total in `total_price`, `payment_status = 'pending'`, `collection_method = 'pay_at_venue'`
  - the jobs in `items` (JSON) and their names in `event_type`
  - the address in `venue_text`, the map spot in the new `visit_lat` and `visit_lng`
  - phone bookings carry `guest_name` and `guest_phone`
- **Menu:** the appointments' `appointment_services` table and endpoints, for both kinds.
- **Travel distance:** `booking_profiles.service_area_km`, as wedding services.
- `Visit` (`backend/src/Visit.php`): windows, the area check, booking under `SlotLock`, cancelling, marking, the day list, reminders. It reuses the appointment rules for hours, closed days and the menu.
- **`VisitController` endpoints:**
  - `GET /places/:id/windows?date&services=1,2`: arrival windows with room (public)
  - `POST /places/:id/visits` `{date, window, service_ids, address, lat, lng, note}`: a customer books. The team uses the same call with `customer_name` and `customer_phone`
  - `GET /places/:id/visits?date`: the business's day
  - `GET /visits/mine`, `GET /visits/:id`
  - `POST /visits/:id/cancel` `{reason}`: the customer or the business
  - `POST /visits/:id/mark` `{as: on_the_way|done|no_access}`: the business

### Business app (PR V2, done)

- **Business setup:** a fourth group of kinds, "A home service that goes to the customer's address". Visits per window, how far you travel, working hours and closed weekdays. No advance or GST. The readiness card names a missing map location.
- **Menu of jobs:** the appointments' menu screen in a home service's words, with common jobs for each kind one tap away.
- **Visits** (`visit_screens.dart`): the day by arrival window. Each visit shows who booked, the jobs, the total, the address and a map link, Call, and the marks On the way, Done and No one home. The business can cancel with a reason, and stop taking bookings on a date.
- **Add a visit:** a visit taken by phone, with the jobs, a window with room, the address, the name and the number.
- **Venue page:** quick actions Visits, Menu and Business setup.
- Tamil for all of it.

### Customer app (PR V3, done)

- **Lists:** the Home services section lists the businesses that come to the customer, with how far each travels.
- **Business page:** the salon page in a home service's words. "Comes to your address", the working hours, the jobs, a day strip, and the arrival windows (full ones greyed out). There is no Directions button, because they come to you.
- **Confirm:** the jobs, the window, the total to pay after the work, and the address. The spot is the area chosen on Home, or "Use my current location" (GPS). The sheet shows how far the spot is and won't book past their travel distance. The server checks the distance too.
- **Visit page** (`/visits/:id`): the state (Booked, On the way, Done, Missed, Cancelled), the window, the address, the jobs, Call, Cancel (until the window starts), and Book again.
- **Bookings and Upcoming:** a visit card with the business's icon. In Upcoming, "On the way now" leads once the business marks it.
- **Fix found on the walk:** a business with no details sent `details` as `[]`, which broke its page in the app. It is now always an object, and the apps read anything else as no details.

### Map pin (done)

In the confirm sheet, **Set the spot on a map** opens Google Maps (`visit_pin_screen.dart`). The customer moves the map under a fixed pin, and a circle shows how far the business travels. **Use this spot** works only inside that circle. The business's Map button already opens the exact spot.

The map shows only in Android and iOS builds made with a Maps key. Without one (local and web builds, or before the key exists), the sheet keeps "Use my current location".

**Setting up the key (once):**

1. In Google Cloud, in the same project as the Places key, enable **Maps SDK for Android** and **Maps SDK for iOS**. Map loads in the apps are free.
2. Create an API key and restrict it to those two SDKs, to the Android app `com.kocourt.player` (with the SHA-1 of the release signing key), and to the iOS bundle `com.kocourt.player`.
3. In GitHub, under Settings → Secrets and variables → Actions, add it as **`GOOGLE_MAPS_API_KEY`**.

CI (`build.yml`, `android.yml`, `ios.yml`) then passes the key to Android's manifest and iOS's Info.plist, and builds with `--dart-define=MAPS_ON=true`.

### Later

- Tamil in the customer app, for appointments and visits with the rest.

## 6. Urgent jobs today, and repeat visits

For plumbers, electricians, locksmiths and towing, and for RO and pest-control visits that come back every few months.

### Urgent today

- The business turns on **Take urgent jobs today**, picks how soon it arrives (1 h, 1 h 30 min or 2 h) and an urgent charge (₹0 to ₹2000). Setup body: `urgent: {minutes, fee}` or `null`.
- On today's windows reply, `urgent` is `{start, end, minutes, fee, free}`: from now until now plus those minutes. It is `null` on other days, before opening, in the last half hour before closing, on a closed weekday and when not taking bookings. `free` is false when every team is already out in that time.
- The customer picks **Urgent** above the windows. The booking body sends `urgent: true` instead of `window`. The charge goes on the bill as an item "Urgent visit".
- The business is told "URGENT visit now: …", and its day list marks it **Urgent**.
- Refusals: "They do not take urgent jobs", "They are not taking urgent jobs right now. Choose a window.", "Everyone is busy right now. Choose a window."

### Repeat visits

- The business offers **Every 3 months** and/or **Every 6 months**. Setup body: `repeat_months: [3, 6]`.
- When booking, the customer picks **How often?**: Just once, or one offered. Body: `repeat_months`.
- The ticket shows when the next one is due (`next_due`), with **Stop** (`POST /visits/:id/repeat {months: 0}`).
- From a week before it is due, the hourly reminders script sends once: "Time for your next visit from {place}". No reminder if they have booked there again since.

Built in `backend/src/VisitCare.php` (migration 078). Tests: `tests/visit_care_test.php`, `tests/visit_care_mysql_test.php`.
