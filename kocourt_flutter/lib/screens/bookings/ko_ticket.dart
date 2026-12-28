import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/lang.dart';

// One ticket for every kind of booking: the place's photo and kind on navy, the day, time and
// space in big type, a tear line, and the QR the desk scans. Kinds the customer does not go to
// (a home visit) or that have no single visit (a class) show a line in place of the QR.

const _weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "TUE" for the ticket's day column.
String ticketWeekday(DateTime d) => tr(_weekdays[d.weekday - 1]);

/// "29 Dec".
String ticketDate(DateTime d) => '${d.day} ${tr(_months[d.month - 1])}';

String _clock(DateTime d, {bool meridiem = true}) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute == 0 ? '' : ':${d.minute.toString().padLeft(2, '0')}';
  return meridiem ? '$h$m ${d.hour < 12 ? 'AM' : 'PM'}' : '$h$m';
}

/// "6–7 PM", "9:30–10:15 AM", "11 AM–1 PM": short enough for the ticket's middle column.
String ticketTimeRange(DateTime start, DateTime? end) {
  if (end == null || !end.isAfter(start)) return _clock(start);
  final sameHalf = (start.hour < 12) == (end.hour < 12) && end.difference(start).inHours < 12 && end.day == start.day;
  return sameHalf ? '${_clock(start, meridiem: false)}–${_clock(end)}' : '${_clock(start)}–${_clock(end)}';
}

/// "1d 2h", "2h 10m", "25m": how long until it starts.
String ticketCountdown(DateTime start, DateTime now) {
  final left = start.difference(now);
  if (left.isNegative) return '';
  if (left.inDays >= 1) return trf('Starts in {0}', ['${left.inDays}d ${left.inHours % 24}h']);
  if (left.inHours >= 1) return trf('Starts in {0}', ['${left.inHours}h ${left.inMinutes % 60}m']);
  return trf('Starts in {0}', ['${left.inMinutes.clamp(1, 59)}m']);
}

/// A Google Calendar link that adds the booking (opens the calendar app on a phone).
Uri calendarLink({required String title, required DateTime start, DateTime? end, String? where, String? details}) {
  String utc(DateTime d) {
    final u = d.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}00Z';
  }

  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': title,
    'dates': '${utc(start)}/${utc(end ?? start.add(const Duration(hours: 1)))}',
    if ((where ?? '').trim().isNotEmpty) 'location': where!.trim(),
    if ((details ?? '').trim().isNotEmpty) 'details': details!.trim(),
  });
}

Future<void> openCalendar(BuildContext context, Uri link) async {
  if (!await launchUrl(link, mode: LaunchMode.externalApplication) && context.mounted) {
    context.toastError(tr('Could not open the calendar.'));
  }
}

class TicketFact {
  const TicketFact(this.label, this.value);
  final String label;
  final String value;
}

class KoTicket extends StatelessWidget {
  const KoTicket({
    super.key,
    required this.name,
    this.photo,
    this.kind,
    this.area,
    this.badge,
    required this.facts,
    this.qrPayload,
    this.code,
    this.footer,
    this.noQr,
    this.dimmed = false,
  });

  final String name;
  final String? photo;
  final String? kind;
  final String? area;

  /// The amber pill on the photo: a countdown, or "Cancelled".
  final String? badge;

  /// Up to three columns under the photo: day, time, space.
  final List<TicketFact> facts;
  final String? qrPayload;

  /// The 8 letters typed at the desk when the camera cannot scan.
  final String? code;
  final String? footer;

  /// Said in place of the QR when there is nothing to scan.
  final String? noQr;

  /// A cancelled or finished ticket: greyed QR, no shine.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final url = (photo ?? '').trim();
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.16), blurRadius: 34, offset: const Offset(0, 14))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: SizedBox(
              height: 124,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: AppColors.primary),
                  if (url.isNotEmpty)
                    Opacity(
                      opacity: 0.45,
                      child: Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x3316284C), Color(0xF216284C)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 18,
                    right: 18,
                    bottom: 14,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if ((kind ?? '').isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(5)),
                            child: Text(kind!.toUpperCase(),
                                style: const TextStyle(color: AppColors.primary, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                          ),
                        const SizedBox(height: 6),
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, height: 1.15)),
                        if ((area ?? '').isNotEmpty)
                          Text(area!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 12.5)),
                      ],
                    ),
                  ),
                  if ((badge ?? '').isNotEmpty)
                    Positioned(
                      right: 14,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: dimmed ? Colors.white : AppColors.amber, borderRadius: BorderRadius.circular(99)),
                        child: Text(badge!, style: const TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
              child: Row(
                children: [
                  for (final (i, f) in facts.indexed)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: i == 0
                            ? CrossAxisAlignment.start
                            : (i == facts.length - 1 ? CrossAxisAlignment.end : CrossAxisAlignment.center),
                        children: [
                          Text(f.label.toUpperCase(),
                              style: const TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(f.value, style: const TextStyle(color: AppColors.primary, fontSize: 21, fontWeight: FontWeight.w800, height: 1.2)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const _TearLine(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: qrPayload != null && code != null
                ? Column(
                    children: [
                      Semantics(
                        label: tr('Check-in QR code'),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.playerBorder)),
                          child: Opacity(
                            opacity: dimmed ? 0.25 : 1,
                            child: QrImageView(
                              data: qrPayload!,
                              size: 168,
                              padding: EdgeInsets.zero,
                              eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppColors.primary),
                              dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppColors.primary),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(code!.length == 8 ? '${code!.substring(0, 4)} ${code!.substring(4)}' : code!,
                          style: AppFonts.score(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.primary).copyWith(letterSpacing: 3)),
                      if ((footer ?? '').isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(footer!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
                      ],
                    ],
                  )
                : Column(
                    children: [
                      if ((noQr ?? '').isNotEmpty)
                        Text(noQr!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.primary, fontSize: 14, fontWeight: FontWeight.w700)),
                      if ((footer ?? '').isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(footer!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// The dashed line with a half-circle bitten out at each edge.
class _TearLine extends StatelessWidget {
  const _TearLine();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(left: 14, right: 14, child: CustomPaint(painter: _Dashes())),
          const Positioned(left: -11, top: 0, child: _Bite()),
          const Positioned(right: -11, top: 0, child: _Bite()),
        ],
      ),
    );
  }
}

class _Bite extends StatelessWidget {
  const _Bite();

  @override
  Widget build(BuildContext context) =>
      Container(width: 22, height: 22, decoration: const BoxDecoration(color: AppColors.playerSurface, shape: BoxShape.circle));
}

class _Dashes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.playerBorder
      ..strokeWidth = 2;
    final y = size.height / 2;
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, y), Offset((x + 5).clamp(0, size.width), y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The row under a ticket: Calendar, Directions, Invite, Share as cream tiles.
class TicketActions extends StatelessWidget {
  const TicketActions({super.key, required this.actions});
  final List<(IconData, String, VoidCallback)> actions;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        for (final (icon, label, onTap) in actions)
          Semantics(
            button: true,
            label: label,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 76,
                child: Column(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: AppColors.creamDeep, borderRadius: BorderRadius.circular(15)),
                      child: Icon(icon, size: 21, color: AppColors.primary),
                    ),
                    const SizedBox(height: 5),
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Booked! See you tomorrow, Ravi" with a green tick: the line above a fresh ticket.
class TicketHello extends StatelessWidget {
  const TicketHello({super.key, required this.text, this.cancelled = false});
  final String text;
  final bool cancelled;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(color: cancelled ? AppColors.error : AppColors.secondary, shape: BoxShape.circle),
          child: Icon(cancelled ? Icons.close_rounded : Icons.check_rounded, size: 16, color: Colors.white),
        ),
        const SizedBox(width: 8),
        Flexible(child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary))),
      ],
    );
  }
}

/// "See you today", "See you tomorrow", "See you on 30 Dec": the hello line's tail.
String seeYouWhen(DateTime start, DateTime now) {
  final day = DateTime(start.year, start.month, start.day);
  final today = DateTime(now.year, now.month, now.day);
  final gap = day.difference(today).inDays;
  if (gap == 0) return tr('See you today');
  if (gap == 1) return tr('See you tomorrow');
  return trf('See you on {0}', [ticketDate(start)]);
}

/// The pill on a ticket's photo: "Cancelled", "Starts in 2h 10m", "On now", or none once over.
String? ticketBadge(String? status, DateTime? start, DateTime? end, DateTime now) {
  if (status == 'cancelled') return tr('Cancelled');
  if (start == null) return null;
  if (now.isBefore(start)) return ticketCountdown(start, now);
  if (end != null && now.isBefore(end)) return tr('On now');
  return null;
}

/// A ticket that can still be used: not cancelled and not over.
bool ticketLive(String? status, DateTime? end, DateTime now) => status != 'cancelled' && (end == null || now.isBefore(end));

/// The QR and 8 letters of a booking, or nulls when there is none (older server, not confirmed).
Future<(String?, String?)> loadPass(int bookingId) async {
  if (bookingId <= 0) return (null, null);
  try {
    final res = await Api().get('/bookings/$bookingId/check-in-code');
    final payload = '${res.data['payload'] ?? ''}';
    final code = '${res.data['code'] ?? ''}';
    return payload.isNotEmpty && code.length == 8 ? (payload, code) : (null, null);
  } catch (_) {
    return (null, null);
  }
}

Future<void> callPlace(BuildContext context, String? phone) async {
  final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  final ok = digits.length >= 10 && await launchUrl(Uri(scheme: 'tel', path: digits));
  if (!ok && context.mounted) context.toastError(tr('Could not start the call.'));
}

Future<void> openDirections(BuildContext context, {Object? lat, Object? lng, String? query}) async {
  final la = double.tryParse('${lat ?? ''}'), ln = double.tryParse('${lng ?? ''}');
  final uri = la != null && ln != null && (la != 0 || ln != 0)
      ? Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '$la,$ln'})
      : Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': (query ?? '').trim()});
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && context.mounted) {
    context.toastError(tr('Could not open maps.'));
  }
}

/// "2026-12-29 18:00:00" as a local time, or null.
DateTime? ticketTime(Object? sql) {
  final s = '${sql ?? ''}'.trim();
  return s.isEmpty ? null : DateTime.tryParse(s.replaceFirst(' ', 'T'));
}
