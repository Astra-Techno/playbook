import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../widgets/sheets/walkin_sheet.dart';
import '../../widgets/tab_status.dart';
import 'booking_detail_screen.dart';
import 'daily_ledger_logic.dart';
import 'owner_copy.dart';
import 'register_logic.dart';
import 'walk_in_fields.dart';

/// Today as a ledger page: one row per hour, one column per court. Tap an empty line to write
/// a name and amount; tap a filled one to open it. Totals for cash, UPI and still to collect
/// sit at the top, as at the bottom of a ledger page. Built on the Court register's day data.
class DailyLedgerScreen extends StatefulWidget {
  final int courtId;
  const DailyLedgerScreen({super.key, required this.courtId});

  @override
  State<DailyLedgerScreen> createState() => _DailyLedgerScreenState();
}

class _DailyLedgerScreenState extends State<DailyLedgerScreen> {
  DateTime _day = DateTime.now();
  Map<String, dynamic> _court = {};
  List<Map<String, dynamic>> _spaces = [];
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _blocks = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _rows(Object? raw) =>
      raw is List ? [for (final r in raw) if (r is Map) Map<String, dynamic>.from(r)] : <Map<String, dynamic>>[];

  Future<void> _load() async {
    String? error;
    try {
      final res = await Api().get('/courts/${widget.courtId}/calendar', params: {'date': bookingDay(_day)});
      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      _court = data['court'] is Map ? Map<String, dynamic>.from(data['court'] as Map) : {};
      _spaces = _rows(data['sub_courts']);
      _bookings = _rows(data['bookings']);
      _blocks = _rows(data['blocked_slots']);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load the day.'));
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      _loading = false;
    });
  }

  void _move(int days) {
    setState(() {
      _day = _day.add(Duration(days: days));
      _loading = true;
    });
    _load();
  }

  Future<void> _write(int hour, LedgerColumn col) async {
    final saved = await WalkInSheet.show(
      context,
      courtId: widget.courtId,
      date: bookingDay(_day),
      startTime: ledgerStartTime(hour),
      spaceId: col.spaceId,
      spaces: _spaces,
    );
    if (saved == true) _load();
  }

  Future<void> _open(Map<String, dynamic> booking) async {
    final id = int.tryParse('${booking['id']}') ?? 0;
    if (id <= 0) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => BookingDetailScreen(bookingId: id)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final columns = ledgerColumns(_spaces);
    final page = ledgerPage(date: bookingDay(_day), court: _court, columns: columns, bookings: _bookings, blocks: _blocks);
    final till = tillTotals(_bookings);
    return Scaffold(
      backgroundColor: const Color(0xFFFFFDF7),
      appBar: AppBar(
        title: Text(ot('Today’s ledger'), style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(tooltip: ot('Previous day'), onPressed: () => _move(-1), icon: const Icon(Icons.chevron_left)),
          IconButton(tooltip: ot('Next day'), onPressed: () => _move(1), icon: const Icon(Icons.chevron_right)),
        ],
      ),
      body: _loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
                children: [
                  if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                  Text(otDay(_day), style: AppFonts.display(fontSize: 22, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      _total(ot('Cash'), till.cash),
                      _total(ot('UPI'), till.upi),
                      if (till.online > 0) _total(ot('Online'), till.online),
                      _total(ot('To collect'), till.toCollect, warn: till.toCollect > 0),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _header(columns),
                  for (final line in page) _line(line, columns),
                  if (page.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: TabEmptyMessage(icon: Icons.menu_book_outlined, title: ot('No hours set'), subtitle: ot('Set opening hours in Edit Venue.')),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _total(String label, double amount, {bool warn = false}) => Text(
        '$label ${rupees(amount)}',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: warn ? AppColors.error : AppColors.textPrimary),
      );

  Widget _header(List<LedgerColumn> columns) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFB9A98A), width: 2))),
      child: Row(
        children: [
          SizedBox(width: 64, child: Text(ot('Time'), style: const TextStyle(fontWeight: FontWeight.w800))),
          for (final c in columns) Expanded(child: Text(ot(c.label), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        ],
      ),
    );
  }

  Widget _line(LedgerRowLine line, List<LedgerColumn> columns) {
    return Container(
      constraints: const BoxConstraints(minHeight: 58),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE6DCC6)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 64,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(ledgerHourLabel(line.hour), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ),
          for (var i = 0; i < line.cells.length; i++) Expanded(child: _cell(line.hour, columns[i], line.cells[i])),
        ],
      ),
    );
  }

  Widget _cell(int hour, LedgerColumn col, LedgerCell cell) {
    final label = switch (cell.kind) {
      LedgerCellKind.free => '',
      LedgerCellKind.closed => ot(cell.name),
      LedgerCellKind.continued => '〃 ${cell.name}',
      LedgerCellKind.booked => cell.name,
    };
    final sub = cell.kind == LedgerCellKind.booked
        ? '${rupees(cell.amount)} · ${ot(switch (cell.method) {
            'cash' => 'Cash',
            'external_upi' => 'UPI',
            'pay_at_venue' => 'To collect',
            _ => 'Online',
          })}'
        : '';
    return InkWell(
      onTap: switch (cell.kind) {
        LedgerCellKind.free => () => _write(hour, col),
        LedgerCellKind.closed => null,
        _ => () => _open(cell.booking ?? const {}),
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label.isEmpty ? '+' : label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: cell.kind == LedgerCellKind.free ? AppColors.textDisabled : (cell.kind == LedgerCellKind.closed ? AppColors.textMuted : AppColors.textPrimary),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (sub.isNotEmpty)
              Text(sub, style: TextStyle(fontSize: 13, color: cell.method == 'pay_at_venue' ? AppColors.error : AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
