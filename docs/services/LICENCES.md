# Licence checks

Draft, 26 Dec 2026. Some kinds of business could hurt someone if anyone could list one: a doctor without a registration, or an electrician without a licence. These kinds are marked `licence` in `BusinessCategory`. They use the appointment and visit engines like any other kind, but **customers can't find them until a KoCourt admin has checked their licence**, and they hide again when it runs out.

## 1. Which kinds, and what they send

India first, with the Tamil Nadu body suggested. The business can name another body, for example the National Medical Commission for a doctor registered elsewhere.

| Kind | Engine | What they send | Usually issued by |
|---|---|---|---|
| Electrician | visit | Electrical contractor licence or wireman permit | Tamil Nadu Electrical Licensing Board |
| Pest control | visit | Pest control operator licence (Insecticides Act) | Department of Agriculture, Tamil Nadu |
| Doctor and clinic | appointment | Doctor's registration | Tamil Nadu Medical Council |
| Dentist | appointment | Dentist's registration | Tamil Nadu State Dental Council |
| Lab tests | appointment | Clinical establishment registration | Directorate of Public Health, Tamil Nadu |
| Siddha and Ayurveda | appointment | Registration as a Siddha or Ayurveda doctor | Tamil Nadu Board of Indian Medicine |
| Physiotherapy | appointment | Physiotherapist's registration | Tamil Nadu State Council for Physiotherapy |

The list lives in `LicenceCheck::DOCS`. Before going live, someone who knows each trade should confirm these names.

## 2. How it works

**For the business**

1. In Business setup, they choose the kind and set it up as usual: hours, menu, travel distance.
2. Setup shows one more step, **Licence**. They enter:
   - the number
   - the name on the certificate
   - who issued it (prefilled)
   - the end date, or "No end date"
   - a photo or PDF of the certificate (JPG, PNG, WebP or PDF, up to 5 MB)
3. It shows **Waiting for KoCourt to check** (within two working days). Until it is approved, customers can't find the business. The team can still see and set it up.
4. When it is approved, they get a notification and the business is listed.
5. If it is rejected, they get a notification with the reason, and can send it again.
6. **Renewal:** they send the new licence from the same place. The approved one stays in force while the new one waits, so a renewal never hides them. They are reminded 30 and 7 days before the end date. On the day after it ends, the business hides and they are told why.

**For KoCourt (admin)**

- A **Licences** list on the web admin page shows what is waiting, oldest first: place, kind, owner and phone, what to check, the details sent, and the certificate.
- **Approve** (optionally correcting the end date), **Reject** with a reason the business reads, or later **Take back** an approval with a reason, which hides the business at once.
- What to check: the name matches the owner or the business, the number has the right form for that body, it is in date, and the photo is clear. Where the body has a public register (the medical and dental councils do), look the number up.

**For customers**

- They only ever see businesses with a checked licence.
- The business page shows **Licence checked by KoCourt**, with the number, the name, who issued it and the end date, so they can check it themselves. They never see the certificate.

## 3. Decisions

- **One rule hides them everywhere.** `VenuePublicationPolicy::visible()` and its SQL include `LicenceCheck::cleared()`. Every list, page, map, Home section and booking path already uses that rule.
- **The kinds are bookable.** `BusinessCategory::bookable()` no longer excludes them. Each place is held back by its own licence instead.
- **courts.licence_until** holds the approved licence's end date (`9999-12-31` for none). The rule needs no join, and the end date hides a business without a script.
- **A licence covers one kind.** It is saved with the kind it was sent for. If a business changes kind, only an approved licence for the new kind counts. Changing back restores the old one.
- **Certificates are private.** They are kept outside the web folder (`~/kocourt_private/licences`, beside `public_html`; `LICENCE_DIR` can override it). If that folder can't be written, they go to `backend/private/licences`, which an `.htaccess` closes. Only the owner and admins can open one, through `GET /licences/:id/file`. Customers and staff can't.
- **Only the owner sends a licence.** Staff can't see it.
- **No automatic check.** No state body offers an API we can call. An admin checks by eye, and from a public register where one exists.
- **Other countries:** the same flow. Only `DOCS` changes per country, when we go there.

## 4. How it is built

All of it ships in one PR: server, business app, web admin and the customer badge.

### Server

- `migrations/063_licences.sql` (schema v56): `place_licences` and `courts.licence_until`.
- `src/LicenceCheck.php`: rules (clean, file type, state, cleared, reminders), submit, the owner's view, the public view, sync on a change of kind, the admin queue and review.
- `src/Controllers/LicenceController.php`:
  - `GET /places/:id/licence` (owner): what to send and where it stands: `none`, `pending`, `approved`, `expiring`, `expired` or `rejected`, with the approved, waiting and rejected ones
  - `POST /places/:id/licence` (owner, multipart): number, holder_name, issued_by, valid_until or no_end_date, file
  - `GET /licences/:id/file` (owner, admin): the certificate
  - `GET /admin/licences?status=pending|approved|rejected|revoked` (admin)
  - `POST /admin/licences/:id/review` (admin): `{action: approve|reject|revoke, reason, valid_until | no_end_date}`
- Business setup (`GET /places/:id/setup`) has `licence`, and `ready` lists `licence` until it is cleared. The public page (`GET /places/:id`) has `place.licence` once checked.
- Reminders run in `scripts/day_booking_reminders.php` (hourly).
- Tests: `tests/licence_test.php` (rules) and `tests/licence_mysql_test.php` (the whole flow on MySQL).

### Apps

- Business app: the Licence step in Business setup (form, a photo from the camera or gallery, state, reason, renewal), and the licence kinds in the kinds list, with Tamil words.
- Web admin: the Licences list with approve, reject and take back.
- Customer app: **Licence checked** on the business page.

### Later

- Per-country `DOCS` when we go beyond India.
- A PDF picker in the business app (the server already takes PDFs).
- Tamil words for the customer badge, with the rest of the customer app's Tamil.
