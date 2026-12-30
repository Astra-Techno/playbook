# Day booking for mahals and halls: design

Status: proposal, phase 1 of "every local business, bookable".
Pilot: Sivakasi. Scope: kalyana mandapams, marriage halls, party halls, small convention centres.

## 0. Kinds of business and booking models

The code follows **how a business is booked**, not what kind of business it is. A new kind of business is one entry in `BusinessCategory` (backend/src/BusinessCategory.php): its labels in English and Tamil, its booking model, and the details it asks for. It needs no new endpoint, table or screen.

| Booking model | Kinds of business | State |
|---|---|---|
| `slot`, by the hour | Courts, turfs, pools | Live (`courts`, `bookings`) |
| `session`, by the session or day | Marriage halls (`hall`), farm houses (`farmhouse`), photo studios (`studio`) | This design |
| `appointment` | Salons, beauty parlours, clinics | Planned |
| `visit`, at the customer's home | Electrician, plumber, cleaning | Planned |
| `quote`, priced per job | Caterers, decorators, photographers | Planned |

- **`courts.category`** names the kind of business. Its booking model decides which engine books it.
- **Each kind's details** (a hall's AC and dining seats, a farm house's pool) are a JSON `details` field in `booking_profiles`, checked against the category. Fields marked `filter` become list filters.
- **Terms are set per booking model** (`CommerceSettings::MODEL_DEFAULTS`), and an admin can override them per kind of business (`/admin/settings?category=farmhouse`).
- **Tables named `hall_*`** (`hall_sessions`, `hall_date_rates`, `hall_enquiries`) serve every session category. `hall_profiles` from migration 054 is unused: `booking_profiles` (055, schema v48) replaced it before anything was stored.

## 1. What is different from courts

| | Courts today | Mahals |
|---|---|---|
| Unit of sale | One hour on a court | A session (morning, evening, full day) on a date, often two days for a wedding |
| How people decide | Tap and pay | Enquire, visit, agree a price, then pay an advance |
| Money | Full price up front, ₹300–₹1,500 | An advance (often 25–50% of ₹30,000–₹3,00,000), balance before the event |
| Price changes by | Hour of day (peak) | Date: muhurtham days and the wedding season cost more |
| Cancellation window | Hours | Weeks or months |
| Owner's existing records | Few | A diary of dates already booked, often a year ahead |
| What players filter on | Sport, distance, time | Date free, guest capacity, AC, dining, rooms, parking |

The design keeps what already works and adds only what halls need.

## 2. Reuse, don't fork

The hall is a **venue** (`courts` row) and each bookable hall inside it is a **space** (`sub_courts` row, `booking_mode = 'exclusive'`). A session booking is an ordinary `bookings` row whose `start_time`/`end_time` cover the session. That means these keep working unchanged:

- **Overlap checks**: `Booking::isSlotAvailable`, `SlotLock` and `blocked_slots` already stop two bookings of the same space overlapping.
- **Checkout**: `CommerceCheckout::quote` already accepts up to 48 time ranges in one order, so a two-day wedding (reception evening + muhurtham morning) is one order with two ranges.
- **Money**:
  - `CommerceSettings` already supports per-venue policy overrides (`commerce_policy.venue.<id>`).
  - Payments already use integer paise and keep a snapshot of the policy at booking time.
  - Cashfree Easy Split and `RefundService` already handle settlement and refunds.
- **Venue lifecycle**: `VenuePublicationPolicy` already covers draft → review → approved → live.
- **Setup and staff**: onboarding cases (field executive and handover), `court_staff`, chat and notifications are all reused as they are.

New code is about **sessions, date prices, the advance/balance split, enquiries and quotes, and hall facts**.

## 3. Data model (migration `054_day_booking.sql`, schema v47)

All additive; every `ALTER` wrapped for idempotency like the existing migrations.

```sql
-- Which kind of business a venue is. Existing rows stay 'sports'.
ALTER TABLE courts ADD COLUMN category VARCHAR(20) NOT NULL DEFAULT 'sports';  -- 'sports' | 'hall'
ALTER TABLE courts ADD INDEX idx_category (category);

-- A day booking is its own booking type.
ALTER TABLE bookings MODIFY type ENUM('hourly','subscription','day') NOT NULL;
ALTER TABLE bookings ADD COLUMN event_type VARCHAR(30) NULL;    -- wedding, reception, engagement, birthday, meeting, other
ALTER TABLE bookings ADD COLUMN guests INT NULL;
ALTER TABLE bookings ADD COLUMN enquiry_id INT NULL;

-- Facts players filter on. One row per hall venue.
CREATE TABLE hall_profiles (
  court_id          INT PRIMARY KEY,
  seating_capacity  INT NOT NULL,          -- main hall, seated
  dining_capacity   INT NULL,              -- per sitting
  ac                VARCHAR(10) NOT NULL DEFAULT 'none',  -- none | partial | full
  rooms             INT NOT NULL DEFAULT 0,               -- bride/groom/guest rooms
  parking_cars      INT NULL,
  generator_backup  TINYINT(1) NOT NULL DEFAULT 0,
  own_catering      VARCHAR(12) NOT NULL DEFAULT 'optional', -- required | optional | none
  outside_catering  TINYINT(1) NOT NULL DEFAULT 1,
  veg_only          TINYINT(1) NOT NULL DEFAULT 0,
  decoration        VARCHAR(12) NOT NULL DEFAULT 'allowed',  -- included | allowed | own_only
  advance_percent   DECIMAL(5,2) NOT NULL DEFAULT 25,
  balance_due_days  INT NOT NULL DEFAULT 7,     -- balance due this many days before the event
  balance_online    TINYINT(1) NOT NULL DEFAULT 0, -- 0 = balance paid at the venue
  instant_booking   TINYINT(1) NOT NULL DEFAULT 0, -- 0 = enquiry first
  updated_at        DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

-- The sessions a hall sells, e.g. Morning 6:00–15:00, Evening 16:00–23:30, Full day.
CREATE TABLE hall_sessions (
  id            INT AUTO_INCREMENT PRIMARY KEY,
  court_id      INT NOT NULL,
  sub_court_id  INT NULL,              -- NULL = every hall in the venue
  name          VARCHAR(40) NOT NULL,
  start_time    TIME NOT NULL,
  end_time      TIME NOT NULL,
  ends_next_day TINYINT(1) NOT NULL DEFAULT 0,  -- a reception that runs past midnight
  starts_day_before TINYINT(1) NOT NULL DEFAULT 0,  -- a wedding package: from 3 PM the day before (migration 073)
  price         DECIMAL(10,2) NOT NULL,
  sort_order    INT NOT NULL DEFAULT 0,
  active        TINYINT(1) NOT NULL DEFAULT 1,
  INDEX idx_court (court_id)
);

-- Date-specific prices: muhurtham days, season, or a one-off.
CREATE TABLE hall_date_rates (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  court_id    INT NOT NULL,
  session_id  INT NULL,                -- NULL = every session that day
  date_from   DATE NOT NULL,
  date_to     DATE NOT NULL,
  price       DECIMAL(10,2) NULL,      -- fixed price, or
  percent     DECIMAL(6,2) NULL,       -- +/- % on the session price
  label       VARCHAR(40) NULL,        -- 'Muhurtham', 'Season'
  INDEX idx_court_dates (court_id, date_from, date_to)
);

-- Advance and balance for one day booking. Paid online or collected at the venue.
CREATE TABLE booking_installments (
  id                 INT AUTO_INCREMENT PRIMARY KEY,
  booking_group      VARCHAR(40) NOT NULL,  -- one order can create several bookings (two days)
  kind               VARCHAR(10) NOT NULL,  -- advance | balance
  amount_paise       BIGINT NOT NULL,
  due_at             DATETIME NULL,
  status             VARCHAR(12) NOT NULL DEFAULT 'due',  -- due | paid | waived | refunded
  payment_id         INT NULL,             -- payments.id when paid online
  collection_method  VARCHAR(32) NULL,     -- cash, upi_at_venue… (CollectionMethod)
  paid_at            DATETIME NULL,
  recorded_by        INT NULL,
  INDEX idx_group (booking_group), INDEX idx_due (status, due_at)
);

-- Enquiries and quotes.
CREATE TABLE hall_enquiries (
  id                INT AUTO_INCREMENT PRIMARY KEY,
  court_id          INT NOT NULL,
  user_id           INT NOT NULL,
  sub_court_id      INT NULL,
  ranges            JSON NOT NULL,         -- [{date, session_id}] — one or more days
  event_type        VARCHAR(30) NOT NULL,
  guests            INT NULL,
  message           VARCHAR(500) NULL,
  status            VARCHAR(12) NOT NULL DEFAULT 'new', -- new | quoted | accepted | booked | declined | expired | withdrawn
  quote_paise       BIGINT NULL,           -- the agreed venue price for all ranges
  quote_note        VARCHAR(300) NULL,
  quote_expires_at  DATETIME NULL,
  hold_key          VARCHAR(64) NULL,      -- booking_holds row keeping the dates while the quote is open
  booking_group     VARCHAR(40) NULL,
  created_at        DATETIME DEFAULT CURRENT_TIMESTAMP,
  updated_at        DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_court_status (court_id, status), INDEX idx_user (user_id)
);

ALTER TABLE payments MODIFY type ENUM('booking','subscription','tournament','balance') NOT NULL DEFAULT 'booking';
```

Notes
- **Sessions in one venue may overlap** (Full day covers Morning + Evening). Availability falls out of the time overlap, so booking Morning automatically makes Full day unavailable.
- **`booking_group`** is `p<payment id>` of the advance order, so the advance and balance belong to every booking the order created. One cancellation then covers both days.
- **No new state on `bookings.status`.** A day booking is `confirmed` once the advance is paid. "Balance due" and "fully paid" are read from `booking_installments`, so screens that list bookings keep working.

## 4. Availability and price (`DayBooking` service)

`DayBooking::calendar(PDO $db, int $courtId, ?int $subCourtId, string $month): array` returns, per date and session:

- `free` | `booked` | `held` (an open quote or a payment in progress) | `blocked` (owner closed it)
- `price` after `hall_date_rates`, and its `label` ("Muhurtham")

It reuses the overlap rules of `Booking::isSlotAvailable`, including holds and `blocked_slots`. Being a calendar, it reads a whole month in one query per table, not one query per day.

`DayBooking::price(...)` is used by `CommerceCheckout::quote` when `type = 'day'`. The order of precedence is:
1. An accepted quote's price.
2. A date-rate fixed price.
3. A date-rate percentage applied to the session price.
4. The session price.

## 5. Money

### Advance and balance
- **Advance** = `advance_percent` of the venue price, rounded to ₹100. The online order charges the advance plus the full platform fee.
- **Balance** = venue price − advance, due `balance_due_days` before the first session.
- **If `balance_online = 0`,** the owner records the balance at the venue in the Owner app (the same collection methods as walk-ins), and the app shows it as paid.
- **If `balance_online = 1`,** the player gets a "Pay balance" button. It creates a `payments` row of type `balance` that references the group; no new bookings are created.

### Policy for halls
Today's cancellation settings are in hours, with a maximum of 720 (30 days). Halls need months, so:
- **Longer limits.** Raise `cancellation.*_hours` maxima to 8760 (one year).
- **Category defaults.** Add a category layer: `CommerceSettings::load` reads global → `commerce_policy.category.hall` → `commerce_policy.venue.<id>`. Suggested hall defaults, which the owner can change in setup:
  - Full refund of everything paid when cancelled 60+ days before.
  - 50% between 60 and 30 days.
  - Nothing after that.
  - The platform fee is refunded only on a full refund.
  - A venue cancellation always refunds 100%.
- **Fixed fee.** For halls, the fee is a fixed amount per confirmed booking (`fee.mode = fixed`), charged once on the advance and never on the balance.
- **Refunds cover what was actually paid.** `CommerceSettings::refund` applies the percentage to the advance and any balance paid online. A balance collected at the venue is outside this; the owner refunds it in person, and the app records that.
- **Manual review for large refunds.** Auto refunds are capped at `refund.auto_limit_inr` (₹10,000 today), so most hall refunds go to admin review, which is right for these amounts.
- **Settlement is unchanged.** Easy Split sends the advance (less commission) to the owner's vendor account.

## 6. Enquiry, quote, advance

Most mahals agree a price after talking, and many players want to visit first. So, unless the owner turns on instant booking, the flow is:

```
Player: pick dates + sessions, guests, event type, message → Send enquiry
   → enquiry 'new'; dates show as free (no hold yet); owner notified (push + in-app)
   → a chat thread between player and owner opens (enquiry counts as a connection)
Owner: reply in chat, or Send quote (price for all ranges, note, valid for 24/48/72 h)
   → enquiry 'quoted'; dates HELD for the player until the quote expires
Player: Pay advance → normal checkout with the quoted price (quote/review/order/verify)
   → bookings created, enquiry 'booked', advance installment 'paid', balance 'due'
Expiry: the hold stops blocking at quote_expires_at on its own (PaymentHold::blocks checks expires_at);
   a scheduled script, alongside scripts/payment_reconcile.php and membership_reminders.php, marks the
   enquiry 'expired' and sends the reminders
```

- **Holds.** These reuse `booking_holds`, with `expires_at` set to the quote expiry instead of the 10-minute payment hold. `PaymentHold::blocks` already honours any `expires_at`.
- **Instant booking venues** skip the enquiry. The player picks sessions and pays the advance at the listed price.
- **Booked outside the app.** If two players enquire for the same date, the first paid advance wins. When the owner records an offline booking for a held date, they're asked to decline the open quote first.

## 7. Owner app (KoCourt Partner)

1. **Hall setup**, an onboarding case so a field executive can fill it in with the owner (six steps, like sports setup):
   1. Halls and capacity (seated, dining).
   2. Sessions and prices.
   3. Muhurtham and season prices.
   4. Advance %, balance due days and whether the balance is paid online.
   5. Cancellation terms, shown in plain words.
   6. Facilities: AC, rooms, parking, catering, decoration, veg-only, generator.
2. **Bring the diary over.** A month calendar where the owner taps dates that are already booked, with the guest's name and phone and the advance already received. These become offline `day` bookings with an advance installment collected at the venue, so no date gets double-booked on day one.
3. **Calendar (main screen):** a month view with each session free, held, booked or blocked. Tap a date to add an offline booking, block it, or open the booking.
4. **Enquiries inbox:** new, quoted and expiring, with Reply (chat), Send quote and Decline.
5. **Balance due list:** who owes how much and by when, with "Record payment".
6. **Earnings:** advances paid online flow into the existing "Paid online" and "Due to you" totals.

All new owner strings get Tamil, as the rest of the Owner app has.

## 8. Player app (KoCourt)

1. **Home** gets a category switch, "Play | Halls", which remembers the last choice. Under Halls:
   - Search is date-first: "Free on [date] for [guests]".
   - Filters: AC, rooms, veg-only and dining capacity.
2. **Hall card:** photo, name, distance, "Seats 600 · AC · 8 rooms", "From ₹45,000 / session", and the next free date.
3. **Hall page:** facts, photos, location and contact (Call, WhatsApp and Map, as on venue pages today), plus a month calendar of sessions with prices and Muhurtham labels. Then either **Send enquiry**, or **Book and pay advance** when instant booking is on.
4. **Checkout review** spells out the advance, the balance, when the balance is due and the cancellation terms with real dates ("Cancel before 14 Jan: full refund").
5. **Ticket** shows the dates, sessions and the advance paid. When the balance is due it shows a "₹X due by [date]" banner, and "Pay balance" if the venue takes it online.
6. **Reminders:** balance due in 7 days and 1 day, the event tomorrow, and a quote expiring in 6 hours.

## 9. Finding halls (supply)

- **Recognise halls.** `PlacesController::inferType` returns `hall` for: kalyana mandapam, mandapam, mahal, marriage hall, wedding hall, party hall, function hall, banquet, convention centre and community hall. (It currently returns `other` for these, so the sports list never shows them.)
- **Search for halls.** In the pilot town, run the Places text search for those terms, plus Google's event and banquet venue types (check the current type names in the Places API).
- **Show them on the Halls tab.** "Not on app yet" rows (Call, Map, Ask to join) feed the admin demand list, and the field person visits the most-asked halls first.
- **Respect Google's caching terms.** Keep the stored-data window within them (see the plan's note on the 60-day cache).

## 10. API

One API for every kind of business that is booked by the session (§0). The category of a place changes its labels, details and filters, not the endpoints.

| Method | Path | Who | Purpose |
|---|---|---|---|
| GET | `/places/categories` | public | Every kind of business: labels (English, Tamil), booking model, details and filters |
| GET | `/places?category&lat&lng&date&guests&<detail filters>` | public | Places to book (for example `category=hall&ac=full`, `category=farmhouse&pool=1`) |
| GET | `/places/:id` | public | Category, profile (capacity, details, advance), spaces, sessions |
| GET | `/places/:id/calendar?month=YYYY-MM&sub_court_id=` | public | Session status and price per date |
| GET | `/places/orders/:paymentId` | booker, owner/staff | Sessions, advance and balance of one booking |
| POST | `/places/installments/:id/collect` | owner/staff | Balance collected at the venue (`cash`, `external_upi`) |
| POST | `/payments/quote` (`type: day`) | player | Advance quote |
| POST | `/payments/quote` (`type: balance`) | player | Balance quote |
| POST | `/places/:id/enquiries` | player | Send enquiry `{sub_court_id, sessions, event_type, guests, message}` |
| GET | `/places/:id/enquiries?status=open\|all\|<status>` | owner/staff | Inbox, with the customer's name and phone |
| GET | `/enquiries/mine` | player | Player's enquiries and quotes |
| GET | `/enquiries/:id` | player, owner/staff | One enquiry |
| POST | `/enquiries/:id/quote` | owner/staff | Send or replace a quote `{price, note, valid_hours: 24\|48\|72}`; holds the dates |
| POST | `/enquiries/:id/decline` | owner/staff | Decline `{reason}`; releases the hold |
| POST | `/enquiries/:id/withdraw` | player | Withdraw; releases the hold |
| POST | `/payments/quote` (`type: day`, `{court_id, enquiry_id}`) | player | Advance at the quoted price |
| GET, PUT | `/places/:id/setup` | owner | Kind of place, capacity, details, advance and balance terms, instant booking, GST and GSTIN; `ready` lists what is missing |
| POST, PUT, DELETE | `/places/:id/sessions[/:sid]` | owner | Sessions and prices; DELETE switches a session off |
| POST, DELETE | `/places/:id/rates[/:rid]` | owner | Special-date rates: a price or a percentage, one session or all |
| GET | `/places/:id/diary?month=&sub_court_id=` | owner, staff | The owner's month: who has each session (app, diary, quote, block) |
| POST | `/places/:id/diary` | owner, manager | A booking from the venue's own diary, with any advance received in cash or UPI |
| POST | `/places/:id/diary/:group/cancel` | owner, manager | Remove a diary booking, every session of it |
| GET | `/places/:id/balances?status=due\|paid` | owner, staff | Balances still to collect (soonest first, late ones marked), or collected |

Auth: owner endpoints use `StaffAccess`, the same rule as courts. The user is always taken from the token, never from the request body.

## 11. Pull requests

| PR | Scope | Tests |
|---|---|---|
| 1 | Migration 054, `category`, hall tables, `inferType` → `hall`, schema v47 | Migration idempotency; `inferType` cases |
| 2 | `DayBooking` calendar and price; `GET /places`, `/places/:id`, `/calendar` (first named `/halls`) | Overlapping sessions, past-midnight sessions, date rates, holds and blocks |
| 3 | Advance/balance checkout, category policy layer, refunds on paid parts, longer cancellation windows | Quote maths in paise, refund at 61/45/10 days, fee once, balance payment |
| 4 | Enquiries, quotes, holds until expiry, expiry job, notifications, chat connection | Two players on one date, quote expiry releases hold, decline, withdraw |
| 5 | Owner app: hall setup case, diary import, month calendar, enquiries inbox, balance list (+ Tamil) | Logic tests like `walk_in_fields_test` |
| 6 | Player app: Halls tab, hall card and page, enquiry, advance checkout, ticket with balance, reminders | Logic tests and a local web walk-through at 360 px |
| 7 | Pilot supply: hall search for Sivakasi, Halls "Not on app yet", admin demand by category | Places parsing test |

PRs 1–4 are server-side and can ship before any app change, because nothing is visible until a venue has `category = 'hall'`. The Vue web app follows after the Flutter apps, as agreed.

## 12. Decisions (agreed 25 Dec 2026)

1. **Advance and balance.** The default advance is 25%, with the balance due 7 days before the first session. Both are per-place settings (`booking_profiles.advance_percent`, `balance_due_days`).
   - If the booking is made inside those 7 days, everything is paid at once.
2. **Hall cancellation defaults:**
   - Full refund 60 or more days before (`full_hours` 1440).
   - 50% between 60 and 30 days (`partial_hours` 720).
   - Nothing after that.
   - The platform fee is refunded only with a full refund.

   These are built into `CommerceSettings::CATEGORY_DEFAULTS['hall']`. An admin can change them for every hall (`/admin/settings?category=hall`), and a venue can set its own.
3. **The fixed platform fee per hall booking** is a setting: `fee.mode = fixed`, `fee.amount`. It starts at ₹0 for the pilot and is set for every hall from the admin settings, without changing the court fee.
4. **GSTIN.** Hall setup (PR 5) asks whether the venue is GST registered and for its GSTIN. These are saved in the existing per-venue settings (`venue.gst_registered`, `venue.gstin`).

### Enquiries as built (PR 4)
- **Instant booking is off by default.** A place takes enquiries first, and checkout at the listed price is refused until the owner turns instant booking on.
- **One open enquiry per customer per place.** Others may ask for the same dates. A date that is booked or blocked is refused at once.
- **Quotes:**
  - A quote holds the dates for that customer until it runs out (24, 48 or 72 hours).
  - Quoting dates held by another open quote is refused, with the reason.
  - A new quote replaces the old one and its hold.
- **Paying a quote:**
  - The quote's hold is set aside for the availability check, then moved onto the payment's hold. If the customer abandons payment, the dates stay held until the quote's end.
  - On payment, the enquiry is `booked` and its bookings carry `enquiry_id`.
- **`scripts/day_booking_reminders.php`** runs hourly:
  - It closes quotes past their time, and enquiries unanswered for 14 days.
  - It reminds the customer once when a quote ends within 6 hours.
  - It sends balance reminders 3 days before and on the due day, and tells the venue the day after.
  - Every message is sent once (event keys).
- **Chat:** an enquiry connects the customer and the place's owner.
- **Offline bookings over an open quote** are refused until the owner declines that enquiry (PR 5a).
- **Declined or withdrawn while the customer is paying:** nothing is booked, and the whole payment is recorded for refund.

### Owner setup and diary as built (PR 5a)
- **Setup is one screen** (Place setup):
  - the kind of place
  - capacity and the details for that kind, drawn from the category list, so a new kind needs no new screen
  - advance %, balance due days, balance in the app on or off, instant booking on or off
  - GST registration and GSTIN, saved in the existing per-venue settings, with an audit row
  - sessions and special-date rates
- **Turning a sports venue into a hall** is refused while it has hourly bookings still to come or active members. The owner can go back to hourly bookings from Place setup, once no session booking or enquiry is open.
- **No hourly booking at a hall:** checkout, booking without checkout and the walk-in desk refuse it on the server, whatever an old app or link asks for.
- **What the owner sees as collected** is each advance and balance on the day it was received, never the full price of the booking.
- **Sessions are switched off, never deleted**, because enquiries and bookings name them.
- **Diary entries:**
  - They are `day` bookings entered by the owner, with the customer's name and phone.
  - They are grouped by `bookings.booking_group = "d<first booking id>"` (migration 056, schema v49). Orders paid in the app now carry `"p<payment id>"` too.
  - Any advance received is recorded as paid. The balance is due by the place's terms; the venue records it with collect, and it can't be paid in the app.
  - Removing one removes every session of it, and no money moves.
  - The reminder script tells only the venue when a diary balance is overdue, since the customer has no account.
- **Owner app:**
  - For halls, farm houses and studios, the venue page shows Month calendar and Place setup, and hides the hourly tools (court register, ledger, pricing rules, plans, members).
  - Sports venues get a "Hall, farm house or studio?" entry that opens Place setup.
  - **Month calendar:** a dot per session (free, booked, held for a quote, blocked), and a star for a special-date rate.
  - **Tapping a date** shows who has each session, and offers Call, Add booking, Block, Unblock and Remove.
  - Every new line has Tamil (first pass, to be checked by a native speaker).

### Enquiries and balances in the owner app (PR 5b)
- **Enquiries:**
  - Waiting enquiries come first, with the customer, the dates and sessions, guests and their message.
  - The owner can call, send or change a quote (a price for everything, a note, valid 24, 48 or 72 hours), or decline with a reason.
  - Staff without booking rights see the list and can call, but can't reply.
- **Balances:**
  - What is still to collect, soonest first, from app bookings and from the diary, with the total and how many are late.
  - "Mark as paid" records cash or UPI at the venue. Collected balances are on their own tab.


### Player app, first part (PR 6a)
- **Home:**
  - A "Play | Halls & more" switch at the top, remembered on the device.
  - Halls & more lists halls, farm houses and studios near the player, with:
    - a date they must be free on
    - guests
    - the category's quick filters (full AC, 5+ rooms, veg only, pool)
  - Each card shows "Seats 600 · AC · 8 rooms", "From ₹40,000 / session", and how many sessions are free on the date chosen.
- **Public court searches (`GET /courts`) now leave out places booked by the session,** so a hall never shows as a "₹0/hr" court on Play. Owner and admin lists are unchanged. A hall opened at `/courts/:id` moves to `/places/:id`.
- **Hall page:**
  - What the place has, and its advance and balance terms, with directions, call and WhatsApp.
  - A month calendar: green for all free, amber for some free, grey for booked, a star for special days.
  - Tap a date to pick free sessions; picks are kept across months.
  - "Your event" (event, guests, message) sends an enquiry. When the place takes instant bookings, the same sheet has "Book and pay advance".
- **My enquiries** (from Home, and from enquiry notifications):
  - Waiting enquiries, then priced ones, with how long the dates are held.
  - "Pay advance to book" runs the usual checkout for the quote. Withdraw is there too.
  - Closed enquiries are under Earlier.
- **Checkout review for halls:**
  - The booking price, the advance now, and the balance with its due date and where it is paid.
  - Cancellation terms as dates counted back from the first session ("Cancel by Tue 19 Jan 2027: full refund").
- **Still to come (PR 6b):** the ticket for a hall booking (sessions, advance paid, "₹X due by [date]"), paying the balance in the app, and reminders.

### Player app, second part (PR 6b)

- **Bookings list:** the sessions of one hall booking (same `booking_group`) show as one card: place, event, first day, number of sessions. It opens the ticket.
- **Hall ticket** (`/hall-booking/:paymentId`, from `GET /places/orders/:id`): the sessions, directions and call, what was paid (advance, balance, in the app or at the place), the balance and its due date (red once late), and the booking's own cancellation terms as dates, with deadlines already passed left out.
- **Pay the balance in the app** when the place turned it on: a `balance` quote for the installment, shown as "Balance" with the hall terms. Otherwise the ticket says to pay at the place, which marks it paid.
- **Cancel:** the dialog says every session is cancelled and what share of the advance comes back now (about ₹X); the server cancels the whole order with one refund, as in PR 3.
- **Reminders** (`scripts/day_booking_reminders.php`, hourly): besides the balance reminders (3 days before, on the day, and the venue's "not received" the day after), the player now gets "Your booking is tomorrow" the day before the first session, with any balance still due. Tapping a balance or day-before reminder opens the ticket.
- `Notify::once` now stores its data on the in-app row as well as the push, so a tap in the notifications list goes where the push goes (this also fixes the older reminders).
- `GET /places/orders/:id` also returns the place's location and phone, and the booking's cancellation terms.

### Changes from the plan made in PR 3
- **`booking_group` is `p<payment id>`** of the advance order, not its hold key. Every booking the order made already carries `payment_id`, so no new column is needed.
- **Cancelling one session of a hall booking cancels the whole order.** The notice is counted from the first session.
- **Hall bookings cannot be moved.** The player talks to the venue, or cancels.

## Wedding packages (migration 073, schema v66)

A Tamil wedding usually runs from the reception the evening before to the muhurtham the next morning. A hall session can **start the day before** its date: "Wedding (reception + muhurtham)", 3 PM the day before to 2 PM on the date.

- The session is shown, booked and **priced on the wedding date**, so a muhurtham-day rate applies to it.
- `DayBooking::window` starts it on the eve; `DayBooking::load` reads bookings, holds and blocks from the day before the range, so an evening booking on the eve takes the package.
- Each calendar session carries its own `date`; the apps send that date when booking, never the start's.
- A package is at most 24 hours and does not also "end the next day".
- The business app and website offer **Add a wedding package** for marriage, temple and community halls, with a "Starts the day before" switch on every session.
- The ticket shows **Check-in** and **Check-out** with their dates whenever a booking spans two days.

