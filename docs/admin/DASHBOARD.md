# Admin dashboard

kocourt.com/admin is KoCourt's dashboard for running every business and booking. It has its own
wide frame: a sidebar on desktop, a slide-out menu on phones, a top bar with search, and tables
that turn into cards on small screens. Admin pages are in English; customer and business pages
get an English and Tamil switch.

## Plan

| # | Part | What it adds |
| --- | --- | --- |
| 1 | Admin | Desktop frame, **Overview**, **Businesses**, the admin log and the permission check. *This PR.* |
| 2–5 | Customer web | Home with 11 sections, halls and services, appointments and visits, classes. |
| 6–8 | Business web | Setup for every kind, enquiries and quotes, menus, visits and classes. |
| 9 | Admin | **Manage** any business through the business web pages; **Bookings and money** with Cashfree refunds. |
| 10 | Admin | **Users and reports**, the log viewer, and **admin staff** with permissions. |

## How the admin manages everything

The business pages are built once on the web. An admin opens them for any business, with a bar
saying they are acting as admin. The server already lets admins through the business access check
(`StaffAccess::canAtVenue`). Every change an admin makes goes into `admin_log`: who, which business
or user, what, when, and the reason where one is asked.

## Who may do what

- A **full admin** has `users.role = 'admin'` and may do everything, including adding staff.
- **Admin staff** have `users.role = 'admin_staff'` and may do only what `users.admin_permissions`
  lists: `view`, `businesses`, `bookings`, `refunds`, `users` (`AdminAccess::PERMISSIONS`). Any
  permission includes `view`. Adding staff and changing roles stay with full admins. Staff are
  added from the dashboard in PR 10; until then only full admins exist.
- Every dashboard call checks with `AdminAccess::require($permission)`.

## Server calls (PR 1)

| Call | Permission | Returns |
| --- | --- | --- |
| `GET /admin/me` | signed in | role and permissions |
| `GET /admin/overview` | view | this month against the same days last month (bookings, money in, new users, new businesses), each day of the last 30, every section, and the queues waiting for KoCourt |
| `GET /admin/businesses` | view | every business, with `q`, `section`, `kind`, `status`, `sort` (newest, bookings, name), `page`, `per_page`, and counts for each status and section |
| `GET /admin/businesses/{id}/log` | view | admin changes to one business |
| `GET /admin/log` | view | the latest admin changes |

Hiding, showing, approving and asking for changes use the existing `POST /courts/{id}/review`.
Licences use `/admin/licences/...`. Both now write to `admin_log`.

### Where a business stands

`AdminDashboard::status()` gives one word per business, checked in this order: hidden by KoCourt
(suspended), claim not approved, not yet live (draft, waiting for review, changes asked, approved
but not started), waiting for a licence, not taking bookings, live. Only live and not taking
bookings are visible to customers, by the same rule as `VenuePublicationPolicy::visible()`.

### Numbers

- **Bookings** are bookings made in the period, cancelled ones left out. **Money in** is payments
  with status `paid`, in rupees. Both are counted by when they were made.
- **This month** runs from the 1st to today. It is compared with the same days of last month, so a
  short month is never compared with a whole one.
- **Booking value** per section adds up the price of bookings made this month.

## Customer web pages (PR 2)

- **Home** has the section menu (`GET /explore/sections`, Sports always first) and, when signed in,
  the Upcoming strip (`GET /explore/upcoming`) for every kind of booking. Sports stays on Home.
- **`/sections/:key`**: the section's kinds as chips, the KoCourt businesses of the chosen kind
  near the customer (`GET /places?category=`), then "Not on KoCourt yet" from Google Maps
  (`GET /nearby-places?section=`) with Call, Directions and Ask to join (`POST /service-requests`).
- **`/places/:id`**: one business page for every kind but sports, by its booking model: sessions
  (halls), price on request (services), menu and hours (appointments, home visits) or batches
  (classes), with the licence badge, details and terms. A sports venue's link opens `/courts/:id`.
  Booking on the web comes in PRs 3 to 5; until then the page sends the customer to the app, and
  Upcoming cards without a web page of their own open the business page.
- **English or Tamil**: the switch in the header (`frontend/src/i18n.js`, remembered per
  browser). Server words use their `label_ta`; the pages' own Tamil needs a native speaker's
  review before go-live. Admin pages stay in English.
- The wording rules match the customer app and are kept in plain files: `utils/upcoming.js`,
  `utils/place.js`, `utils/sections.js`.

## Halls and services on the web (PR 3)

- **Halls** (`components/place/HallBooking.vue`): the month from `GET /places/:id/calendar`,
  dates and sessions to pick, then the event. A place that takes instant bookings is paid
  there (advance); the rest get an enquiry (`POST /places/:id/enquiries`).
- **Services** (`components/place/ServiceBooking.vue`): dates with the event's hours, where
  the event is (a booked hall or an address), and up to two more of the same kind to compare
  prices (`POST /enquiries/several`).
- **`/enquiries`**: open enquiries in their groups with the lowest price marked; pay a price or
  withdraw. **`/hall-booking/:paymentId`**: the ticket, paying the balance, the terms as dates,
  cancelling (`DELETE /bookings/{first}`).
- **Paying** (`utils/checkout.js` + `components/PayReview.vue`): quote, review sheet with the
  terms as dates, order, Cashfree (demo mode skips it), verify. `POST /payments/verify` now also
  returns `payment_id`, so the web opens the new booking's ticket.
- Sign-in keeps the way back (`/login?back=`).

## Appointments and home visits on the web (PR 4)

- **`components/place/TimeBooking.vue`** on the business page, for both kinds: services from
  the menu (up to 5), a day (shut weekdays greyed), then a start time
  (`GET /places/:id/slots`) or an arrival window (`GET /places/:id/windows`), and a short form.
  A visit also takes the address and the spot: the customer's location, or a drag or tap on
  the map (`SpotPicker.vue`, Leaflet with OpenStreetMap tiles, the travel area as a circle).
  Booked with `POST /places/:id/appointments` or `/visits`; nothing is paid online.
- **`/appointments/:id` and `/visits/:id`** (`views/TimeTicketView.vue`): when, the services
  and total, where, directions or a call, and cancel while `can_cancel`
  (`POST /appointments|visits/:id/cancel`). To change the time: cancel and book again.
- Upcoming cards for appointments and visits open these pages. Rules in `utils/timeslots.js`
  follow the customer app's `appointment_logic.dart` and `visit_logic.dart`.

## Classes and every booking on the web (PR 5)

- **`components/place/ClassBooking.vue`** on a class's business page: its batches, each with
  **Join** (the student's name and age, and when the fee falls); `POST /batches/:id/join`.
  Fees are paid at the class.
- **`/classes/:id`** (`views/ClassView.vue`, from `GET /students/:id`): the batch, the next
  class, the fee in words, where, and **Leave the batch** while `can_leave`.
- **My Bookings** lists every kind, soonest first: sports slots keep their cards; halls and
  services (a booking's sessions folded into one card), appointments, home visits and
  classes (`GET /classes/mine`) get a plain card that opens their page
  (`utils/bookingRows.js`). Upcoming cards for classes open the class page.
- Rules in `utils/classes.js` follow the customer app's `class_logic.dart`.

## The business side on the web (PR 6)

- **`/my-venues/:id/setup`** (`views/business/BusinessSetupView.vue`, `GET/PUT /places/:id/setup`):
  the kind of business (grouped by sector), its detail fields, capacity, terms (advance,
  balance due, online balance, instant booking) and GST; hours, customers at once and shut
  days for appointments; hours, visits per window, shut days and travel distance for home
  visits; events at once, starting price and travel distance for services. A place booked
  by the session also gets its **sessions** and **special-date prices** here. A box at the top
  lists what still stops customers booking (`ready`).
- **`/my-venues/:id/month`** (`views/business/BusinessMonthView.vue`, `GET/POST /places/:id/diary`):
  a month for halls (each session's status and who has it) and for services (each date's
  jobs, open quotes and room left). The owner adds bookings or jobs taken by phone (a job
  can cover up to 7 dates), removes diary entries, and blocks or opens a session or a date
  (`/blocked-slots`).
- **`/my-venues/:id/licence`** (`views/business/LicenceView.vue`, `GET/POST /places/:id/licence`):
  the check's state in words, the licence in force and the one waiting, the reason a
  licence was refused, and the form to send one with a photo or PDF (up to 5 MB).
- The venue page links to these by kind: **Business setup** for the owner (with the steps
  left), **Calendar and diary** for halls and services in place of the hourly calendar, and
  **Licence** for the kinds that need one.
- Menus of services and class batches stay in the KoCourt Partner app until PR 8.
- Rules in `utils/business.js` follow the Partner app's `place_fields.dart`,
  `appointment_fields.dart`, `visit_fields.dart` and `licence_fields.dart`.

## Enquiries and balances on the web (PR 7)

- **`/my-venues/:id/enquiries`** (`views/business/BusinessEnquiriesView.vue`, `GET /places/:id/enquiries`):
  halls' and services' enquiries, waiting first, with a Closed tab. **Send quote** (a price,
  a note, valid for 24, 48 or 72 hours; `POST /enquiries/:id/quote`) holds the dates for the
  customer; **Decline** (`POST /enquiries/:id/decline`) frees them.
- **`/my-venues/:id/balances`** (`views/business/BusinessBalancesView.vue`, `GET /places/:id/balances`):
  what customers still owe after their advance, soonest due first, late ones in red, and what
  was collected. **Mark as paid** records cash or UPI at the venue
  (`POST /places/installments/:id/collect`).
- The venue page shows both for halls and services. It now reads the kind from
  `GET /places/:id`, so staff see the right pages too.
- Bookings and jobs taken by phone came in PR 6 (the diary).

## Menus, the day and classes on the web (PR 8)

- **`/my-venues/:id/menu`** (`views/business/BusinessMenuView.vue`, `/places/:id/menu`): the services an
  appointment or home-visit business offers, each with its minutes and price. They can be
  added, changed, hidden or removed.
- **`/my-venues/:id/day`** (`views/business/BusinessDayView.vue`, `GET /places/:id/appointments|visits?date`):
  a day's appointments or visits, from yesterday to 12 days ahead, with the count, money and
  how many are done. The team marks each one (arrived, done, no-show; on the way, done, no
  one home: `POST /appointments|visits/:id/mark`), cancels it, opens a visit's map, and
  adds a booking taken by phone or at the door. That booking uses the times or windows
  still free (`/places/:id/slots|windows`).
- **`/my-venues/:id/classes`** (`views/business/BusinessClassesView.vue`): the batches, open and
  closed (`/places/:id/batches`), added or changed with their days, time, seats, fee, place
  or online, start date and open/closed. Each batch opens to show its students
  (`/batches/:id/students`). Students can be added by phone, marked paid
  (`POST /students/:id/paid`) or removed (`POST /students/:id/leave`). A **Fees due** tab
  lists who owes this month (`/places/:id/fees`).
- The venue page links these by kind. Business setup now points to the menu or the
  classes instead of the Partner app.
- Rules in `utils/businessDay.js` follow the Partner app's `appointment_fields.dart`,
  `visit_fields.dart` and `class_fields.dart`.

## Managing any business, bookings and money (PR 9)

- **Manage this business** (Businesses panel, full admins): opens the owner's own pages,
  `/my-venues/:id`, with setup, calendar and diary, enquiries, balances, menu, the day,
  classes and licence. The server already let a full admin through the owner and staff checks
  (`StaffAccess::canAtVenue`, `PlaceSetup::team`). Edit Venue, Staff and Delete stay
  with the owner.
- **The admin bar** (`components/AdminBar.vue`): on those pages a KoCourt admin who is not the owner
  sees "Managing … as KoCourt admin. Your changes are logged." and **Back to admin**, which
  reopens the business's panel.
- **The log** (`src/AdminManage.php`): `index.php` calls `AdminManage::watch()` before routing. A
  change (not a read) on an owner call, by a full admin who is neither the owner nor the
  business's staff, is written to `admin_log` as `business_change`, with what it was in
  words ("Changed a session", "Sent a quote", "Cancelled a booking"). It is written after the
  reply, and only when the reply succeeded. The owner and staff are never logged.
- **`/admin/bookings`** (`admin/AdminBookings.vue`, `GET /admin/bookings`, `GET /admin/bookings/{id}`):
  every booking, upcoming, past or cancelled, searched by booking ID (a short number), customer,
  phone or business. Each booking opens a panel with the customer, the business, the other
  sessions of the order, the payments and their refunds. A full admin can cancel there
  (`DELETE /bookings/:id`, as a business-side cancel: the customer gets back what is left,
  fee included).
- **`/admin/money`** (`admin/AdminMoney.vue`): the last 30 days paid in and refunded, refunds that
  need an admin and those on the way (`GET /admin/money`), the refund queue (`GET /admin/refunds`)
  and every payment (`GET /admin/payments`, `GET /admin/payments/{id}`).
- **Refunds through Cashfree** (`admin/PaymentPanel.vue`, `src/AdminMoney.php`, permission `refunds`):
  - `POST /admin/payments/{id}/refund {amount, reason}` refunds part or all of what is left,
    the venue's part first, then KoCourt's fee. It does not cancel the booking.
  - `POST /admin/refunds/{id}/send` sends a refund that waits for an admin.
  - `POST /admin/refunds/{id}/check` asks Cashfree where a refund stands.
  - All three go through `RefundService`, with the same checks against Cashfree as automatic
    refunds. Test (demo) payments are refunded as pretend.
  - Sends are logged (`refund_sent`, `refund_approve`).
- **A cancel after a refund**: `RefundService::enqueueLeft` takes only what each part has left, so
  cancelling a booking after an admin's partial refund refunds the rest instead of failing
  (`BookingController::cancel`, `DayBookingCancel`).

## Users, reports and the admin team (PR 10)

- **Users** (`/admin/users`): every account, by ID, name or phone, with filters for business
  owners, the admin team and blocked accounts.
  - A panel per user shows their businesses, latest bookings, reports about them and by them,
    and every change admins made to the account.
  - Blocking needs a reason (5 to 300 letters) and the `users` permission. It signs the account
    out on every device (`auth_token` and `user_sessions` cleared) and stops new sign-ins:
    `Auth` treats a blocked token as signed out, and `verify-otp` answers 403 with `blocked: true`.
  - Bookings stay as they are. Admins and admin staff can't be blocked until their admin access
    is taken away, and nobody can block themselves.
- **Reports** (`/admin/reports`): reports people send from chat, open first. Each is closed with
  a note, either with no action (`dismissed`) or by blocking the reported account (`actioned`).
  Who closed it, when, and the note are kept on the report.
- **Admin team** (`/admin/team`, full admins only):
  - Find someone by phone (they need a KoCourt account), then make them admin staff with the
    permissions ticked, or a full admin, or take their access away.
  - Nobody changes their own access, the last full admin can't be removed, and a blocked
    account can't be given access. Every change is logged (`staff_add`, `staff_change`,
    `staff_remove`).
- **Admin log** (`/admin/log`): every logged change, newest first, by kind of change, by admin,
  or for one business or user, 50 at a time.
- **Admin staff permissions now apply outside `/admin`** (`AdminAccess::allowed`):
  - `businesses` opens owner pages for any business (`StaffAccess`, `PlaceSetup`), licence
    checks and publishing.
  - `bookings` allows cancelling and changing any booking.
  - Weekly games stay with full admins, and so do Tools and Commercial settings, which still
    call the older full-admin routes. The menu hides what a person can't use.
- **Calls** (`AdminController`, `AdminUsers`):
  - `GET /admin/people`, `GET /admin/people/{id}`, `GET /admin/reports`, `GET /admin/team`:
    `view`.
  - `GET /admin/log?action=&admin_id=&court_id=&user_id=&before_id=`: `view`.
  - `POST /admin/people/{id}/block|unblock {reason}` and
    `POST /admin/reports/{id}/close {outcome, note}`: `users`.
  - `GET /admin/team/find?phone=` and `POST /admin/people/{id}/access {role, permissions}`:
    `staff`.
  - The older `GET /admin/users` and `PUT /admin/users/{id}/role`, used by the Tools page and
    the business app's admin screen, are unchanged.
- **Web app**:
  - The profile page links to the dashboard for the admin team.
  - The admin pages check the saved role once against the server, so someone given access
    doesn't need to sign out first.
  - The review pop-up no longer opens over admin pages.

## Claims, payouts, demand and marks: the old Tools page retired (PR 11)

- **Ownership claims** (`/admin/claims`): someone says a business on KoCourt is theirs and sends
  proof.
  - Approving hands it to them.
  - Rejecting needs a reason, which they see, and frees the place for the right owner to claim.
  - A decided claim stays decided. Needs `businesses`; logged (`claim_approve`, `claim_reject`).
- **Owner payouts** (`/admin/payouts`): what KoCourt holds for each owner from online payments
  (earned online, minus refunds, minus payouts), with open payout requests first.
  - Recording a payout made by bank or UPI needs the reference, can't be more than KoCourt
    holds, and answers the owner's open request.
  - Needs `refunds`; logged (`payout_record`).
- **Demand** (`/admin/demand`): places customers asked KoCourt to add, the most asked first, with
  who asked. Mark one contacted after calling it, with an optional note (`demand_contacted`).
- **Verified and featured**: two switches in each business's panel (`businesses`). Only real
  changes are logged (`business_verified`, `business_featured`).
- **The Tools page is gone.** `/admin/tools` opens the overview, and the overview's claims and
  payouts items open the new pages. Users and licence checks were already covered.
- **The old role call is safe now.** `PUT /admin/users/{id}/role`, still used by the business
  app's admin screen, goes through the same checks and log as the Admin team page.
- **Calls** (`AdminController`, `AdminTools`):
  - `GET /admin/claims?status=`, `GET /admin/payouts?q=`, `GET /admin/demand?status=`: `view`.
  - `POST /admin/claims/{courtId}/approve|reject {reason}` and
    `POST /admin/businesses/{id}/verified|featured {on}`: `businesses`.
  - `POST /admin/payouts/{ownerId}/record {amount, note}`: `refunds`.
  - `POST /admin/demand/{placeId}/contacted {note}`: `view`.

## Schema

`064_admin.sql` (schema v57): `admin_log`, and `users.admin_permissions`.

`065_admin_staff.sql` (schema v58): `users.suspended_at` and `suspended_reason` (blocked
accounts), `user_reports.handled_by`, `handled_at` and `handled_note`, and an index on
`admin_log (user_id, created_at)`.
