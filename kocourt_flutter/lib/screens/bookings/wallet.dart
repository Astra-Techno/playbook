import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/lang.dart';
import '../places/class_logic.dart' show feeLine, isClassRow;
import '../places/places_logic.dart' show isHallRow;
import 'ko_ticket.dart';

// My bookings as a wallet of tickets: the next one on top as a navy card with its QR, the rest
// as stubs with the date torn off on the left. One shape for every kind of booking.

enum ChipTone { good, plain, warn }

class WalletEntry {
  const WalletEntry({
    required this.name,
    required this.route,
    this.start,
    this.end,
    this.kind,
    this.line = '',
    this.chip = '',
    this.tone = ChipTone.plain,
    this.photo,
    this.passId,
  });

  final String name;
  final String route;
  final DateTime? start;
  final DateTime? end;

  /// "SALON", "MARRIAGE HALL": the place's kind, shown small above the name.
  final String? kind;
  final String line;
  final String chip;
  final ChipTone tone;
  final String? photo;

  /// The booking whose QR the next-ticket card shows; null when there is nothing to scan.
  final int? passId;
}

String _hm(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute == 0 ? '' : ':${d.minute.toString().padLeft(2, '0')}';
  return '$h$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// Any row of My bookings (sports, hall, appointment, visit or class) as a ticket entry.
WalletEntry walletEntry(Map<String, dynamic> b) {
  String text(Object? v) => '${v ?? ''}'.trim();
  final id = int.tryParse(text(b['id']));
  if (isClassRow(b)) {
    final s = Map<String, dynamic>.from(b['class'] as Map);
    final next = s['next'] is Map ? s['next'] as Map : const {};
    final overdue = s['fee_state'] == 'overdue', due = s['fee_state'] == 'due';
    return WalletEntry(
      name: text(s['place']),
      // A trial has no page of its own: its place's page.
      route: s['trial'] == true ? '/places/${s['place_id']}' : '/classes/${s['id']}',
      start: ticketTime(next['start']),
      end: ticketTime(next['end']),
      kind: text(s['kind']),
      line: [text(s['batch']), text(s['student'])].where((v) => v.isNotEmpty).join(' · '),
      chip: s['trial'] == true ? tr('Trial') : (overdue || due ? feeLine(s) : tr('In the batch')),
      tone: overdue || due ? ChipTone.warn : ChipTone.good,
      photo: text(s['photo']),
    );
  }
  final start = ticketTime(b['start_time']);
  final end = ticketTime(b['end_time']);
  final times = start == null ? '' : (end == null ? _hm(start) : ticketTimeRange(start, end));
  final name = text(b['court_name']).isEmpty ? tr('Your booking') : text(b['court_name']);
  final kind = text(b['kind']);
  final photo = text(b['photo']);
  if (isHallRow(b)) {
    final n = b['hall_sessions'] as int? ?? 1;
    return WalletEntry(
      name: name,
      route: b['payment_id'] == null ? '/bookings' : '/hall-booking/${b['payment_id']}',
      start: start,
      end: end,
      kind: kind,
      line: [text(b['event_type']), n == 1 ? tr('1 session') : trf('{0} sessions', [n]), if (b['guests'] != null) trf('{0} guests', [b['guests']])]
          .where((v) => v.isNotEmpty)
          .join(' · '),
      chip: tr('Booked'),
      tone: ChipTone.good,
      photo: photo,
      passId: id,
    );
  }
  if (b['type'] == 'appointment') {
    return WalletEntry(
      name: name,
      route: '/appointments/$id',
      start: start,
      end: end,
      kind: kind,
      line: [times, text(b['event_type'])].where((v) => v.isNotEmpty).join(' · '),
      chip: tr('Pay at the shop'),
      photo: photo,
      passId: id,
    );
  }
  if (b['type'] == 'visit') {
    return WalletEntry(
      name: name,
      route: '/visits/$id',
      start: start,
      end: end,
      kind: kind,
      line: times.isEmpty ? tr('Comes to your address') : trf('Comes home {0}', [times]),
      chip: tr('Pay after the work'),
      photo: photo,
    );
  }
  final space = text(b['sub_court_name']).isNotEmpty ? text(b['sub_court_name']) : text(b['space_name']);
  return WalletEntry(
    name: name,
    route: '/booking-confirmation/$id',
    start: start,
    end: end,
    kind: kind,
    line: [times, space].where((v) => v.isNotEmpty).join(' · '),
    chip: tr('Confirmed'),
    tone: ChipTone.good,
    photo: photo,
    passId: id,
  );
}

/// "TODAY · IN 2H 10M", "TOMORROW · 6 PM", "WED 30 DEC · 9:30 AM": the next card's kicker.
String nextKicker(DateTime? start, DateTime now) {
  if (start == null) return tr('Coming up').toUpperCase();
  final day = DateTime(start.year, start.month, start.day);
  final today = DateTime(now.year, now.month, now.day);
  final gap = day.difference(today).inDays;
  final left = start.difference(now);
  if (!left.isNegative && left.inHours < 12 && gap == 0) {
    final h = left.inHours, m = left.inMinutes % 60;
    return '${tr('Today')} · ${trf('in {0}', [h > 0 ? '${h}h ${m}m' : '${m.clamp(1, 59)}m'])}'.toUpperCase();
  }
  if (left.isNegative) return tr('On now').toUpperCase();
  final when = gap == 0 ? tr('Today') : (gap == 1 ? tr('Tomorrow') : '${ticketWeekday(start)} ${ticketDate(start)}');
  return '$when · ${_hm(start)}'.toUpperCase();
}

/// The next booking: navy card with its QR, one tap from the desk.
class NextTicketCard extends StatefulWidget {
  const NextTicketCard({super.key, required this.entry});
  final WalletEntry entry;

  @override
  State<NextTicketCard> createState() => _NextTicketCardState();
}

class _NextTicketCardState extends State<NextTicketCard> {
  String? _qr;

  @override
  void initState() {
    super.initState();
    final id = widget.entry.passId;
    if (id != null) {
      loadPass(id).then((p) {
        if (mounted && p.$1 != null) setState(() => _qr = p.$1);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(22),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => context.push(e.route),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.22), blurRadius: 28, offset: const Offset(0, 12))],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nextKicker(e.start, DateTime.now()),
                          style: const TextStyle(color: AppColors.amber, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                      const SizedBox(height: 4),
                      Text(e.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
                      if (e.line.isNotEmpty)
                        Text(e.line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 13)),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 40,
                        child: FilledButton(
                          onPressed: () => context.push(e.route),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.amber,
                            foregroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(tr('Show ticket'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_qr != null) ...[
                  const SizedBox(width: 14),
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                    child: QrImageView(
                      data: _qr!,
                      size: 86,
                      padding: EdgeInsets.zero,
                      semanticsLabel: tr('Check-in QR code'),
                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppColors.primary),
                      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppColors.primary),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A coming booking as a stub: the date on the left behind a tear line, then what and where.
class TicketStub extends StatelessWidget {
  const TicketStub({super.key, required this.entry, this.onLongPress});
  final WalletEntry entry;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final s = e.start;
    final (chipBg, chipFg) = switch (e.tone) {
      ChipTone.good => (const Color(0xFFE3F3EC), AppColors.secondary),
      ChipTone.warn => (const Color(0xFFFFF4E0), const Color(0xFFB45309)),
      ChipTone.plain => (AppColors.creamDeep, AppColors.primary),
    };
    final photo = (e.photo ?? '').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => context.push(e.route),
          onLongPress: onLongPress,
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 64,
                    color: const Color(0xFFF4F5F7),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: s == null
                        ? const Icon(Icons.event_rounded, color: AppColors.primary)
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(ticketDate(s).split(' ').last.toUpperCase(),
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFB45309))),
                              Text('${s.day}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary, height: 1.1)),
                              Text(ticketWeekday(s), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                            ],
                          ),
                  ),
                  const _DashedEdge(),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if ((e.kind ?? '').isNotEmpty)
                            Text(e.kind!.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.textSecondary)),
                          Text(e.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary)),
                          if (e.line.isNotEmpty)
                            Text(e.line, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                          if (e.chip.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(99)),
                              child: Text(e.chip, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: chipFg)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (photo.isNotEmpty)
                    SizedBox(
                      width: 62,
                      child: Image.network(photo, fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.creamDeep)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedEdge extends StatelessWidget {
  const _DashedEdge();

  @override
  Widget build(BuildContext context) => SizedBox(width: 2, child: CustomPaint(painter: _VDashes()));
}

class _VDashes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.playerBorder
      ..strokeWidth = 2;
    for (double y = 0; y < size.height; y += 8) {
      canvas.drawLine(Offset(1, y), Offset(1, (y + 4).clamp(0, size.height)), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
