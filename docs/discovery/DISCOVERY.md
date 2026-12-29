# Step 5: discovery and reminders

The design is on the step 5 boards of the design canvas. The app and the website work the same way.

## Search (`GET /search`, `/search/suggest`, `/search/trending`)

- Search uses the same list of places as Home (`ExploreController::candidates`): places that are listed, bookable and near the customer, with price, rating and distance.
- **How words match:** every word the customer types must start a word in the place's name, sport or kind (English or Tamil), section or area.
  - Words that don't say which place are skipped: court, near, me, book and similar.
  - "badminton courts near me" looks for badminton.
  - "ac" finds "AC repair" but not "courts".
- **Sport names:** a sports place goes by its sport. "shuttle" is Badminton and "turf" is Football, as in the apps' `constants.dart`.
- **Filters:**
  - section
  - open now
  - has offers (only offers everyone can get, not code-only ones)
  - price range (`from_price`)
  - minimum rating
  - distance in km
  - extras for sports places (indoor, parking, floodlights, coaching), from their amenities
- **Sort:** nearest, cheapest, top rated, or free soonest.
- **Each result** is a Home card plus:
  - `offer`: its badge, or null.
  - `open_now`.
  - `free`: the next free time today. For a sports place that's the next free hour; for a salon or service it's the first free time.
- **Paging:** a page holds 30 results. Only those 30 get their free time worked out; "free soonest" works out 60.
- **Suggestions:** as the customer types, up to 4 kinds with how many are near ("Badminton · 12") and the 5 nearest places whose name matches.
- **Trending:** the kinds booked most this week near the customer. Nothing a customer types is stored.

## Saved places (`GET /favorites?full=1`)

- The places the customer hearted, as cards, with their offer and free time today.
- A saved place is listed however far away it is; the distance is shown.

## Tell me when it frees up (`POST /places/{id}/watch`, `GET /watches`, `DELETE /watches/{id}`)

- **What can be watched:** up to 4 hours on one day, up to 30 days ahead, at a listed sports place, on one court or on any. A customer can watch up to 10 at a time.
- **When a booking is cancelled** (`BookingController::cancel`):
  - Every watch it overlaps hears about it, as long as those hours are now free.
  - Each watcher gets one message, "6 – 7 PM is free at …", and whoever books first gets the slot.
  - A watch on Court B hears only about Court B.
  - The customer who cancelled isn't told about their own slot.
- **When a watch ends:** once it has told its customer, or when its day has passed (the hourly cron clears those).

## Reminders and choices (`GET/POST /me/reminders`)

- **Before a booking:** `users.reminder_minutes` sets how early, one of 0 (never), 60, 120 (the default), 240 or 1440.
  - The hourly cron (`day_booking_reminders.php`) sends one reminder per booking.
  - Hours booked back to back get one reminder, for the first hour.
  - Because the cron runs hourly, a reminder can arrive up to an hour earlier than the chosen time.
- **Slots being watched:** `notify_watch`.
- **Offers at saved places:** `notify_offers`. When a place starts an offer, customers who saved it get one message. Offers that need a code aren't announced.

## Book again (`GET /explore/again`)

- **What counts as a habit:** the same sports place, weekday and start hour in at least 2 of the last 5 weeks.
- **What is suggested:** that habit's next date, for the same number of hours.
  - It uses the same court as last time, or another one if that court is taken.
  - It isn't suggested when every court is taken or the customer has already booked that time.
  - It includes the price, and the offer price when an offer covers that hour.
