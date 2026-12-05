import '../../core/phone_fields.dart';

export '../../core/phone_fields.dart' show PhoneFieldError, normalizeIndianMobile, isTenDigitMobile;

/// Owner staff list. Roles stay manager or viewer.

class StaffFieldError extends PhoneFieldError {
  const StaffFieldError(super.message);
}

/// Kept for existing call sites; prefers [normalizeIndianMobile].
String normalizeStaffPhone(String phone) {
  try {
    return normalizeIndianMobile(phone);
  } on PhoneFieldError catch (error) {
    throw StaffFieldError(error.message);
  }
}

List<Map<String, dynamic>> staffRows(Object? data) {
  if (data is! Map) return const [];
  final rows = data['staff'];
  if (rows is! List) return const [];
  return [
    for (final row in rows)
      if (row is Map && (row['role'] == 'manager' || row['role'] == 'viewer'))
        {
          'id': row['id'],
          'name': row['name'],
          'phone': row['phone'],
          'role': row['role'],
        },
  ];
}

String? staffRole(Object? value) {
  final role = value?.toString().trim() ?? '';
  if (role == 'manager' || role == 'viewer') return role;
  return null;
}

/// [name] creates the KoCourt account when the number has none; an existing account keeps its own name.
Map<String, dynamic> staffInviteBody({required int courtId, required String phone, required String role, String name = ''}) {
  return {
    'court_id': courtId,
    'phone': normalizeStaffPhone(phone),
    if (name.trim().isNotEmpty) 'name': name.trim(),
    'role': staffRole(role) ?? 'viewer',
  };
}

Map<String, String> staffRoleBody(String role) {
  return {'role': staffRole(role) ?? 'viewer'};
}

String staffRoleLabel(Object? role) {
  return role == 'manager' ? 'Manager' : 'Viewer';
}

String staffPermissionLine(Object? role) {
  if (role == 'manager') {
    return 'Calendar, bookings, walk-ins, attendance, closures, customers, members, coaching, and equipment at this venue';
  }
  return 'Calendar and bookings at this venue';
}
