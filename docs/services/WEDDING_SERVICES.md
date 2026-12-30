# Wedding and event services: the quote engine

Draft, 25 Dec 2026. The first booking method after halls: businesses that price each job, such as caterers, flower decoration, stage decoration, photo and video, nadaswaram and melam, pandal and shamiana, sound and lighting, invitation printing, priests, bridal makeup, mehendi, return gifts and sweets in bulk. These are the `quote` kinds in `BusinessCategory` (see `CATEGORIES.md`).

## 1. How it works for a family

1. They find caterers (or any kind) near the event. A business lists only within the distance it travels.
2. They open a business: its details (veg or non-veg, banana leaf, candid photos, drone…), "from ₹250", and a month calendar showing which dates still have room.
3. They send one enquiry:
   - the date or dates (up to 7), each with a start and end time (6 AM to 10 PM unless they say)
   - the event (Wedding, Engagement…) and the number of guests
   - where it is: a hall in the app, or an address
   - a note
4. The business sends one price for everything, valid for 24, 48 or 72 hours, or 7 or 14 days for peak dates (§10). While the quote is open, it holds those times.
5. The family pays the advance; the balance is due before the event, in the app if the business allows it, or in person.
6. They see it in My bookings as one card, with a ticket that says where the business will come, as for a hall.

## 2. How it works for the business

- **Setup:** what it is (caterer, photographer…), its details, a starting price, how far it travels, **how many events it can cover at the same time**, and its advance and balance terms. It needs no sessions or date prices; it prices each enquiry.
- **Enquiries and balances:** the same inbox and balance list the halls use.
- **Month view:** each date with its events (customer, times, venue) and open quotes.

## 3. Decisions

| Question | Decision |
|---|---|
| Terms | Same as halls: 25% advance, balance 7 days before; full refund 60+ days out, 50% from 60 to 30 days, then none; ₹0 platform fee per booking to start |
| Booking without a quote | Not possible: every job is quoted |
| How busy a business is | A count of events at the same time. A caterer covering 2 at once can take a lunch and a dinner on the same day, plus one more overlapping each |
| A date's "room left" | The business's number minus the most events going on at any moment that day |
| Where the event is | A hall in the app or an address, one of them required |
| Cancelling | The whole order, one refund, the same as halls |

## 4. How it is built (server, PR 8a)

Services ride the hall booking path, so payment, the ticket, balances, refunds and reminders are shared:

- **One shared space per business** (`sub_courts`, mode `shared`), whose capacity is the number of events at once. The existing payment check counts bookings and holds against it, so two families cannot pay for the last place at the same moment.
- `ServiceBooking` (`backend/src/ServiceBooking.php`): the date-and-time checks (`pick`, which returns the same shape as the halls' `DayBooking::pick`), statuses by overlap (`peak`), the month (`days`), setup and venue checks.
- `PlaceSetup::save` takes the service kinds and their fields (`events_at_once`, `price_from`, `area_km`); sessions and date prices are refused for them; the owner's month (`GET /places/:id/diary`) shows events and quotes by date.
- `/places?category=caterer`, `/places/:id` (with `service: {price_from, area_km}`) and `/places/:id/calendar` (`days: [{date, status, left}]`) serve services. `/places` without a category still lists only halls, farm houses and studios.
- Enquiries take `dates: [{date, from, to}]` and `venue_court_id` or `venue_text` for a service; replies carry `model` and `venue`.
- Checkout (`type: day` with `enquiry_id`) and `GET /places/orders/:id` (adds `model` and `event_venue`) work for both.
- The day-before reminder names the venue: "Sri Lakshmi Caterers for your Wedding, 6:00 AM tomorrow at Sri Murugan Mahal."
- Migration 057 (schema v50) adds the starting price and distance to `booking_profiles`, and the venue to `hall_enquiries`.

## 5. Owner app (PR 8b)

- **Business setup** (the hall's Place setup screen, renamed for services): the kinds in two groups, "A place rented by the session" and "A wedding or event service, priced for each job"; the kind's own details; **How you work**: events at the same time, "prices from", how far they travel; advance, balance and GST. No sessions, date prices or instant booking.
- **Month calendar** for a service: each date shows how many events are on, and whether there is room for more or it is full. A date opens to its events (customer, times, where, call) and open quotes, with "Stop taking work on this date" and "Take work on this date again".
- **Enquiries** show where the event is. **Balances** are the same as for halls.
- Everything has Tamil, including each kind's own fields.

## 6. Customer app (PR 8c) and Home (PR 9)

- A family finds services from Home's **Wedding services** section: businesses on KoCourt near them, then the ones on Google Maps that are not on KoCourt yet.
- The business page has a calendar of dates with room. The enquiry sheet takes up to 7 dates with hours and where the event is (their own hall bookings first). The booking page says where the business will come.

## 7. Jobs taken by phone

The business adds a job it took outside the app from a date in its month: **Add a job taken by phone**.
- One or more dates (up to 7), each with hours (6 AM to 10 PM unless changed).
- The customer, the event, guests, **where the event is** (required), the total agreed, any advance received in cash or UPI, and notes.
- `POST /places/:id/diary` takes `dates: [{date, from, to}]` and `venue_text` for a service. It is refused on a date the business has blocked, one held for a quote, or one already at its number of events at once.
- The job takes room the same way an app booking does, so families see that date as fuller. The balance joins the business's balance list. **Remove** frees every date of the job (the business returns any advance itself).
- Migration 058 (schema v51) adds `bookings.venue_text`, used only by these jobs.

## 8. One enquiry to several businesses

A family asks up to three businesses of one kind at once, to compare prices.
- **In the enquiry sheet:** "Also ask caterers near you" offers others of the same kind that have room on the first date, nearest first. The family picks up to two more.
- **Sending:** `POST /enquiries/several` with `place_ids` (2 to 3, one kind) and the usual enquiry fields. Each business gets its own enquiry. They share a `request_key`, which only the family sees (no business knows who else was asked).
- **When some can't take it:** a business that is full, closed that day or already has an open enquiry from the family is left out and named with the reason. At least one must go through.
- **My enquiries:** the group shows as "Compare 3 prices", priced quotes first, cheapest first, with the lowest marked.
- **Paying one:** the family's other open enquiries in the request are withdrawn, their held dates freed, and each business told "The customer chose another business". Those then read "You chose another". A payment that arrives for a withdrawn one is refunded, as before.
- **Database:** migration 059 (schema v52) adds `hall_enquiries.request_key`.

## 10. Longer date holds and a token advance

Popular muhurtham dates book 8 to 18 months ahead, and businesses take a small token to block the date. A quote now offers both, for halls and services alike:

- **Longer holds:** besides 24, 48 or 72 hours, a quote can hold the dates for **7 or 14 days** while the family decides. A hold cannot run past the start of the event.
- **Token advance:** the business can ask a token (at least ₹500, and less than its usual advance on that price) instead of the usual advance. The family pays the token in the app, which books the date. The rest of the price is the balance, due on the business's usual balance day. Refunds follow the same scale as any booking.
- The family sees "Pay a token of ₹2,000 now to book the date. The rest is due later." on the quote and on the pay button, and is told in the quote notification.

API: `POST /enquiries/:id/quote` takes `valid_hours` 24, 48, 72, 168 or 336, and `token` (rupees, optional); the quote in replies carries `token`. Checkout charges the token (and the platform fee) in place of the advance.

Built in `Enquiry::quote` and `CommerceCheckout::quoteDay` (migration 081, `hall_enquiries.token_paise`). Test: `tests/quote_token_mysql_test.php`.

## 11. A site visit before the quote

Painters, masons, waterproofing, welding, CCTV, solar, borewell drilling, packers and movers, and interior designers usually come to see the site before they price the job (`ServiceBooking::SITE_VISIT_KINDS`). For these kinds:

- The enquiry sheet asks for **What work?** and **Address of the site** in place of the event, the guests and the hall. **Visit my place first** is optional: the customer picks a day from today up to 14 days ahead, on or before the first work date, and morning (9 AM to 12 PM), afternoon (12 to 4 PM) or evening (4 to 7 PM). The visit is free and books nothing.
- The business is told "They ask for a site visit first: Sat 3 Jan, 9 AM – 12 PM." On the enquiry it chooses **Set visit time**: a day, and a time from 7 AM to 9 PM before the work starts. The customer is told when and where, and the enquiry shows "Site visit: Sat 3 Jan, 10:30 AM".
- After the visit, the business sends the price as a usual quote (§4, §10). The business can set a visit even if the customer did not ask for one.

API: `POST /places/:id/enquiries` takes `site_visit: {date, window}`. `POST /enquiries/:id/visit {at: 'Y-m-d H:i'}` is for the business's team. Enquiries carry `site_visit {wanted_on, window, window_label, at}` and `can_set_visit`, and the place's `service.site_visit` says the kind visits.

Built in `ServiceBooking` and `Enquiry` (migration 082). Test: `tests/site_visit_mysql_test.php`.

## 9. Next

- The appointment engine (vehicles, beauty, health) and the visit engine (home services).
