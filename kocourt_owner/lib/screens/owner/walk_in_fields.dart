import '../../core/phone_fields.dart';
import 'schedule_fields.dart';

class WalkInFieldError implements Exception {
  final String message;
  const WalkInFieldError(this.message);
}

/// Body for `POST /bookings` as a walk-in.
///
/// The server treats a non-empty guest name as a walk-in and stores the
/// start and end as datetimes. The date field and the owner id are not sent.
Map<String, dynamic> walkInBody({
  required int courtId,
  required String date,
  required int startHour,
  required String guestName,
  String guestPhone = '',
  int? spaceId,
  bool spaceRequired = false,
  String collectionMethod = 'pay_at_venue',
}) {
  final name = guestName.trim();
  final parts = date.split('-');
  if (courtId <= 0 || parts.length != 3 || name.isEmpty) {
    throw const WalkInFieldError('A guest name and a date are required.');
  }
  if (startHour < 0 || startHour > 23) {
    throw const WalkInFieldError('Choose an hour from 0 to 23.');
  }
  if (spaceRequired && (spaceId == null || spaceId <= 0)) {
    throw const WalkInFieldError('Choose a space.');
  }
  if (!walkInCollectionMethods.contains(collectionMethod)) {
    throw const WalkInFieldError('Choose how this price will be taken.');
  }
  String phone;
  try {
    phone = normalizeIndianMobile(guestPhone, required: false);
  } on PhoneFieldError catch (error) {
    throw WalkInFieldError(error.message);
  }
  final window = hourWindow(date, startHour);
  return {
    'court_id': courtId,
    if (spaceId != null && spaceId > 0) 'sub_court_id': spaceId,
    'start_time': window.start,
    'end_time': window.end,
    'guest_name': name,
    'guest_phone': phone,
    'type': 'hourly',
    'collection_method': collectionMethod,
  };
}

const walkInCollectionMethods = ['pay_at_venue', 'cash', 'external_upi'];

String bookingDay(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)}';
}

List<Map<String, dynamic>> spaceRows(dynamic payload) {
  final raw = payload is Map ? payload['sub_courts'] : null;
  if (raw is! List) return [];
  return [
    for (final row in raw)
      if (row is Map) Map<String, dynamic>.from(row),
  ];
}

String? collectionLabel(dynamic raw) {
  switch ('$raw') {
    case 'pay_at_venue':
      return 'Pay at venue';
    case 'cash':
      return 'Cash';
    case 'external_upi':
      return 'External UPI';
    default:
      return null;
  }
}

/// Body for `PUT /bookings/:id`. The server keeps the booking's length (its stored
/// price is for that length), so the new end is the new start plus [minutes].
Map<String, String> rescheduleBody({required String date, required int startHour, int minutes = 60}) {
  final window = hourWindow(date, startHour);
  final start = DateTime.parse(window.start.replaceFirst(' ', 'T'));
  return {'start_time': window.start, 'end_time': sqlDateTime(start.add(Duration(minutes: minutes)))};
}

/// Length of a booking row in minutes (60 when its times cannot be read).
int bookingMinutes(Map<String, dynamic> booking) {
  final start = DateTime.tryParse('${booking['start_time'] ?? ''}'.replaceFirst(' ', 'T'));
  final end = DateTime.tryParse('${booking['end_time'] ?? ''}'.replaceFirst(' ', 'T'));
  if (start == null || end == null || !end.isAfter(start)) return 60;
  return end.difference(start).inMinutes;
}

int rowsOnDate(List<Map<String, dynamic>> rows, String day, {bool annual = false}) {
  var count = 0;
  for (final row in rows) {
    final start = '${row['start_time'] ?? ''}';
    if (start.length < 10 || day.length < 10) continue;
    final repeats = annual && (row['repeat_annually'] == 1 || row['repeat_annually'] == '1' || row['repeat_annually'] == true);
    if (repeats) {
      if (start.substring(5, 10) == day.substring(5, 10)) count++;
    } else if (start.substring(0, 10) == day) {
      count++;
    }
  }
  return count;
}

Set<int> busyDayNumbers(dynamic payload) {
  if (payload is! Map) return {};
  final raw = payload['busy_days'];
  if (raw is! List) return {};
  return raw.map((day) => int.tryParse('$day') ?? 0).where((day) => day > 0).toSet();
}

String bookingPerson(Map<String, dynamic> booking) {
  final guest = '${booking['guest_name'] ?? ''}'.trim();
  if (guest.isNotEmpty) return guest;
  final user = '${booking['user_name'] ?? ''}'.trim();
  if (user.isNotEmpty) return user;
  return 'Player';
}

/// Local Asia/Kolkata wall clock is not required here; the phone clock is enough
/// for the owner sheet notice. The server decides attendance on create.
bool walkInStartHasPassed(String date, int startHour, [DateTime? now]) {
  final parts = date.split('-');
  if (parts.length != 3 || startHour < 0 || startHour > 23) return false;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return false;
  final start = DateTime(year, month, day, startHour);
  return !start.isAfter(now ?? DateTime.now());
}

/// Walk-in that ended (or started) in the past and is already checked in.
String? recordedAfterPlayLabel(Map<String, dynamic> booking, [DateTime? now]) {
  final guest = '${booking['guest_name'] ?? ''}'.trim();
  if (guest.isEmpty) return null;
  if ('${booking['attendance'] ?? ''}' != 'checked_in') return null;
  final endRaw = '${booking['end_time'] ?? booking['start_time'] ?? ''}';
  final end = DateTime.tryParse(endRaw.replaceFirst(' ', 'T'));
  if (end == null) return null;
  if (end.isAfter(now ?? DateTime.now())) return null;
  return 'Recorded after play';
}

/// Turns a single walk-in body into a weekly series for POST /bookings/recurring:
/// the same hour on the same weekday for [weeks] weeks (the server caps at 12).
Map<String, dynamic> weeklyWalkInBody(Map<String, dynamic> body, {required int weeks}) {
  final start = DateTime.parse('${body['start_time']}'.replaceFirst(' ', 'T'));
  final end = DateTime.parse('${body['end_time']}'.replaceFirst(' ', 'T'));
  final endsAtMidnight = end.hour == 0 && end.minute == 0 && end.difference(start) <= const Duration(hours: 24);
  if (end.day != start.day && !endsAtMidnight) {
    throw const WalkInFieldError('A weekly booking must end on the same day. Choose an earlier hour.');
  }
  if (weeks < 2 || weeks > 12) {
    throw const WalkInFieldError('Repeat for 2 to 12 weeks.');
  }
  final last = start.add(Duration(days: 7 * (weeks - 1)));
  return {
    ...body,
    'recurrence_days': [start.weekday % 7], // server: 0 = Sunday
    'recurrence_end_date': '${last.year}-${last.month.toString().padLeft(2, '0')}-${last.day.toString().padLeft(2, '0')}',
  };
}

/// Bookings at venues the user owns plus venues they staff, newest first, each once.
List<Map<String, dynamic>> mergeBookingRows(List<Map<String, dynamic>> owned, List<Map<String, dynamic>> staffed) {
  final seen = <String>{};
  final rows = [
    for (final row in [...owned, ...staffed])
      if (seen.add('${row['id']}')) row,
  ];
  rows.sort((a, b) => '${b['start_time'] ?? ''}'.compareTo('${a['start_time'] ?? ''}'));
  return rows;
}

/// One hour the add-booking sheet can offer.
class WalkInHour {
  final int hour;
  final bool taken;
  const WalkInHour(this.hour, {this.taken = false});
}

int _clock(Object? value, int fallback) {
  final hour = int.tryParse('${value ?? ''}'.trim().split(':').first);
  return hour == null || hour < 0 || hour > 23 ? fallback : hour;
}

/// The venue's open hours on [date], with hours that a live booking or a
/// closure already covers marked as taken. [busy] holds start/end datetime
/// pairs ('YYYY-MM-DD HH:MM:SS'), compared as text.
List<WalkInHour> walkInHours({
  required String date,
  Object? openTime,
  Object? closeTime,
  List<(String, String)> busy = const [],
}) {
  final open = _clock(openTime, 6);
  var close = _clock(closeTime, 22);
  // A close of 00:00 means the venue stays open to midnight.
  if (close == 0 && '${closeTime ?? ''}'.trim().isNotEmpty) close = 24;
  final first = close > open ? open : 6;
  final last = close > open ? close : 22;
  String two(int n) => n.toString().padLeft(2, '0');
  return [
    for (var h = first; h < last; h++)
      WalkInHour(h, taken: busy.any((span) {
        final slotStart = '$date ${two(h)}:00:00';
        final slotEnd = h + 1 >= 24 ? '$date 24:00:00' : '$date ${two(h + 1)}:00:00';
        return span.$1.compareTo(slotEnd) < 0 && span.$2.compareTo(slotStart) > 0;
      })),
  ];
}

/// The hour to preselect: the current hour on today's date when it is free,
/// else the next free hour, else the first free hour of the day.
int? defaultWalkInHour(List<WalkInHour> hours, {required String date, DateTime? now}) {
  final at = now ?? DateTime.now();
  final free = [for (final h in hours) if (!h.taken) h.hour];
  if (free.isEmpty) return null;
  if (date == bookingDay(at)) {
    for (final h in free) {
      if (h >= at.hour) return h;
    }
  }
  return free.first;
}

/// "7 AM", "12 PM", "9 PM".
String hourLabel(int hour) {
  final h = hour % 24;
  final twelve = h % 12 == 0 ? 12 : h % 12;
  return '$twelve ${h < 12 ? 'AM' : 'PM'}';
}

/// "5–6 AM", "11 AM–12 PM": the one hour a walk-in takes.
String hourRangeLabel(int hour) {
  final start = hourLabel(hour);
  final end = hourLabel(hour + 1);
  final sameHalf = start.endsWith(end.substring(end.length - 2));
  return sameHalf ? '${start.substring(0, start.length - 3)}–$end' : '$start–$end';
}

/// Reads GET /pricing-rules/calculate-day into hour → price. Null when the
/// reply is missing or odd, so the sheet simply shows no price.
Map<int, double>? walkInPrices(Object? data) {
  final raw = data is Map ? data['prices'] : null;
  final out = <int, double>{};
  if (raw is Map) {
    raw.forEach((k, v) {
      final h = int.tryParse('$k');
      final p = double.tryParse('${v ?? ''}');
      if (h != null && p != null && p > 0) out[h] = p;
    });
  } else if (raw is List) {
    for (var h = 0; h < raw.length; h++) {
      final p = double.tryParse('${raw[h] ?? ''}');
      if (p != null && p > 0) out[h] = p;
    }
  }
  return out.isEmpty ? null : out;
}

/// Owner list order: bookings still to come (today first, soonest first),
/// then past ones, most recent first.
List<Map<String, dynamic>> ownerBookingOrder(List<Map<String, dynamic>> rows, {DateTime? now}) {
  final at = now ?? DateTime.now();
  bool over(Map<String, dynamic> b) {
    final end = DateTime.tryParse('${b['end_time'] ?? b['start_time'] ?? ''}');
    return end != null && !end.isAfter(at);
  }
  final upcoming = [for (final b in rows) if (!over(b)) b]
    ..sort((a, b) => '${a['start_time'] ?? ''}'.compareTo('${b['start_time'] ?? ''}'));
  final past = [for (final b in rows) if (over(b)) b]
    ..sort((a, b) => '${b['start_time'] ?? ''}'.compareTo('${a['start_time'] ?? ''}'));
  return [...upcoming, ...past];
}

/// A confirmed booking whose hour is over reads as completed only when the business marked that
/// the customer came (checked in, or done for an appointment). Unmarked, it reads 'not_marked', so
/// the list asks "Did they come?" rather than counting it as played.
String ownerBookingStatus(Map<String, dynamic> b, {DateTime? now}) {
  final status = '${b['status'] ?? 'confirmed'}';
  if (status != 'confirmed' && status != 'paid') return status;
  final mark = '${b['attendance'] ?? ''}';
  if (mark == 'no_show') return 'no_show';
  final end = DateTime.tryParse('${b['end_time'] ?? ''}');
  if (end != null && !end.isAfter(now ?? DateTime.now())) {
    return mark == 'checked_in' || mark == 'done' ? 'completed' : 'not_marked';
  }
  return status;
}

/// Whether the booking's time is over.
bool bookingEnded(Map<String, dynamic> b, DateTime now) {
  final end = DateTime.tryParse('${b['end_time'] ?? ''}');
  return end != null && !end.isAfter(now);
}

/// Whether the business can still mark a booking that ended: up to a week after (the server's rule).
bool lateMarkOpen(Map<String, dynamic> b, DateTime now) {
  final end = DateTime.tryParse('${b['end_time'] ?? ''}');
  return end != null && !end.isAfter(now) && now.isBefore(end.add(const Duration(days: 7)));
}

bool bookingCancelled(Map<String, dynamic> booking) => '${booking['status'] ?? ''}' == 'cancelled';

/// Live bookings first (by start), cancelled ones last: a cancelled booking stays
/// visible but never reads as the day's business.
List<Map<String, dynamic>> calendarDayOrder(List<Map<String, dynamic>> bookings) {
  final rows = [...bookings];
  rows.sort((a, b) {
    final byState = (bookingCancelled(a) ? 1 : 0) - (bookingCancelled(b) ? 1 : 0);
    if (byState != 0) return byState;
    return '${a['start_time'] ?? ''}'.compareTo('${b['start_time'] ?? ''}');
  });
  return rows;
}

/// (live, cancelled) counts for the day header.
(int, int) calendarDayCounts(List<Map<String, dynamic>> bookings) {
  final cancelled = bookings.where(bookingCancelled).length;
  return (bookings.length - cancelled, cancelled);
}
