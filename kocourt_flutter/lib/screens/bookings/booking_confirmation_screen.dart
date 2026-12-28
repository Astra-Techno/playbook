import 'dart:async';
import '../../core/lang.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'booking_ticket.dart';
import '../feed/create_post_screen.dart';

/// Booking pass: kick-off countdown, jersey-striped ticket, desk check-in code and squad.
class BookingConfirmationScreen extends StatefulWidget {
  final int bookingId;
  final Map<String, dynamic>? booking;
  /// How many ways the player said they'd split the cost before paying.
  final int? plannedSplit;
  const BookingConfirmationScreen({super.key, this.bookingId = 0, this.booking, this.plannedSplit});

  @override
  State<BookingConfirmationScreen> createState() => _BookingConfirmationScreenState();
}

class _BookingConfirmationScreenState extends State<BookingConfirmationScreen> {
  Map<String, dynamic>? _booking;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _squad = [];
  // Open spots posted to Matches from this pass (GET /booking-players → open_match).
  Map<String, dynamic>? _openMatch;
  // Booker's UPI ID for "pay me" links. Kept on this device only, never sent to KoCourt.
  String? _upiId;
  String? _passPayload;
  String? _passCode;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.booking != null) {
      _booking = widget.booking;
      _loading = false;
      _loadSquad();
    } else {
      _fetchBooking();
    }
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) setState(() => _upiId = prefs.getString('upi_id'));
    });
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  int get _id => int.tryParse('${_booking?['id'] ?? widget.bookingId}') ?? 0;

  Future<void> _fetchBooking() async {
    try {
      final res = await Api().get('/bookings/${widget.bookingId}');
      final raw = res.data['booking'] ?? res.data;
      if (raw is! Map) throw FormatException(tr('Booking was not returned.'));
      _booking = Map<String, dynamic>.from(raw);
      _loadSquad();
    } catch (caught) {
      _error = caught is FormatException
          ? caught.message
          : Api.failureMessage(caught, fallback: tr('Could not load this booking.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadPass() async {
    if (_id <= 0 || '${_booking?['status'] ?? 'confirmed'}' != 'confirmed') return;
    try {
      final res = await Api().get('/bookings/$_id/check-in-code');
      final payload = '${res.data['payload'] ?? ''}';
      final code = '${res.data['code'] ?? ''}';
      if (mounted && payload.isNotEmpty && code.length == 8) {
        setState(() {
          _passPayload = payload;
          _passCode = code;
        });
      }
    } catch (_) {
      // Older servers have no QR; the booking number still works at the desk.
    }
  }

  Future<void> _loadSquad() async {
    _loadPass();
    if (_id <= 0) return;
    try {
      final res = await Api().get('/booking-players', params: {'booking_id': _id});
      final rows = List<Map<String, dynamic>>.from(
        (res.data['players'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      final open = res.data['open_match'];
      if (mounted) {
        setState(() {
          _squad = rows;
          _openMatch = open is Map ? Map<String, dynamic>.from(open) : null;
        });
      }
    } catch (_) {
      // Squad is a bonus; the pass still works without it.
    }
  }

  bool get _isBooker {
    final me = context.read<AuthProvider>().userId;
    return me != null && '${_booking?['user_id']}' == '$me';
  }

  Future<void> _shareGame(BookingTicket ticket) async {
    final courtId = _booking?['court_id'];
    await SharePlus.instance.share(ShareParams(
      text: 'I booked ${ticket.venue} for ${ticket.date}, ${ticket.time}. Join my game on KoCourt!'
          '${courtId != null ? '\nhttps://www.kocourt.com/courts/$courtId' : ''}',
    ));
  }

  int get _players => _squad.length + 1;
  int get _openSpots => int.tryParse('${_openMatch?['spots_left'] ?? 0}') ?? 0;

  /// Ways the cost is split: who is in plus open spots, or the split the
  /// player chose while booking if that is more.
  int get _splitWays => squadSplitWays(_players + _openSpots, widget.plannedSplit);

  Future<void> _inviteOnWhatsApp(BookingTicket ticket) async {
    final text = squadInviteText(
      ticket,
      players: _players,
      perHead: perHeadRupees(_booking?['total_price'], _splitWays),
      courtId: _booking?['court_id'],
      open: _openSpots,
      payLink: _isBooker
          ? upiPayLink(_upiId, payee: context.read<AuthProvider>().userName, amount: perHeadRupees(_booking?['total_price'], _splitWays))
          : null,
    );
    final wa = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
    if (!await launchUrl(wa, mode: LaunchMode.externalApplication)) {
      await SharePlus.instance.share(ShareParams(text: text));
    }
  }

  Future<void> _setUpi() async {
    final ctrl = TextEditingController(text: _upiId ?? '');
    String? problem;
    final saved = await showAppSheet<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) => FormSheet(
          title: tr('Your UPI ID'),
          submitLabel: tr('Save'),
          onSubmit: () {
                if (!isUpiId(ctrl.text)) {
                  setDialog(() => problem = tr('Enter a UPI ID like name@bank'));
                  return;
                }
                Navigator.pop(dialog, ctrl.text.trim());
              },
          children: [
              Text(tr('Added as a "pay me" link when you invite your squad. Saved on this phone only.'),
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: tr('UPI ID'), hintText: tr('e.g. name@okaxis'), errorText: problem),
              ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('upi_id', saved);
    if (mounted) setState(() => _upiId = saved);
  }

  Future<void> _markPaid(Map<String, dynamic> player, bool paid) async {
    try {
      await Api().put('/booking-players/paid', data: {'booking_id': _id, 'user_id': player['id'], 'paid': paid});
      _loadSquad();
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: tr('Could not update.')));
    }
  }

  Future<void> _remind(Map<String, dynamic> player) async {
    try {
      final res = await Api().post('/booking-players/remind', data: {'booking_id': _id, 'user_id': player['id']});
      if (mounted) context.toastInfo('${res.data['message'] ?? 'Reminder sent'}');
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: tr('Could not send a reminder.')));
    }
  }

  /// Track who owes: the booker paid in full; squad mates pay them back directly.
  Widget _dues(String booker, int? perHead) {
    if (perHead == null || _squad.isEmpty) return const SizedBox.shrink();
    if (!_isBooker) {
      final me = context.read<AuthProvider>().userId;
      final mine = _squad.where((p) => '${p['id']}' == '$me').firstOrNull;
      if (mine == null) return const SizedBox.shrink();
      final paid = mine['paid'] == true;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(paid ? trf('You paid {0} back ✓', [booker]) : trf('You owe {0} \u20B9{1}. Pay them directly.', [booker.split(' ').first, perHead]),
            style: TextStyle(fontWeight: FontWeight.w700, color: paid ? AppColors.secondary : AppColors.playerInk)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in _squad)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(child: Text('${p['name'] ?? 'Player'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                  if (p['paid'] == true) ...[
                    Text(tr('Paid ✓'), style: TextStyle(color: AppColors.secondary, fontWeight: FontWeight.w800)),
                    TextButton(onPressed: () => _markPaid(p, false), child: Text(tr('Undo'))),
                  ] else ...[
                    Text(trf('Owes \u20B9{0}', [perHead]), style: AppFonts.score(fontSize: 15, color: AppColors.playerInk)),
                    TextButton(onPressed: () => _markPaid(p, true), child: Text(tr('Mark paid'))),
                    TextButton(onPressed: () => _remind(p), child: Text(tr('Remind'))),
                  ],
                ],
              ),
            ),
          TextButton.icon(
            onPressed: _setUpi,
            icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
            label: Text(_upiId == null ? tr('Add your UPI ID for pay-me links') : 'UPI: $_upiId (change)'),
          ),
        ],
      ),
    );
  }

  /// "Need players": posts the open spots to Matches; joiners land in this squad.
  Future<void> _postOpenSpots() async {
    var spots = _openSpots > 0 ? _openSpots : 1;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Need players?'), style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(tr('Posts this game to Matches. Whoever joins is added to your squad.'), style: TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(tooltip: tr('One fewer'), onPressed: spots > 1 ? () => setSheet(() => spots--) : null, icon: const Icon(Icons.remove_circle_outline)),
                  SizedBox(width: 72, child: Text('$spots', textAlign: TextAlign.center, style: AppFonts.score(fontSize: 34))),
                  IconButton(tooltip: tr('One more'), onPressed: spots < 20 ? () => setSheet(() => spots++) : null, icon: const Icon(Icons.add_circle_outline)),
                ],
              ),
              Text(spots == 1 ? tr('player needed') : tr('players needed'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 16),
              SizedBox(height: 52, child: ElevatedButton(onPressed: () => Navigator.pop(sheet, true), child: Text(trf('Post "Need {0}"', [spots])))),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Api().post('/match-requests', data: {'booking_id': _id, 'players_needed': spots});
      if (!mounted) return;
      context.toastSuccess(tr('Posted to Matches'));
      _loadSquad();
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: tr('Could not post this game.')));
    }
  }

  Future<void> _directions(BookingTicket ticket) async {
    final query = [ticket.venue, ticket.place].where((s) => s.isNotEmpty).join(', ');
    final uri = Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': query});
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
      context.toastError(tr('Could not open maps.'));
    }
  }

  Future<void> _addPlayer() async {
    final phone = TextEditingController();
    String? problem;
    var busy = false;
    await showAppSheet<void>(
      context: context,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          Future<void> submit() async {
            if (!isTenDigitMobile(phone.text)) {
              setSheet(() => problem = tr('Enter a 10-digit mobile number.'));
              return;
            }
            setSheet(() {
              busy = true;
              problem = null;
            });
            try {
              final found = await Api().get('/users/search', params: {'phone': normalizeIndianMobile(phone.text)});
              final user = found.data['user'];
              if (user is! Map) {
                setSheet(() => problem = tr('No KoCourt account for this number yet. Share the game link instead.'));
                return;
              }
              final added = await Api().post('/booking-players', data: {'booking_id': _id, 'user_ids': [user['id']]});
              if (!sheet.mounted) return;
              Navigator.pop(sheet);
              if (!mounted) return;
              final count = int.tryParse('${added.data['added'] ?? 0}') ?? 0;
              count > 0 ? context.toastSuccess(trf('{0} added to your squad', [user['name'] ?? 'Player'])) : context.toastInfo(tr('Already in your squad'));
              _loadSquad();
            } catch (caught) {
              setSheet(() => problem = Api.failureMessage(caught, fallback: tr('Could not add this player.')));
            } finally {
              if (sheet.mounted) setSheet(() => busy = false);
            }
          }

          return FormSheet(
            title: tr('Add to your squad'),
            subtitle: tr('They get a notification with the game time.'),
            submitLabel: busy ? tr('Adding…') : tr('Add player'),
            onSubmit: busy ? null : submit,
            children: [
              PhoneField(
                controller: phone,
                label: tr('Their KoCourt mobile number'),
                autofocus: true,
                errorText: problem,
                onSubmitted: (_) => busy ? null : submit(),
              ),
            ],
          );
        },
      ),
    );
    phone.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: AppLoader.page());
    }

    if (_booking == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error ?? tr('Booking not found.'), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                TextButton(onPressed: () => context.go('/bookings'), child: Text(tr('My bookings'))),
              ],
            ),
          ),
        ),
      );
    }

    final booking = _booking!;
    final ticket = ticketFromBooking(booking);
    final brand = context.brand.primary;
    // v5: the pass wears the venue's sport colour.
    final tint = sportTint(booking['court_type']);
    final first = context.read<AuthProvider>().userName.split(' ').first;
    final cancelled = ticket.status == 'cancelled';
    final countdown = cancelled
        ? tr('Cancelled')
        : passCountdown(
            DateTime.tryParse('${booking['start_time'] ?? ''}'),
            DateTime.tryParse('${booking['end_time'] ?? ''}'),
            DateTime.now(),
          );
    final times = ticket.time.split(' – ');

    return Scaffold(
      backgroundColor: tint.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(tooltip: tr('Close'), icon: const Icon(Icons.close_rounded), onPressed: () => context.go('/')),
        actions: [
          IconButton(tooltip: tr('Share game'), icon: const Icon(Icons.ios_share_rounded), onPressed: () => _shareGame(ticket)),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tint.bg, AppColors.playerSurface],
            stops: const [0, 0.3],
          ),
        ),
        child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            // Pops in like a whistle blast.
            Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 700),
                curve: Curves.elasticOut,
                builder: (_, v, child) => Transform.scale(scale: v, child: child),
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: tint.fg.withValues(alpha: 0.2), blurRadius: 20, offset: const Offset(0, 8))],
                  ),
                  child: Icon(cancelled ? Icons.close_rounded : Icons.check_rounded,
                      size: 32, color: cancelled ? AppColors.error : AppColors.secondary),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              cancelled ? tr('Booking cancelled') : (first.isEmpty ? "You're in" : "You're in, $first"),
              textAlign: TextAlign.center,
              style: AppFonts.display(fontSize: 26, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              bookingPaymentLine(booking),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w500),
            ),
            if (countdown.isNotEmpty) ...[
              const SizedBox(height: 12),
              Center(
                child: _Slanted(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.timer_outlined, size: 16, color: Colors.white),
                        const SizedBox(width: 6),
                        Text(countdown, style: AppFonts.score(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            _pass(ticket, booking, tint.fg, times),
            const SizedBox(height: 16),
            _squadCard(ticket, brand),
            // Opt-in recap once the game is over: opens the post editor prefilled.
            if (!cancelled && countdown == 'Finished') ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final start = DateTime.tryParse('${booking['start_time'] ?? ''}');
                  final end = DateTime.tryParse('${booking['end_time'] ?? ''}');
                  final posted = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CreatePostScreen(
                        initialText: recapText(ticket, players: _players, minutes: start != null && end != null ? end.difference(start).inMinutes : null),
                        courtId: booking['court_id'],
                        bookingId: booking['id'],
                      ),
                    ),
                  );
                  if (!context.mounted || posted == null || posted == false) return;
                  context.toastSuccess(tr('Recap posted to the feed'));
                },
                icon: const Icon(Icons.campaign_outlined, size: 18),
                label: Text(tr('Share a game recap')),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _directions(ticket),
                    icon: const Icon(Icons.directions_rounded),
                    label: Text(tr('Directions')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(onPressed: () => context.go('/'), child: Text(tr('Done'))),
                ),
              ],
            ),
            TextButton(
              onPressed: () => context.go('/bookings'),
              child: Text(tr('View my bookings'), style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
      ),
    );
  }

  /// Same rule as [bookingPaymentLine]: only paid (or demo) bookings say "Paid".
  static String _amountLabel(Map<String, dynamic> booking) {
    if (paysAtVenue(booking)) return tr('To pay');
    final status = '${booking['payment_status'] ?? 'paid'}';
    return status == 'paid' || status == 'demo' ? tr('Paid') : tr('Amount');
  }

  Widget _pass(BookingTicket ticket, Map<String, dynamic> booking, Color brand, List<String> times) {
    final facts = <(String, String)>[
      (tr('Date'), ticket.date),
      (tr('Starts'), times.first),
      (tr('Ends'), times.length > 1 ? times.last : '—'),
      (_amountLabel(booking), ticket.amount.isEmpty ? '—' : ticket.amount),
      (tr('Booking'), ticket.id > 0 ? '#${ticket.id}' : '—'),
      (tr('Status'), ticket.status[0].toUpperCase() + ticket.status.substring(1)),
    ];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.playerBorder),
        boxShadow: [BoxShadow(color: brand.withValues(alpha: 0.2), blurRadius: 40, offset: const Offset(0, 16))],
      ),
      child: Column(
        children: [
          // Jersey-sash header
          Container(
            color: brand,
            child: CustomPaint(
              painter: const _SashPainter(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Venue'), style: TextStyle(color: Color(0xFFF3E7CF), fontSize: 12, fontWeight: FontWeight.w600)),
                          Text(ticket.venue,
                              style: AppFonts.display(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                          if (ticket.place.isNotEmpty)
                            Text(ticket.place, style: const TextStyle(color: Color(0xFFF3E7CF), fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    if (ticket.space.isNotEmpty)
                      _Slanted(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                          child: Text(ticket.space.toUpperCase(),
                              style: AppFonts.display(color: brand, fontSize: 15, fontWeight: FontWeight.w900)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 2.1,
              children: [
                for (final (label, value) in facts)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(value, style: AppFonts.display(fontSize: 15, fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
              ],
            ),
          ),
          const _TearLine(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
            child: _checkIn(ticket, brand),
          ),
        ],
      ),
    );
  }

  /// QR the desk scans; falls back to the booking number when no code is available.
  Widget _checkIn(BookingTicket ticket, Color brand) {
    final payload = _passPayload;
    final code = _passCode;
    if (payload == null || code == null) {
      return Row(
        children: [
          _Slanted(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: brand.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: Text(ticket.id > 0 ? '#${ticket.id}' : '—',
                  style: AppFonts.score(fontSize: 24, fontWeight: FontWeight.w900, color: brand, letterSpacing: 1)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              tr('Show this booking number at the desk to check in.'),
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.35),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Semantics(
          label: tr('Check-in QR code'),
          image: true,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.playerBorder),
            ),
            child: QrImageView(
              data: payload,
              size: 124,
              padding: EdgeInsets.zero,
              eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: brand),
              dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppColors.playerInk),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Check-in code'), style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                '${code.substring(0, 4)} ${code.substring(4)}',
                style: AppFonts.display(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1.5),
              ),
              const SizedBox(height: 6),
              Text(
                trf('Booking #{0} · show the QR at the desk. Check-in opens 30 min before it starts.', [ticket.id]),
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Matchday squad card: jerseys (open spots dashed), share per head, one invite action.
  Widget _squadCard(BookingTicket ticket, Color brand) {
    final live = ticket.status != 'cancelled';
    final canAdd = _isBooker && live;
    final me = context.read<AuthProvider>().userName;
    final booker = _isBooker ? (me.isEmpty ? tr('You') : me) : '${_booking?['user_name'] ?? 'Booker'}';
    final perHead = perHeadRupees(_booking?['total_price'], _splitWays);
    final planned = _splitWays > _players + _openSpots;
    final note = [
      if (perHead != null) '\u20B9$perHead each',
      if (_openSpots > 0) trf('{0} spot{1} open', [_openSpots, _openSpots == 1 ? '' : 's']),
    ].join(' · ');
    return KoCard(
      sport: _booking?['court_type'],
      kicker: tr('Players'),
      title: planned
          ? '$_players of $_splitWays players'
          : '$_players player${_players == 1 ? '' : 's'}${_openSpots > 0 ? ' · need $_openSpots' : ''}',
      meta: planned
          ? trf('Splitting {0} ways. Add the others so they see their share.', [_splitWays])
          : (_isBooker ? tr('You booked this game') : trf('Booked by {0}', [booker])),
      badge: perHead == null ? null : '\u20B9$perHead',
      middle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JerseyRow(
            names: [booker, for (final p in _squad) '${p['name'] ?? 'Player'}'],
            open: _openSpots,
            tone: sportTint(_booking?['court_type']).fg,
            note: note.isEmpty ? null : note,
            max: 7,
          ),
          // Dues split among who is actually in (matches the server's reminder amount).
          _dues(booker, perHeadRupees(_booking?['total_price'], _players)),
          if (canAdd) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(onPressed: _addPlayer, icon: const Icon(Icons.person_add_alt_1_rounded, size: 18), label: Text(tr('Add player'))),
                TextButton.icon(
                  onPressed: _postOpenSpots,
                  icon: const Icon(Icons.campaign_outlined, size: 18),
                  label: Text(_openMatch == null ? tr('Need players') : tr('Change open spots')),
                ),
              ],
            ),
          ],
        ],
      ),
      actionLabel: live ? tr('Invite on WhatsApp') : null,
      onAction: () => _inviteOnWhatsApp(ticket),
    );
  }
}

class _Slanted extends StatelessWidget {
  const _Slanted({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Transform(transform: Matrix4.skewX(-0.17), alignment: Alignment.center, child: child);
}

class _SashPainter extends CustomPainter {
  const _SashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.14);
    Path band(double right, double width) => Path()
      ..moveTo(size.width - right - width + 20, 0)
      ..lineTo(size.width - right + 20, 0)
      ..lineTo(size.width - right - 20, size.height)
      ..lineTo(size.width - right - width - 20, size.height)
      ..close();
    canvas.drawPath(band(90, 40), paint);
    canvas.drawPath(band(140, 10), paint);
  }

  @override
  bool shouldRepaint(_SashPainter oldDelegate) => false;
}

/// Dashed perforation with notches, like a ticket stub.
class _TearLine extends StatelessWidget {
  const _TearLine();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 24,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _DashPainter()),
          ),
          const Positioned(left: -12, top: 0, child: _Notch()),
          const Positioned(right: -12, top: 0, child: _Notch()),
        ],
      ),
    );
  }
}

class _Notch extends StatelessWidget {
  const _Notch();

  @override
  Widget build(BuildContext context) => Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: AppColors.playerSurface,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.playerBorder),
        ),
      );
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.playerBorder
      ..strokeWidth = 2;
    for (double x = 20; x < size.width - 20; x += 10) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(x + 5, size.height / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}
