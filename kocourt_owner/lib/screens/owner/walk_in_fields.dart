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

Map<String, String> rescheduleBody({required String date, required int startHour}) {
  final window = hourWindow(date, startHour);
  return {'start_time': window.start, 'end_time': window.end};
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
  if (end.day != start.day) {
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
