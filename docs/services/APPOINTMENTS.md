# Appointments: vehicles and beauty

Draft, 25 Dec 2026. The second booking method for local businesses, after the quote engine (`WEDDING_SERVICES.md`). These are businesses that sell a person's or a bay's time for a fixed-price service. A customer picks the services, a day and a start time, and the booking is confirmed straight away. These are the `appointment` kinds in `BusinessCategory` (see `CATEGORIES.md`).

## 1. Who it is for, first

| Sector | Kinds now bookable | Example menu |
|---|---|---|
| Vehicles | Car service, bike and scooter service, bike and car wash, tyres and puncture | General service 3 h ₹2,500 · Water wash 30 min ₹150 · Puncture 20 min ₹100 |
| Beauty | Salon, beauty parlour, barber shop | Haircut 30 min ₹150 · Shave 15 min ₹60 · Facial 1 h ₹600 |

Astrology and horoscope matching is an appointment kind too (in Weddings and events), so it opens with them.

The **health** kinds (clinic, dentist, lab tests, Siddha and Ayurveda, physiotherapy) use the same engine. Customers can find one only once a KoCourt admin has checked its registration (`LICENCES.md`).

## 2. How it works for a customer

1. They find a salon or a garage near them from the Home section (Beauty or Vehicles), as with every section.
2. The business page shows the **menu**: each service with its time and price.
3. They pick one or more services (up to 5). The total time and price add up.
4. They pick a day (today up to 30 days ahead) and see the **start times** that are free for that length, every 15 minutes, morning, afternoon and evening.
5. They tap a time and **Book**. It is confirmed at once. They **pay at the shop**.
6. It shows in Upcoming on Home and in Bookings, with the time, the services and the total, Call and Directions, and **Cancel** (free, until the start).
7. They are reminded two hours before.

## 3. How it works for the business

- **Setup** (the same Business setup screen):
  - what it is
  - **how many customers it serves at once** (chairs, bays, doctors)
  - its opening hours
  - the days it is closed each week
  - its details (pickup and drop, men or women…)
- **Menu:** add, change, reorder or hide a service. Each service has a name, minutes (5 to 480) and a price. At least one service is needed before customers can book.
- **Today** (a day list):
  - each appointment by time, with the customer, the services, the total and Call
  - **Arrived**, **Done** or **No-show**, and Cancel with a reason (the customer is told)
  - **Add a booking** for a phone call or a walk-in, which takes the same room as an app booking
  - left and right arrows for other days
- **Stop taking bookings on a date:** the same blocked dates as services.

## 4. Decisions

| Question | Decision |
|---|---|
| Payment | **Pay at the shop** for now (`collection_method = pay_at_venue`). No platform fee. Paying online comes later, through the same checkout as courts. Marked **Done**, its price counts in the owner's desk total |
| Confirmation | Instant: no approval and no quote |
| How busy | **Customers at once** (1 to 20). A start time is free while fewer than that are booked at every moment of the visit |
| Picking a person | Not yet: any free chair. Picking a stylist or a doctor comes with staff |
| Start times | Every 15 minutes from opening; the visit must end by closing. Today's times start 30 minutes from now |
| How far ahead | Up to 30 days |
| Several services | Up to 5 in one visit, one after another: minutes and prices add up |
| Limits | Up to 2 upcoming appointments per customer at one business, and up to 6 in all |
| Cancelling | The customer can cancel free until the start. The business can cancel with a reason, and the customer is told |
| No-shows | The business marks them. They are counted for later rules, with no penalty yet |
| Reminder | One push and notification 2 hours before (the hourly reminders script) |

## 5. How it is built (server, PR A1)

- **Bookings:** each appointment is one row in `bookings` with `type = 'appointment'`:
  - the team space (`sub_courts`, mode `shared`, capacity = customers at once)
  - start and end
  - the total in `total_price`, and `payment_status = 'pending'`
  - `collection_method = 'pay_at_venue'`
  - the services in `items` (JSON: id, name, minutes, price)
  - `event_type` holds the services' names, for lists that show one line
  - phone and walk-in bookings carry `guest_name` and `guest_phone`, as the hall diary does
- **Menu:** `appointment_services` (court, name, minutes, price, active, order).
- **Closed days:** `booking_profiles.closed_days` (for example `"0,2"` for Sunday and Tuesday). Hours come from `courts.open_time` and `close_time`.
- `Appointment` (`backend/src/Appointment.php`):
  - the rules: start times, peaks by overlap (`ServiceBooking::peak`), the limits
  - the menu, the setup, booking under `SlotLock`, cancelling, marking, the day list
- **`AppointmentController` endpoints:**
  - `GET /places/:id/slots?date&services=1,2`: start times with room (public)
  - `POST /places/:id/appointments` `{date, time, service_ids, note}`: a customer books. The business's team uses the same call with `customer_name` and `customer_phone`
  - `GET /places/:id/appointments?date`: the business's day
  - `GET /places/:id/menu`, `POST /places/:id/menu`, `PUT` and `DELETE /places/:id/menu/:mid`: the business's menu
  - `GET /appointments/mine`: the customer's upcoming and past
  - `POST /appointments/:id/cancel` `{reason}`: the customer or the business
  - `POST /appointments/:id/mark` `{as: arrived|done|no_show}`: the business
- **Also changed:**
  - `PlaceSetup` takes the appointment kinds (`at_once`, `open_time`, `close_time`, `closed_days`), and ready needs a menu
  - `/places?category=salon` and `/places/:id` serve them, with `appointment: {menu, open, close, closed_days, at_once}` and "from" = the cheapest service
  - `BusinessCategory` opens appointment kinds without a licence to bookings
- **Migration 060** (schema v53): `appointment_services`, `bookings.items`, `bookings.type` gains `appointment`, `booking_profiles.closed_days`.

## 6. Next steps

- **A2, business app (done):** Business setup has a third group of kinds, "A salon, garage or similar, booked by time", with customers at once, opening hours and closed weekdays; no advance, balance or GST, since customers pay at the shop. The Menu screen lists each service with its time and price, can hide one, and offers common services for the kind. Appointments shows a day at a time: Call, Arrived, Done, No-show and Cancel (with a reason the customer is told), Add a booking for phone and walk-in customers (free times by morning, afternoon and evening), and Stop taking bookings on a date. The venue page opens with Appointments, Menu and Business setup. All in Tamil. Logic in `kocourt_owner/lib/screens/owner/appointment_fields.dart`, screens in `appointment_screens.dart`.
- **A3, customer app (done):** the Beauty and Vehicles landings list businesses on KoCourt under "Book a time", each with "From ₹…" and today's hours ("Open now · till 9 PM", "Closed today · shut on Tuesdays"). The business page shows the hours, the menu to tick (up to 5), a two-week day strip with closed weekdays greyed out (and a calendar for later, up to 30 days), and the free times by morning, afternoon and evening. A last look shows what, when and the total to pay at the shop, with an optional note. The appointment page has directions, call, cancel, and Book again. Appointments show in Bookings and in Home's Upcoming, and the sports venue page sends these kinds to their own page. Logic in `kocourt_flutter/lib/screens/places/appointment_logic.dart`, screens in `appointment_view.dart`. The customer app's Tamil comes with the rest of that app's Tamil.
- **Later:** paying online, picking a person. (The registration check for health is built: `LICENCES.md`. Tokens for clinics: `TOKENS.md`.)

## 7. Drop-off for vehicles (migration 074, schema v67)

Bike, car, auto-rickshaw and car AC service (`Appointment::DROPOFF_KINDS`) are not a chair for 15 minutes: the vehicle is left for the day.

- **Customer:** picks a **drop-off time**, every 30 minutes, and sees "ready by about…" (the drop-off plus the services' minutes). If the garage turned on "Pickup and drop" in its setup, they can ask for **pickup from an address** and for it to be **brought back**; any pickup charge is paid at the shop.
- **Business:** the day list shows "Drop-off 9:30 AM", the ready-by and the pickup address with Directions. **Set ready-by** (a time; one before the drop-off means the next day, up to 7 days) tells the customer. Marks are **Dropped off**, **Ready** (the customer is told to collect it, or that it is coming back), **Collected** and No-show.
- **Ticket:** Drop off, Ready by, and the pickup address.
- **Server:** `bookings.ready_by`, `pickup_address`, `drop_back`; `POST /appointments/:id/ready-by {ready_by}`; mark `ready`; `slots` and `setup` say `dropoff`, and `setup` says `pickup`. Room is still counted by bays over the work's minutes.


## 8. Picking a person, and a gap between customers (migration 076, schema v69)

For salons, beauty parlours, spas and barbers.

- **People.** In Business setup the business can list up to 10 people who take bookings (names of 2 to 40 letters, no repeats). They are kept in `appointment_people`. A person left out of the list is hidden, not deleted, so old bookings keep the name. Once people are listed, each one serves one customer at a time, so the number of people sets how many can be booked at once and the "at once" field is hidden.
- **Customers pick** "Anyone free" or a name, after choosing services. `GET /places/:id/slots?person=ID` shows the times that person is free. The booking body takes `person_id`. "Anyone free" goes to the free person with the fewest appointments that day. The booking stores `bookings.person_id`, and the ticket, the business's day list and the business's alert say "with Ravi".
- **Old bookings with no person** (from before people were listed) still take a chair: a time is free only if enough people are left over for them.
- **Gap between customers.** 0, 5, 10 or 15 minutes (`booking_profiles.gap_minutes`) kept free after every appointment, for cleaning or setting up. A new booking needs its own time and the gap after it free, but the gap may run past closing time. It also applies to businesses with no people listed.
- **Not shown** for token clinics (see TOKENS.md) or home visits.
- The logic is in `AppointmentPeople::freeAt`; tests are in `tests/appointment_people_test.php` and `tests/appointment_people_mysql_test.php`.

## 9. How to get ready, and early times (migration 077, schema v70)

For lab tests and clinics, such as a fasting blood test.

- **How to get ready.** Each service can have a note of up to 200 letters, such as "12 hours fasting. Water is fine." (`appointment_services.prep`). Customers see it under the service, on the confirm sheet and on the ticket. The booking keeps it as it was when sold, in `bookings.items`.
- **Latest start.** A service can say how late it can start, such as 10:30 for a fasting test (`appointment_services.latest_start`). With such a service picked, customers are only offered times up to the earliest of these, and "These services start by 10:30 AM." shows above the times. The business itself can still book any time.
- **Early opening.** Opening hours can start at any quarter hour, such as 6:30 AM, for labs that take samples early.
- **Reminder the evening before.** From 6 PM the day before (or straight away if booked later), the customer gets one alert: "Tomorrow 7:00 AM: how to get ready", with the notes. This is `Reminders::prep`, run by the hourly reminders script. It is not sent for appointments starting within two hours, or for walk-ins booked by the business.
- An older app that saves a service without these fields keeps them as they were.
- Not shown for home visits. Tests are in `tests/service_prep_mysql_test.php`.
