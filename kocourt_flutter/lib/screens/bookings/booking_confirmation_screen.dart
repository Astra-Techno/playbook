import 'dart:async';
import '../../core/lang.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'booking_ticket.dart';
import 'ko_ticket.dart';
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
  // Booker's UPI ID for "pay me" links. Kept on this device only, never sent to Reservd.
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
      text: 'I booked ${ticket.venue} for ${ticket.date}, ${ticket.time}. Join my game on Reservd!'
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
                setSheet(() => problem = tr('No Reservd account for this number yet. Share the game link instead.'));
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
                label: tr('Their Reservd mobile number'),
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
    final first = context.read<AuthProvider>().userName.split(' ').first;
    final cancelled = ticket.status == 'cancelled';
    final countdown = cancelled
        ? tr('Cancelled')
        : passCountdown(
            DateTime.tryParse('${booking['start_time'] ?? ''}'),
            DateTime.tryParse('${booking['end_time'] ?? ''}'),
            DateTime.now(),
          );
    final start = DateTime.tryParse('${booking['start_time'] ?? ''}');
    final end = DateTime.tryParse('${booking['end_time'] ?? ''}');

    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        title: Text(tr('Your ticket'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        leading: IconButton(tooltip: tr('Close'), icon: const Icon(Icons.close_rounded), onPressed: () => context.go('/')),
        actions: [
          IconButton(tooltip: tr('Share game'), icon: const Icon(Icons.ios_share_rounded), onPressed: () => _shareGame(ticket)),
        ],
      ),
      body: SizedBox.expand(
        child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            TicketHello(
              cancelled: cancelled,
              text: cancelled
                  ? tr('Booking cancelled')
                  : [tr('Booked!'), if (start != null) seeYouWhen(start, DateTime.now())].join(' ') + (first.isEmpty ? '' : ', $first'),
            ),
            const SizedBox(height: 12),
            KoTicket(
              name: ticket.venue,
              photo: '${booking['photo'] ?? ''}',
              kind: '${booking['kind'] ?? ''}',
              area: ticket.place,
              badge: countdown == tr('Finished') ? null : countdown,
              dimmed: cancelled || countdown == tr('Finished'),
              facts: [
                if (start != null) TicketFact(ticketWeekday(start), ticketDate(start)),
                if (start != null) TicketFact(tr('Time'), ticketTimeRange(start, end)),
                if (ticket.space.isNotEmpty) TicketFact(tr('Space'), ticket.space),
              ],
              qrPayload: cancelled ? null : _passPayload,
              code: cancelled ? null : _passCode,
              noQr: cancelled ? null : trf('Show booking #{0} at the desk', [ticket.id]),
              footer: [
                if (ticket.id > 0) '#${ticket.id}',
                bookingPaymentLine(booking),
                if (!cancelled && _passPayload != null) tr('show this at the desk'),
              ].where((s) => s.isNotEmpty).join(' · '),
            ),
            const SizedBox(height: 16),
            TicketActions(actions: [
              if (start != null && !cancelled)
                (Icons.event_available_rounded, tr('Calendar'), () => openCalendar(context, calendarLink(title: ticket.venue, start: start, end: end, where: ticket.place, details: ticket.space))),
              (Icons.near_me_rounded, tr('Directions'), () => _directions(ticket)),
              (Icons.ios_share_rounded, tr('Share'), () => _shareGame(ticket)),
            ]),
            if (!cancelled && countdown != tr('Finished') && booking['cancel'] is Map) ...[
              const SizedBox(height: 12),
              CancelNowLine(cancel: booking['cancel'] as Map),
            ],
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
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => context.push('/help?booking=${ticket.id}'),
              icon: const Icon(Icons.support_agent_rounded, size: 18),
              label: Text(tr('Get help with this booking')),
            ),
            const SizedBox(height: 4),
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
