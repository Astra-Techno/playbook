# Classes: tuition, music, dance, abacus, spoken English, silambam

Draft, 25 Dec 2026. The fourth booking method for local businesses, after quotes (`WEDDING_SERVICES.md`), appointments (`APPOINTMENTS.md`) and visits (`VISITS.md`). It is for businesses that teach a group the same thing every week and charge by the month. A customer, often a parent, joins a **batch** for a student and pays the monthly fee at the class. These are the `class` kinds in `BusinessCategory` (see `CATEGORIES.md`).

Sports coaching at a venue (`CoachingSession`) stays as it is: one-off sessions at a court. A class is different. It is the same group, on the same days, every week, for months.

## 1. Who it is for, first

| Kind | Example batches |
|---|---|
| Tuition | Class 10 Maths, Mon Wed Fri 5–6 PM, 15 seats, ₹1,200 a month |
| Abacus | Level 1, Sat Sun 10–11 AM, 12 seats, ₹800 a month |
| Spoken English | Beginners, Tue Thu 7–8 PM, 20 seats, ₹1,500 a month |
| Bharatanatyam | Juniors (6–10 years), Sat 4–6 PM, 20 seats, ₹1,000 a month |
| Carnatic music | Vocal beginners, Sun 9–10 AM, 8 seats, ₹1,000 a month |
| Silambam | Morning batch, Mon to Sat 6–7 AM, 25 seats, ₹600 a month |

All six are in the Classes section on Home. None needs a licence check.

## 2. How it works for a customer

1. They find a class near them from **Classes** on Home, as with every section. Each card shows the fee from the cheapest batch and how many batches have seats.
2. The business page lists its **batches**. Each shows the name, the days and the time, who it is for (an age or level, if set), the monthly fee, the seats left, and whether it is at the class or online.
3. They tap **Join** on a batch. The sheet asks for the **student's name** (filled with their own name) and, optionally, the age. It also says which day this month's fee is due and how much.
4. The seat is confirmed at once, and they **pay the fee at the class**.
5. It shows in Bookings, and in Upcoming on Home when the next class is today or tomorrow. The class page shows the next class, the fee and when it is due, Call and Directions, and **Leave the batch**.
6. They are reminded the day before a fee is due, until the business marks it paid.

A parent can join more than one child to the same batch, up to 3 students.

## 3. How it works for the business

- **Setup** (the same Business setup screen): what it is, its details, and whether it teaches at the class, online or both. There are no opening hours: each batch has its own days and time.
- **Batches:** add, change or close a batch. Each batch has:
  - a name
  - the weekdays and a start and end time
  - the seats
  - the monthly fee
  - who it is for (optional)
  - at the class or online
  - the date it starts (optional, for a new batch)

  At least one open batch is needed before customers can join.
- **Students** (one batch at a time): each student with the parent's name, Call, the date joined, and whether this month is **Paid**. Tapping **Paid** marks the month. The business can remove a student with a reason, and the parent is told.
- **Add a student** taken by phone or at the door: a name, a phone number, the student's name, and whether the first month is paid. This takes a seat like an app booking.
- **Fees due:** the students whose fee is due or overdue across all batches, with Call and Paid.

## 4. Decisions

| Question | Decision |
|---|---|
| Payment | **Pay at the class** for now. The business marks each month, plan or course paid; the amount as it was that day is kept in `class_fee_payments` and counts in the owner's desk total. Paying online comes later, through the same checkout as courts |
| Confirmation | Instant: a seat is held while seats are left |
| Fee day | The day of the month the student joined (the 29th, 30th and 31st count as the 28th). A batch that hasn't started yet counts from its start date |
| When a month is paid | `paid_until` moves one month ahead. A fee is **due** on the fee day and **overdue** 7 days after |
| Reminder | One push and notification the day before the fee day, if unpaid (the hourly reminders script, once a day) |
| Trial class | A batch can offer one trial day, free or paid at the class (§6) |
| Students per customer | Up to 3 in one batch, and up to 10 across all classes |
| Leaving | The customer can leave at any time and the seat is freed. Nothing was paid online, so there is nothing to refund |
| Removing | The business can remove a student with a reason, and the parent is told |
| Changing a batch | Days, time and fee can change, and the students are told. Seats can't go below the students already in it |
| Closing a batch | Closed batches take no new students. The students already in it stay until they leave or are removed |
| Attendance | Not yet. It comes with a later round, from the coaching attendance marks |

## 5. How it is built

### Server (PR C1, done)

- **Tables** (migration `062_classes.sql`):
  - `class_batches`: court_id, name, for_whom, weekdays (`1,3,5`, Monday = 1), start_time, end_time, seats, monthly_fee, mode (`place` or `online`), starts_on, status (`open` or `closed`), created_at.
  - `class_students`: batch_id, user_id (null for a phone student), parent_name, phone, student_name, student_age, source (`app` or `team`), state (`active`, `left` or `removed`), reason, joined_on, paid_until, created_at. Fee reminders are sent once each through the notifications log.
- **`ClassBatch`** (the logic, unit-tested): clean a batch, the next class, seats left, the fee day, due and overdue, mark paid, the limits.
- **API** (`ClassController`):
  - `GET /places/:id/batches`: the open batches with seats left (public). The team also sees closed batches.
  - `POST /places/:id/batches` and `POST /batches/:id`: add and change a batch (the team).
  - `POST /batches/:id/join {student_name, student_age}`: a customer joins.
  - `POST /batches/:id/students`: the team adds a phone student.
  - `GET /batches/:id/students`: the students of a batch (the team).
  - `GET /places/:id/fees`: the fees due and overdue (the team).
  - `POST /students/:id/paid`, `POST /students/:id/remove {reason}` (the team), and `POST /students/:id/leave` (the customer).
  - `GET /classes/mine` and `GET /students/:id`: the customer's classes.
- **Wiring:**
  - `PlaceSetup`: the class kinds have no hours, and need at least one batch.
  - `PlaceController`: the list's fee from the cheapest batch and the batches with seats; the page's `class` part.
  - `ExploreController::upcoming`: kind `class`, for a class today or tomorrow, or a fee due within 2 days.
  - Bookings: the customer's classes in their own list (they aren't rows in `bookings`, which are for times).
  - The reminders script: fee reminders.

### Business app (PR C2, done)

- `kocourt_owner/lib/screens/owner/class_fields.dart`: the class kinds, the batch and student bodies with their checks, fee words. Unit-tested in `test/class_fields_test.dart`.
- `class_screens.dart`:
  - **Batches**: each batch's days, time, seats and fee, with a "fees to collect" card on top. Add a batch, or change one (students are told when the days, time or fee change). Close a batch to new students.
  - **Students** of a batch: the fee state (paid until, first fee, due, overdue), Call, Mark fee paid, and Remove with a reason. Add a student taken by phone or at the door, with the first month paid or not.
  - **Fees to collect**: due and overdue fees across all batches, the longest waiting first.
- Business setup: the class kinds, "Students can join your batches", and a Batches card. No advance, GST or capacity box, since each batch has its own seats and the fee is paid at the class.
- Venue page: Batches, Fees and Business setup quick actions. Staff without desk access see the batches read-only.
- Tamil for every line. The Tamil check now also scans double-quoted words.

### Customer app (PR C3, done)

- `kocourt_flutter/lib/screens/places/class_logic.dart`: kinds, batch facts, the fee lines ("Pay ₹1,300 at the class today, then on the 25th of each month"), the join body, fee states, and classes as Bookings rows. Unit-tested in `test/class_logic_test.dart`.
- `class_view.dart`:
  - **Business page:** what they teach, Call / WhatsApp / Directions, and the open batches with days, time, who it is for, seats left, the next class and the fee. Join, or Full.
  - **Join sheet:** the student's name (the customer's own to start) and age, and when the fee is due.
  - **Class page** at `/classes/:id`: the batch, the student, the next class, the fee and when it is due, Call and Directions (no directions for an online batch), and Leave the batch.
  - **Bookings card**, from `GET /classes/mine`.
- **Classes on Home:** "Classes near you", with a day filter for batches that meet that weekday. Each card shows "From ₹… a month", "N batches with seats" and "Join now".
- **Upcoming:** the next class, or "Fee due today" / "Fee overdue" when a fee is owed.
- Also fixed on every place page: the Call / WhatsApp / Directions labels stay on one line.

## 6. Gym plans by months, freezing and trial days

Gyms sell months, not batches: monthly, quarterly, half-yearly and yearly plans (longer is cheaper), freezing a membership, and paid trial passes. Every class kind can use these; they are optional on each batch.

- **Plans:** besides the monthly fee, a batch can sell 3, 6 or 12 months for one price. The customer picks a plan when joining (`plan_months`), and the team can pick one for a member taken at the desk. Each time the team marks it paid, `paid_until` moves that many months on, and the fee reminder says the plan's price.
- **Freezing:** a batch allows up to 0 to 90 freeze days each time a member pays (`freeze_days`). A paid member, or the team for them, freezes from today (or a later day before the paid-until day) for some days. `paid_until` moves on by those days. There is one freeze at a time, and the days start again at the next payment. The other side is told.
- **Trial day:** a batch can offer one trial, free or for up to ₹2000 paid at the class (`trial: {fee}`). The customer picks a class day in the next two weeks and who is coming. There is one trial per customer per business, none for its members, and up to 5 trials a class. Trials show in Bookings and under their batch for the team, with Call. Either side can cancel before the class starts, and the other side is told.

API: `POST /batches/:id/trial {date, name}`, `GET /places/:id/trials` (team), `POST /trials/:id/cancel`, `POST /students/:id/freeze {from, days}`; `GET /classes/mine` adds `trials`. The batch body takes `plans: [{months, fee}]`, `freeze_days` and `trial`.

Built in `backend/src/ClassPlans.php` (migration 079). Tests: `tests/class_plans_test.php`, `tests/class_plans_mysql_test.php`.

## 7. Courses of a set number of classes

Driving schools sell packages, such as 15 classes with the learner's licence (LLR) included. Music and dance schools sell 8- or 12-class packages. A batch can be a **course** instead of a monthly batch:

- The team sets the number of classes (1 to 100) and what it includes (optional, like "LLR included"). The fee is the course price, **paid once** at the class. A course has no plans by months and no freezing. A trial day (§6) still works.
- The team marks each class done for a student (and can take the last one back). The customer sees "4 of 15 classes done · 11 left" on the ticket and in Bookings, and is told after each class.
- At the last class the student has **finished** (state `finished`): the seat frees, the ticket says "Course finished", and it moves to past bookings. Taking the last class back reopens it, if a seat is free.
- A batch with students stays a course or a monthly batch, because their fees were agreed that way. To change it, make a new batch.

API: the batch body takes `course: {sessions, note}` or `course: null`; the batch and student replies carry `course` (`{sessions, note}`, and for a student also `done`, `left`, `finished_on`). `POST /students/:id/class-done {undo?}` (team).

Built in `backend/src/ClassCourse.php` (migration 080). Tests: `tests/class_course_test.php`, `tests/class_course_mysql_test.php`.

## Later

- Attendance, and paying the fee online (see Decisions).
