# Offers and loyalty (step 4)

Who pays for what:

| What | Who pays | How |
|------|----------|-----|
| A place's offer (% off, ₹ off, first visit, every Nth game free) | The business | Comes off the business's price. KoCourt's fee is still worked out on the full price, so it stays the same. |
| KoCourt points | KoCourt | Pay only toward KoCourt's own fee in a booking, so the business always gets its full share and refunds stay within what was paid. |
| Invite a friend | KoCourt | Both get 1,000 points (₹100) when the friend's first booking is paid. |

Rates: 2 points for every ₹10 paid online; 100 points = ₹10 (a point is 10 paise).
Levels (paid bookings in 12 months): Member, Silver from 5, Gold from 15. Levels are a badge for now.

## Rules
- Offers apply to hourly bookings paid online (sports courts). One offer per booking: the best
  one by itself, unless the customer picks another, types a code, or picks none.
- A code offer is hidden until its code is typed. A typed code that saves anything wins.
- "Every Nth game free" is a stamp card: paid checkouts at the place since the offer started
  count as stamps, the free one too. The Nth checkout's cheapest hour is free.
- Something is always paid online (at least ₹1).
- Only the owner (or a KoCourt admin) runs offers; staff cannot, because offers cost the owner money.
- Up to 10 running offers per place.
- Points: used and earned when the payment is marked paid. A refund takes back the points
  earned on the share refunded and gives back points used on the share of the fee refunded.
  Points never hold up a payment or a refund: a failure is logged and the money goes ahead.

## API
- `GET /places/{id}/offers` (customers, with stamp cards when signed in); `?manage=1` for the owner
- `POST /places/{id}/offers`, `POST /places/{id}/offers/estimate`, `POST /offers/{id}/end`
- `GET /offers/near?lat=&lng=` for Home
- `GET /rewards`, `POST /rewards/invite {code}`
- `POST /payments/quote` payload: `offer` (`auto`, `none` or an id), `offer_code`, `use_points`.
  The answer adds `offers {list, applied, saving, code}` and `points {balance, usable, used, earn}`.

Tables: `offers`, `point_ledger`, `invites` (migrations/068_offers_points.sql, schema v61).
