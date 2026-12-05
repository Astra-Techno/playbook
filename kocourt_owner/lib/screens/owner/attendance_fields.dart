String? attendanceLabel(dynamic raw) {
  switch ('$raw') {
    case 'checked_in':
      return 'Checked in';
    case 'no_show':
      return 'No-show';
    default:
      return null;
  }
}

bool attendanceUnmarked(Map<String, dynamic> booking) {
  final status = '${booking['status'] ?? ''}';
  final mark = '${booking['attendance'] ?? ''}'.trim();
  return status == 'confirmed' && mark.isEmpty;
}

/// Whether the server says this user may [action] ('change', 'attendance', 'collect') on the booking.
/// An older server sends no `can` map; then the buttons show and the server still decides.
bool bookingAllows(Map<String, dynamic> booking, String action) {
  final can = booking['can'];
  return can is! Map || can[action] == true;
}
