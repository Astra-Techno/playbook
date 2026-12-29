# Step 6: trust and help

Designs: the step 6 design canvas (Trust, Policy, Help, HelpChat, Opening boards).

## Why you can trust this place
`GET /places/{id}/trust` → `{trust: {verified, verified_on, rating, reviews, booked_month, on_kocourt_since, cancellation}}`.

- **Verified by KoCourt**: `courts.is_verified`, with the day an admin checked it (`courts.verified_at`, set by `PUT /courts/{id}/verify`). Places checked before this change show no date.
- **Rating only from people who booked**: reviews already need a booking.
- **Booked N times this month**: the same count the place page shows (PlaceSummary).
- **Your money is safe**: payments go through KoCourt, and the refund rules are listed.

## What comes back if you cancel
`Trust::steps(policy, start, venue, fee, now)` turns a place's cancellation settings into steps: *All back till …*, *Half back till …*, *Nothing back*. Steps already past are left out, and steps that pay the same are joined.

- `POST /payments/quote` for a sports booking adds `cancel: {enabled, steps: [{until, percent, paise}], now: {percent, paise}}`, shown before paying.
- `GET /bookings/{id}` adds the same `cancel` for the booker, from the terms it was paid under. The ticket shows "Cancel now and ₹X comes back". It is null when nothing was paid online or the booking is cancelled.

## Help
A customer picks a booking (or nothing) and a topic (`refund`, `closed`, `charge`, `change`, `other`) and writes.

| Call | Who | What |
|---|---|---|
| `POST /help {topic, message, booking_id?, court_id?}` | customer | start a chat; the business is told |
| `GET /help` | customer | my chats |
| `GET /help/inbox?court_id&status` | KoCourt team or business | chats to answer, open first |
| `GET /help/{id}` | any of the three | messages, the booking, and the refund card (asked → sent → done) |
| `POST /help/{id}/messages {message}` | any of the three | write; a reply tells the customer |
| `POST /help/{id}/solved {solved}` | customer | "Did this solve it?" |

- **KoCourt's team** is admin staff allowed `bookings`. They see every chat.
- **The business** is the owner or staff allowed `bookings` at that place. It sees only chats about its places. A chat about nothing booked goes to KoCourt only.
- The customer sees "KoCourt help" or the place, never a staff member's name.
- Writing again opens a solved chat. A customer can start 10 chats a day.

Tables (schema v63, `migrations/070_trust_help.sql`): `help_chats`, `help_messages`.

## Sample offers
An admin (`businesses` permission) adds a small set of offers to places they pick, so the apps can be seen with offers:

- 20% off weekday mornings, 6 to 9 AM, up to ₹100;
- ₹50 off a first visit;
- every 6th game free.

These are **real offers while they run**: customers get the money off, and the business pays for it. They are marked `is_sample`, end by themselves after 14 days, and `DELETE /admin/sample-offers` ends them all at once. The business's own offers are never touched.

`GET /admin/sample-offers` lists them, `POST {court_ids}` adds them (up to 20 places, never twice), and `DELETE` ends them all.
