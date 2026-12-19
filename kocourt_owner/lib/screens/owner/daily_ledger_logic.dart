// Pure rules behind the daily ledger page (tested in test/daily_ledger_logic_test.dart).
// Same day data as the Court register: GET /courts/:id/calendar?date=… (court, sub_courts,
// bookings, blocked_slots). One row per hour, one column per court, like a ledger page.

enum LedgerCellKind { free, booked, continued, closed }

class LedgerCell {
  const LedgerCell({required this.kind, this.name = '', this.amount = 0, this.method = '', this.booking});
  final LedgerCellKind kind;
  final String name;
  final double amount;

  /// cash, external_upi, pay_at_venue (still to collect) or online.
  final String method;
  final Map<String, dynamic>? booking;
}

class LedgerRowLine {
  const LedgerRowLine({required this.hour, required this.cells});

  /// 0–23, the hour this row starts.
  final int hour;
  final List<LedgerCell> cells;
}

class LedgerColumn {
  const LedgerColumn({required this.spaceId, required this.label});

  /// Null for a one-court venue (the venue itself).
  final int? spaceId;
  final String label;
}

DateTime? _at(Object? raw) => DateTime.tryParse('${raw ?? ''}');

bool _blank(Object? v) => v == null || '$v'.trim().isEmpty;

int _hourOf(Object? hhmm, int fallback) {
  final text = '${hhmm ?? ''}';
  final h = int.tryParse(text.split(':').first);
  return h ?? fallback;
}

/// Courts across the top: Court 1, Court 2… or the venue itself when it has no spaces.
List<LedgerColumn> ledgerColumns(List<Map<String, dynamic>> spaces) {
  if (spaces.isEmpty) return const [LedgerColumn(spaceId: null, label: 'Court')];
  return [
    for (final s in spaces)
      LedgerColumn(spaceId: int.tryParse('${s['id']}'), label: '${s['name'] ?? 'Court'}'),
  ];
}

/// Hours down the side: opening to closing. Closing at 00:00 runs to midnight.
List<int> ledgerHours(Map<String, dynamic> court) {
  final open = _hourOf(court['open_time'], 6);
  var close = _hourOf(court['close_time'], 22);
  if (close == 0) close = 24;
  if (close <= open) close = 24;
  return [for (var h = open; h < close; h++) h];
}

bool _forColumn(Map<String, dynamic> row, int? spaceId) =>
    spaceId == null || _blank(row['sub_court_id']) || '${row['sub_court_id']}' == '$spaceId';

String _method(Map<String, dynamic> b) {
  final m = '${b['collection_method'] ?? ''}';
  if (m == 'cash' || m == 'external_upi' || m == 'pay_at_venue') return m;
  return 'online';
}

String _name(Map<String, dynamic> b) {
  for (final key in ['guest_name', 'user_name']) {
    if (!_blank(b[key])) return '${b[key]}'.trim();
  }
  return 'Player';
}

/// The page for one day. A booking fills the row it starts in; the rows it carries on into
/// say so; a block closes its rows; everything else is free to write in.
List<LedgerRowLine> ledgerPage({
  required String date,
  required Map<String, dynamic> court,
  required List<LedgerColumn> columns,
  required List<Map<String, dynamic>> bookings,
  required List<Map<String, dynamic>> blocks,
}) {
  final day = DateTime.tryParse(date);
  if (day == null) return const [];
  final confirmed = bookings.where((b) => '${b['status'] ?? 'confirmed'}' == 'confirmed').toList();
  final rows = <LedgerRowLine>[];
  for (final hour in ledgerHours(court)) {
    final from = DateTime(day.year, day.month, day.day, hour);
    final to = from.add(const Duration(hours: 1));
    final cells = <LedgerCell>[];
    for (final col in columns) {
      LedgerCell cell = const LedgerCell(kind: LedgerCellKind.free);
      for (final block in blocks.where((b) => _forColumn(b, col.spaceId))) {
        final s = _at(block['start_time']);
        final e = _at(block['end_time']);
        if (s != null && e != null && s.isBefore(to) && e.isAfter(from)) {
          cell = LedgerCell(kind: LedgerCellKind.closed, name: _blank(block['reason']) ? 'Closed' : '${block['reason']}');
        }
      }
      if (cell.kind == LedgerCellKind.free) {
        for (final b in confirmed.where((b) => _forColumn(b, col.spaceId))) {
          final s = _at(b['start_time']);
          final e = _at(b['end_time']);
          if (s == null || e == null || !s.isBefore(to) || !e.isAfter(from)) continue;
          final starts = !s.isBefore(from);
          cell = LedgerCell(
            kind: starts ? LedgerCellKind.booked : LedgerCellKind.continued,
            name: _name(b),
            amount: starts ? (double.tryParse('${b['total_price'] ?? ''}') ?? 0) : 0,
            method: _method(b),
            booking: b,
          );
          break;
        }
      }
      cells.add(cell);
    }
    rows.add(LedgerRowLine(hour: hour, cells: cells));
  }
  return rows;
}

/// "6 AM", "12 PM", "11 PM".
String ledgerHourLabel(int hour) {
  final h = hour % 24;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12 ${h < 12 ? 'AM' : 'PM'}';
}

/// "06:00" for the add-booking sheet.
String ledgerStartTime(int hour) => '${(hour % 24).toString().padLeft(2, '0')}:00';
