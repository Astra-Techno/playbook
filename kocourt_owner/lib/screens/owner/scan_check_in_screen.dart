import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'owner_copy.dart';

/// Same format the server prints on the player's pass (BookingCheckIn::payload).
const checkInPrefix = 'KOCOURT-CHECKIN';
/// Membership door pass (MemberCheckIn::payload on the server).
const memberPassPrefix = 'KOCOURT-MEMBER';

/// Membership passes go to the members endpoint; everything else is a booking pass.
String checkInEndpoint(String payload) =>
    payload.trim().startsWith('$memberPassPrefix:') ? '/subscriptions/check-in-scan' : '/bookings/check-in-scan';

/// "Gold monthly · 18 days left · 12 visits this month" for a scanned member.
String memberScanLine(Map<String, dynamic> member) {
  final days = int.tryParse('${member['days_left'] ?? ''}');
  final visits = int.tryParse('${member['visits_this_month'] ?? ''}');
  return [
    '${member['plan'] ?? ''}',
    if (days != null && days > 0) '$days ${days == 1 ? 'day' : 'days'} left',
    if (visits != null) '$visits ${visits == 1 ? 'visit' : 'visits'} this month',
  ].where((s) => s.isNotEmpty).join(' · ');
}

final _codePattern = RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$');

/// Pass payload from a typed booking number and 8-character code, or null if either is wrong.
String? manualCheckInPayload(String bookingNumber, String code) {
  final id = int.tryParse(bookingNumber.replaceAll('#', '').trim());
  final clean = code.replaceAll(RegExp(r'\s'), '').toUpperCase();
  if (id == null || id <= 0 || !_codePattern.hasMatch(clean)) return null;
  return '$checkInPrefix:$id:$clean';
}

/// "2 – 3 PM" from two "YYYY-MM-DD HH:MM:SS" values.
String checkInTimeRange(Object? start, Object? end) {
  String clock(Object? raw, {bool suffix = true}) {
    final at = DateTime.tryParse('${raw ?? ''}');
    if (at == null) return '';
    final h12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final mins = at.minute == 0 ? '' : ':${at.minute.toString().padLeft(2, '0')}';
    return '$h12$mins${suffix ? (at.hour < 12 ? ' AM' : ' PM') : ''}';
  }

  final a = clock(start);
  final b = clock(end);
  if (a.isEmpty || b.isEmpty) return a;
  return a.substring(a.length - 2) == b.substring(b.length - 2) ? '${clock(start, suffix: false)} – $b' : '$a – $b';
}

class _ScanResult {
  const _ScanResult({required this.ok, required this.message, this.booking, this.member, this.already = false, this.today});
  final bool ok;
  final String message;
  final Map<String, dynamic>? booking;
  final Map<String, dynamic>? member;
  final bool already;

  /// {here, total}: how many of today's bookings have arrived.
  final Map<String, dynamic>? today;
}

/// How a scan reads at a glance: green in, amber already in, red not in.
enum ScanTone { inNow, already, refused }

ScanTone scanTone({required bool ok, required bool already, required String message}) {
  if (already || message.toLowerCase().contains('already')) return ScanTone.already;
  return ok ? ScanTone.inNow : ScanTone.refused;
}

Map<String, dynamic>? _mapOf(Object? body, String key) =>
    body is Map && body[key] is Map ? Map<String, dynamic>.from(body[key] as Map) : null;

/// Front-desk QR scanner: point at a player's pass to check them in.
class ScanCheckInScreen extends StatefulWidget {
  const ScanCheckInScreen({super.key});

  @override
  State<ScanCheckInScreen> createState() => _ScanCheckInScreenState();
}

class _ScanCheckInScreenState extends State<ScanCheckInScreen> {
  final _camera = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _busy = false;
  _ScanResult? _result;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    final raw = capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
    if (raw == null || _busy || _result != null) return;
    _submit(raw);
  }

  Future<void> _submit(String payload) async {
    setState(() => _busy = true);
    await _camera.stop();
    _ScanResult result;
    try {
      final res = await Api().post(checkInEndpoint(payload), data: {'payload': payload});
      final data = res.data is Map ? Map<String, dynamic>.from(res.data) : <String, dynamic>{};
      result = _ScanResult(
        ok: true,
        message: '${data['message'] ?? 'Checked in.'}',
        booking: _mapOf(data, 'booking'),
        member: _mapOf(data, 'member'),
        already: data['already'] == true,
        today: _mapOf(data, 'today'),
      );
      HapticFeedback.heavyImpact();
    } catch (caught) {
      final body = caught is DioException ? caught.response?.data : null;
      result = _ScanResult(
        ok: false,
        message: Api.failureMessage(caught, fallback: 'Could not check this pass.'),
        booking: _mapOf(body, 'booking'),
        member: _mapOf(body, 'member'),
      );
      HapticFeedback.vibrate();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  Future<void> _scanNext() async {
    setState(() => _result = null);
    await _camera.start();
  }

  Future<void> _enterCode() async {
    final number = TextEditingController();
    final code = TextEditingController();
    final payload = await showAppSheet<String>(
      context: context,
      builder: (dialog) {
        String? problem;
        return StatefulBuilder(
          builder: (dialog, setDialog) => FormSheet(
          title: ot('Enter pass code'),
          submitLabel: 'Check in',
          onSubmit: () {
                  final built = manualCheckInPayload(number.text, code.text);
                  if (built == null) {
                    setDialog(() => problem = 'Check the booking number and the 8-letter code.');
                    return;
                  }
                  Navigator.pop(dialog, built);
                },
          children: [
                TextField(
                  controller: number,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: ot('Booking number'), prefixText: '#'),
                ),
                TextField(
                  controller: code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(labelText: ot('Check-in code (8 letters)'), errorText: problem),
                ),
          ],
        ),
        );
      },
    );
    number.dispose();
    code.dispose();
    if (payload != null && mounted) _submit(payload);
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _camera,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Allow camera access in Settings to scan passes. You can still enter the code by hand.'
                      : 'The camera could not start. You can still enter the code by hand.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
            ),
          ),
          IgnorePointer(child: CustomPaint(painter: _FramePainter(brand))),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  _RoundButton(icon: Icons.close_rounded, label: ot('Close'), onTap: () => Navigator.of(context).maybePop()),
                  const Spacer(),
                  _RoundButton(icon: Icons.flashlight_on_rounded, label: ot('Torch'), onTap: () => _camera.toggleTorch()),
                ],
              ),
            ),
          ),
          Align(
            alignment: const Alignment(0, -0.62),
            child: Transform(
              transform: Matrix4.skewX(-0.17),
              alignment: Alignment.center,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(8)),
                child: Text(ot('SCAN PASS'), style: AppFonts.display(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1)),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 320),
                  switchInCurve: Curves.easeOutBack,
                  transitionBuilder: (child, animation) => SlideTransition(
                    position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: _result != null
                      ? const SizedBox.shrink(key: ValueKey('result'))
                      : _busy
                          ? const Padding(
                              key: ValueKey('busy'),
                              padding: EdgeInsets.all(24),
                              child: AppSpinner(color: Colors.white),
                            )
                          : Column(
                              key: const ValueKey('hint'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  "Point at the QR on a booking or membership pass.",
                                  style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _enterCode,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(color: Colors.white54),
                                  ),
                                  icon: const Icon(Icons.keyboard_rounded),
                                  label: Text(ot('Enter code instead')),
                                ),
                              ],
                            ),
                ),
              ),
            ),
          ),
          if (_result != null) Positioned.fill(child: _ResultPage(key: ValueKey(_result), result: _result!, onNext: _scanNext)),
        ],
      ),
    );
  }
}

/// The whole screen after a scan: the colour says in, already in or not in from across the desk.
class _ResultPage extends StatelessWidget {
  const _ResultPage({super.key, required this.result, required this.onNext});
  final _ScanResult result;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final booking = result.booking;
    final member = result.member;
    final tone = scanTone(ok: result.ok, already: result.already, message: result.message);
    final (bg, icon, title) = switch (tone) {
      ScanTone.inNow => (AppColors.secondary, Icons.check_rounded, member != null ? ot('Member checked in') : ot('Checked in')),
      ScanTone.already => (const Color(0xFFB45309), Icons.history_rounded, ot('Already checked in')),
      ScanTone.refused => (AppColors.error, Icons.close_rounded, ot('Not checked in')),
    };
    final name = '${booking?['player'] ?? member?['member'] ?? ''}'.trim();
    final phone = '${booking?['phone'] ?? ''}'.trim();
    final collect = num.tryParse('${booking?['to_collect'] ?? 0}') ?? 0;
    final amount = num.tryParse('${booking?['amount'] ?? 0}') ?? 0;
    final today = result.today;
    final here = int.tryParse('${today?['here'] ?? ''}');
    final total = int.tryParse('${today?['total'] ?? ''}');
    Widget row(String k, String v, {Color? colour}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Expanded(child: Text(k, style: const TextStyle(color: AppColors.textSecondary, fontSize: 14))),
              Flexible(
                child: Text(v,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: colour ?? AppColors.ownerInk)),
              ),
            ],
          ),
        );
    return ColoredBox(
      color: AppColors.cream,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: bg,
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 8, 20, 26),
            child: Column(
              children: [
                Row(
                  children: [
                    _RoundButton(icon: Icons.close_rounded, label: ot('Close'), onTap: () => Navigator.of(context).maybePop()),
                    Expanded(child: Text(ot('Check-in'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                    const SizedBox(width: 48),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: 84,
                  height: 84,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: Icon(icon, size: 48, color: bg),
                ),
                const SizedBox(height: 12),
                Text(title, textAlign: TextAlign.center, style: AppFonts.display(fontSize: 28, color: Colors.white, fontWeight: FontWeight.w800)),
                if (tone != ScanTone.inNow)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(result.message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 14)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                if (booking != null || member != null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 24,
                              backgroundColor: AppColors.primary,
                              child: Text(
                                name.isEmpty ? '?' : name.split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join(),
                                style: const TextStyle(color: AppColors.amber, fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name.isEmpty ? ot('Customer') : name, style: AppFonts.display(fontSize: 19, fontWeight: FontWeight.w800)),
                                  if (phone.isNotEmpty) Text(phone, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                                  if (member != null && memberScanLine(member).isNotEmpty)
                                    Text(memberScanLine(member), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                                ],
                              ),
                            ),
                            if (booking?['id'] != null) Text('#${booking!['id']}', style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w800)),
                          ],
                        ),
                        if (booking != null) ...[
                          const Divider(height: 24, color: AppColors.playerBorder),
                          if ('${booking['space'] ?? ''}'.isNotEmpty) row(ot('Space'), '${booking['space']}'),
                          if (booking['start_time'] != null) row(ot('Time'), checkInTimeRange(booking['start_time'], booking['end_time'])),
                          if (collect > 0)
                            row(ot('Payment'), otf('{0} to collect', [rupees(collect)]), colour: const Color(0xFFB45309))
                          else if (amount > 0)
                            row(ot('Payment'), otf('{0} paid', [rupees(amount)]), colour: AppColors.secondary),
                        ],
                      ],
                    ),
                  ),
                if (here != null && total != null && total > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(ot('Today'), style: const TextStyle(fontWeight: FontWeight.w800))),
                            Text(otf('{0} of {1} here', [here, total]), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (here / total).clamp(0, 1).toDouble(),
                            minHeight: 8,
                            backgroundColor: AppColors.creamDeep,
                            color: AppColors.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              child: SizedBox(
                height: 54,
                child: FilledButton.icon(
                  onPressed: onNext,
                  style: FilledButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: AppColors.primary, shape: const StadiumBorder()),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: Text(ot('Scan next'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black45,
      shape: const CircleBorder(),
      child: IconButton(tooltip: label, onPressed: onTap, icon: Icon(icon, color: Colors.white)),
    );
  }
}

/// Dimmed camera with a clear square and brand-coloured corner brackets.
class _FramePainter extends CustomPainter {
  const _FramePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width * 0.68;
    final window = Rect.fromCenter(center: size.center(const Offset(0, -30)), width: side, height: side);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(RRect.fromRectAndRadius(window, const Radius.circular(24))),
      ),
      Paint()..color = Colors.black54,
    );
    final corner = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    const arm = 34.0;
    for (final (x, y, dx, dy) in [
      (window.left, window.top, 1.0, 1.0),
      (window.right, window.top, -1.0, 1.0),
      (window.left, window.bottom, 1.0, -1.0),
      (window.right, window.bottom, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * arm)
          ..lineTo(x, y)
          ..lineTo(x + dx * arm, y),
        corner,
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter oldDelegate) => oldDelegate.color != color;
}
