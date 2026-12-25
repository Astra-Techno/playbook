/// A "2026-08-30 09:00:00" time from the server, or null.
DateTime? parseSqlDateTime(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text.contains('T') ? text : text.replaceFirst(' ', 'T'));
}

/// A slot on today whose start is already behind [now] cannot be chosen.
bool slotStartHasPassed(String date, int hour, DateTime now) {
  final parts = date.split('-');
  if (parts.length != 3) return false;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return false;
  final start = DateTime(year, month, day, hour);
  return start.isBefore(now);
}
