// Visits (home services: AC service, plumbers, RO, tank and deep cleaning, batteries): what the
// customer sees and sends. Plain logic, no widgets, so it is unit-tested. See docs/services/VISITS.md.

import 'dart:math' as math;
import '../../core/lang.dart';

import 'package:flutter/material.dart' show IconData, Icons;
import 'package:kocourt_shared/kocourt_shared.dart' show rupees, clockRange;

/// Visit kinds. Must match the visit kinds in backend/src/BusinessCategory.php. The server lists
/// an electrician or pest control only once its licence is checked.
const visitKinds = ['ac_service', 'plumber', 'ro_service', 'tank_cleaning', 'deep_cleaning', 'vehicle_battery', 'electrician', 'pest_control', //
  'carpenter', 'fridge_repair', 'washing_machine', 'tv_repair', 'inverter_service', 'gas_stove_repair', 'motor_pump_repair', 'locksmith', 'sofa_cleaning', 'termite_control', 'laundry', 'towing',
];

bool isVisitBusiness(Object? category) => visitKinds.contains('$category');

/// The bookable visit kinds in GET /places/categories.
List<Map<String, dynamic>> visitKindsOf(Object? reply) {
  final list = reply is Map ? reply['categories'] : null;
  return [
    for (final c in (list is List ? list : const []))
      if (c is Map && c['model'] == 'visit' && c['bookable'] == true) Map<String, dynamic>.from(c),
  ];
}

/// Where the visit's spot came from, in the confirm sheet: the area chosen on Home, the
/// phone's location now, or a pin on the map.
String spotWord(String source, {required bool set}) {
  if (!set) return tr('Where are you? Use your current location.');
  return switch (source) {
    'map' => tr('The spot you pinned on the map'),
    'gps' => tr('Your current location'),
    _ => tr('The area you chose on Home'),
  };
}

/// A plain icon for a kind with no photo yet.
IconData visitIcon(String kind) => switch (kind) {
  'ac_service' => Icons.ac_unit_rounded,
  'plumber' => Icons.plumbing_rounded,
  'ro_service' => Icons.water_drop_outlined,
  'tank_cleaning' => Icons.propane_tank_outlined,
  'deep_cleaning' => Icons.cleaning_services_outlined,
  'vehicle_battery' => Icons.battery_charging_full_rounded,
  'electrician' => Icons.electrical_services_rounded,
  'pest_control' => Icons.pest_control_outlined,
  'carpenter' => Icons.carpenter_rounded,
  'fridge_repair' => Icons.kitchen_outlined,
  'washing_machine' => Icons.local_laundry_service_outlined,
  'tv_repair' => Icons.tv_rounded,
  'inverter_service' => Icons.power_outlined,
  'gas_stove_repair' => Icons.local_fire_department_outlined,
  'motor_pump_repair' => Icons.water_outlined,
  'locksmith' => Icons.key_rounded,
  'sofa_cleaning' => Icons.weekend_outlined,
  'termite_control' => Icons.pest_control_outlined,
  'laundry' => Icons.iron_outlined,
  'towing' => Icons.car_crash_outlined,
  _ => Icons.home_repair_service_outlined,
};

/// The arrival windows of GET /places/:id/windows: 'HH:MM' start and end, and whether free.
List<({String from, String to, bool free})> windowsOf(Object? reply) {
  final list = reply is Map ? reply['windows'] : null;
  return [
    for (final w in (list is List ? list : const []))
      if (w is Map) (from: '${w['from']}', to: '${w['to']}', free: w['free'] == true),
  ];
}

/// Why a day shows no windows to book, for the customer; null when one is free.
String? noWindowsReason(Object? reply) {
  if (reply is! Map) return null;
  final why = switch ('${reply['closed']}') {
    'closed' => tr('They do not work on this day of the week. Pick another day.'),
    'not_taking' => tr('Not taking bookings on this date. Pick another day.'),
    'too_late' => tr('No window left today. Try tomorrow.'),
    _ => null,
  };
  if (why != null) return why;
  return windowsOf(reply).any((w) => w.free) ? null : tr('Fully booked on this day. Pick another day.');
}

/// Straight-line km between two spots, as the server measures the travel distance.
double kmBetween(double lat1, double lng1, double lat2, double lng2) {
  double rad(double d) => d * math.pi / 180;
  final a = math.pow(math.sin(rad(lat2 - lat1) / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(rad(lng2 - lng1) / 2), 2);
  return 2 * 6371 * math.asin(math.min(1, math.sqrt(a)));
}

/// How far the spot is from the business, and whether they come that far; null distance
/// when either has no spot.
({double? km, bool inArea}) reach({Object? fromLat, Object? fromLng, double? lat, double? lng, Object? areaKm}) {
  final bLat = num.tryParse('${fromLat ?? ''}')?.toDouble(), bLng = num.tryParse('${fromLng ?? ''}')?.toDouble();
  if (bLat == null || bLng == null || lat == null || lng == null) return (km: null, inArea: true);
  final km = (kmBetween(bLat, bLng, lat, lng) * 10).round() / 10;
  final area = num.tryParse('${areaKm ?? ''}');
  return (km: km, inArea: area == null || km <= area);
}

/// "0.7 km from them", or "15.6 km away. They travel up to 8 km."
String reachLine(({double? km, bool inArea}) r, Object? areaKm) {
  if (r.km == null) return '';
  final km = r.km! % 1 == 0 ? r.km!.toInt() : r.km;
  return r.inArea ? trf('{0} km from them', [km]) : trf('{0} km away. They travel up to {1} km.', [km, areaKm]);
}

/// What is wrong with the address, or null when it will do.
String? addressError(String address) {
  final a = address.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (a.length < 8) return tr('Enter the address: house, street and area');
  if (a.length > 200) return tr('Keep the address under 200 characters');
  return null;
}

/// The body for POST /places/:id/visits.
Map<String, dynamic> visitBookBody({
  required DateTime day,
  required String window,
  required List<int> serviceIds,
  required String address,
  required double lat,
  required double lng,
  String note = '',
  bool urgent = false,
  int? repeatMonths,
}) => {
  'date': '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
  // An urgent visit comes as soon as possible, not in a window.
  if (urgent) 'urgent': true else 'window': window,
  'repeat_months': ?repeatMonths,
  'service_ids': serviceIds,
  'address': address.trim().replaceAll(RegExp(r'\s+'), ' '),
  'lat': lat,
  'lng': lng,
  if (note.trim().isNotEmpty) 'note': note.trim(),
};

DateTime? _at(Object? v) => DateTime.tryParse('${v ?? ''}'.replaceFirst(' ', 'T'));

/// Where a visit stands, in a word, for its card and page.
String visitState(Map v, {DateTime? now}) {
  final n = now ?? DateTime.now();
  if (v['status'] == 'cancelled') return tr('Cancelled');
  return switch ('${v['attendance']}') {
    'done' => tr('Done'),
    'no_access' => tr('Missed'),
    'on_the_way' => tr('On the way'),
    _ => (_at(v['end'])?.isBefore(n) ?? false) ? tr('Past') : tr('Booked'),
  };
}

/// "Mon 28 Dec · 11 AM–1 PM".
String visitWhen(Map v, {DateTime? now}) {
  final start = _at(v['start']), end = _at(v['end']);
  if (start == null) return '';
  return '${trDay(start, now: now)} · ${end == null ? '' : clockRange(start, end)}';
}

/// "AC service · ₹599 · pay after the work".
String visitLine(Map v) => [
  if ('${v['services'] ?? ''}'.isNotEmpty) '${v['services']}',
  if (v['total'] != null) rupees(v['total']),
  if (v['status'] == 'confirmed' && v['attendance'] != 'done') tr('pay after the work'),
].join(' · ');

/// A booking row of GET /bookings that is a visit, shaped like GET /visits/mine.
Map<String, dynamic> visitFromBooking(Map b) => {
  'id': b['id'],
  'place': b['court_name'],
  'category': b['court_category'] ?? b['category'],
  'start': b['start_time'],
  'end': b['end_time'],
  'services': b['event_type'],
  'total': num.tryParse('${b['total_price'] ?? ''}'),
  'status': b['status'],
  'attendance': b['attendance'],
};

bool isVisitRow(Map b) => b['type'] == 'visit';

// ── Urgent visits today, and repeat visits ─────────────────────────────────

/// Today's urgent visit from the windows reply: {start, end, minutes, fee, free}, or null.
Map<String, dynamic>? urgentOf(Object? reply) {
  final u = reply is Map ? reply['urgent'] : null;
  return u is Map ? Map<String, dynamic>.from(u) : null;
}

/// The repeats the business offers: [3, 6].
List<int> repeatsOffered(Object? reply) => [
  if (reply is Map && reply['repeat_months'] is List)
    for (final m in reply['repeat_months'] as List)
      if (m is num) m.toInt(),
];

/// "As soon as possible, within 1 h 30 min".
String urgentLine(Map u) {
  final m = (u['minutes'] as num?)?.toInt() ?? 90;
  final h = m ~/ 60;
  final rest = m % 60;
  final within = [if (h > 0) '$h h', if (rest > 0) '$rest min'].join(' ');
  return trf('As soon as possible, within {0}', [within]);
}

/// "+ ₹200 urgent charge", or '' with none.
String urgentFeeLine(Map u) {
  final fee = num.tryParse('${u['fee'] ?? 0}') ?? 0;
  return fee > 0 ? trf('+ {0} urgent charge', [rupees(fee)]) : '';
}

/// "Just once", "Every 3 months".
String repeatWord(int? months) => months == null ? tr('Just once') : trf('Every {0} months', ['$months']);

