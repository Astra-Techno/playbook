import 'dart:math';
import '../../core/lang.dart';

import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

/// The shared event page: what and when, where, organiser, about, entry classes, who's going, one action.
class EventDetailScreen extends StatefulWidget {
  const EventDetailScreen({super.key, required this.eventId});
  final int eventId;

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  Map<String, dynamic>? _event;
  String? _error;
  int? _categoryId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> get _categories {
    final rows = _event?['categories'];
    return rows is List ? rows.map((r) => Map<String, dynamic>.from(r as Map)).toList() : const [];
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/events/${widget.eventId}');
      final event = Map<String, dynamic>.from(res.data['event'] as Map);
      if (!mounted) return;
      setState(() {
        _event = event;
        _error = null;
        final open = _categories.where((c) => eventSpotsLeft(c['capacity'], c['taken']) != 'Full');
        _categoryId ??= open.isEmpty ? null : int.tryParse('${open.first['id']}');
      });
    } catch (error) {
      if (mounted) setState(() => _error = Api.failureMessage(error, fallback: tr('Could not load this event.')));
    }
  }

  /// A fresh key per tap, so a retry after a network drop does not create a second entry.
  static String _entryKey() {
    final r = Random.secure();
    return List.generate(24, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[r.nextInt(36)]).join();
  }

  /// Doubles and team entries name the other players first.
  Future<Map<String, dynamic>?> _askTeam(String format) async {
    final teamName = TextEditingController();
    final players = TextEditingController();
    String? problem;
    final result = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => FormSheet(
          title: format == 'doubles' ? tr('Your partner') : tr('Your team'),
          submitLabel: tr('Continue'),
          onSubmit: () {
            final partners = entryPartners(players.text);
            final issue = entryProblem(format, partners);
            if (issue != null) return setSheet(() => problem = issue);
            Navigator.pop(sheet, {
              'members': [for (final name in partners) {'display_name': name}],
              if (teamName.text.trim().isNotEmpty) 'team_name': teamName.text.trim(),
            });
          },
          children: [
            if (format == 'team') AppTextField(controller: teamName, label: tr('Team name (optional)')),
            TextField(
              controller: players,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              maxLines: format == 'doubles' ? 1 : 6,
              decoration: InputDecoration(
                labelText: format == 'doubles' ? "Partner's name" : tr('Players besides you'),
                hintText: format == 'doubles' ? null : tr('One name per line'),
                errorText: problem,
              ),
            ),
          ],
        ),
      ),
    );
    teamName.dispose();
    players.dispose();
    return result;
  }

  Future<void> _register() async {
    final categoryId = _categoryId;
    if (categoryId == null) return;
    final category = _categories.firstWhere((c) => '${c['id']}' == '$categoryId', orElse: () => const {});
    final format = '${category['format'] ?? 'singles'}';
    Map<String, dynamic> extra = const {};
    if (format == 'doubles' || format == 'team') {
      final team = await _askTeam(format);
      if (team == null || !mounted) return;
      extra = team;
    }
    setState(() => _saving = true);
    try {
      final res = await Api().post(
        '/tournaments/${widget.eventId}/categories/$categoryId/registrations',
        data: {'idempotency_key': _entryKey(), ...extra},
      );
      final data = res.data is Map ? res.data as Map : const {};
      final message = eventEntryMessage(data['state'], fee: category['fee'], payAtEvent: '${category['pay_at_event']}' == '1');
      // Only a reply that names the entry's state means it was saved.
      if (message.isEmpty) throw FormatException(tr('Your entry was not saved. Try again.'));
      if (data['state'] == 'pending') {
        await _pay(int.tryParse('${data['id']}'));
      } else if (mounted) {
        context.toastSuccess(message);
      }
      await _load();
    } on FormatException catch (error) {
      if (mounted) context.toastError(error.message);
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Could not register.')));
    }
    if (mounted) setState(() => _saving = false);
  }

  /// Paid entries come back "pending" with the seat held; pay now to confirm it.
  Future<void> _pay(int? registrationId) async {
    if (registrationId == null) return;
    setState(() => _saving = true);
    final result = await PaymentService.payEntry(registrationId);
    if (!mounted) return;
    if (result.success) {
      // With organiser approval on, a paid entry still waits ("Payment received. The organizer still needs to approve...").
      context.toastSuccess('${result.verifyData?['message'] ?? "Paid. You're in."}');
    } else {
      context.toastError(trf('{0}. Your spot is held for a short while: tap Pay to try again.', [result.error ?? 'Payment failed']));
    }
    await _load();
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    if (event == null) {
      return Scaffold(
        appBar: AppBar(),
        body: _error != null ? Center(child: Text(_error!)) : const AppLoader(),
      );
    }
    final tint = sportTint(event['sport']);
    final start = DateTime.tryParse('${event['start_time'] ?? ''}');
    final end = DateTime.tryParse('${event['end_time'] ?? ''}');
    final closed = eventEntriesClosed(event, DateTime.now());
    final mine = event['my_entry'] is Map ? Map<String, dynamic>.from(event['my_entry'] as Map) : null;
    final myCategory = mine == null ? null : _categories.firstWhere((c) => '${c['id']}' == '${mine['category_id']}', orElse: () => const {});
    final chosen = _categories.firstWhere((c) => '${c['id']}' == '$_categoryId', orElse: () => const {});
    final where = '${event['place'] ?? ''}'.isNotEmpty ? '${event['place']}' : '${event['venue_name'] ?? ''}';
    final whereMore = '${event['place'] ?? ''}'.isNotEmpty ? '${event['venue_name'] ?? ''}' : '${event['venue_location'] ?? ''}';

    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: CustomScrollView(
        slivers: [
          // 1. What and when, in the sport's colour
          SliverAppBar(
            pinned: true,
            expandedHeight: 190,
            backgroundColor: tint.fg,
            foregroundColor: Colors.white,
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                color: tint.fg,
                padding: const EdgeInsets.fromLTRB(20, 88, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(tr(eventKindLabel(event['kind'])).toUpperCase(), style: AppFonts.score(fontSize: 13, letterSpacing: 1.2, color: Colors.white70)),
                    Text('${event['title'] ?? ''}', style: AppFonts.display(fontSize: 24, color: Colors.white), maxLines: 2),
                    if (start != null)
                      Text('${trDay(start)} · ${end == null ? clock(start) : clockRange(start, end)}',
                          style: AppFonts.score(fontSize: 22, color: Colors.white)),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
            sliver: SliverList.list(children: [
              // 2. Where, as a landmark
              if (where.isNotEmpty)
                _box(
                  color: const Color(0xFFFFF4E5),
                  child: Row(children: [
                    const Icon(Icons.place_outlined, color: Color(0xFFB45309)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(where, style: const TextStyle(fontWeight: FontWeight.w800)),
                        if (whereMore.isNotEmpty) Text(whereMore, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ]),
                    ),
                  ]),
                ),
              // 3. Organiser
              if ('${event['organizer_name'] ?? ''}'.isNotEmpty)
                _box(child: Text(trf('Organised by {0}', [event['organizer_name']]), style: const TextStyle(fontWeight: FontWeight.w700))),
              if ('${event['prize'] ?? ''}'.isNotEmpty)
                _box(
                  color: const Color(0xFFFFF4E5),
                  child: Row(children: [
                    const Icon(Icons.emoji_events_rounded, color: Color(0xFFB45309)),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${event['prize']}', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF5C2E05)))),
                  ]),
                ),
              // About
              if ('${event['description'] ?? ''}'.isNotEmpty)
                _box(child: Text('${event['description']}', style: const TextStyle(height: 1.45))),
              // 4. Entry classes
              if (mine == null && _categories.isNotEmpty)
                _box(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_categories.length == 1 ? tr('Entry') : tr('Pick your entry'), style: AppFonts.display(fontSize: 16)),
                    for (final c in _categories)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(_categoryId == int.tryParse('${c['id']}') ? Icons.radio_button_checked : Icons.radio_button_off, color: AppColors.playerPrimary),
                        title: Text('${c['name'] ?? 'Entry'}'),
                        subtitle: Text([
                          if ('${c['format']}' == 'doubles') tr('Pairs') else if ('${c['format']}' == 'team') tr('Teams'),
                          eventFeeLabel(c['fee']),
                          if ('${c['pay_at_event']}' == '1' && (num.tryParse('${c['fee']}') ?? 0) > 0) tr('pay at the event'),
                          ?eventSpotsLeft(c['capacity'], c['taken']),
                        ].join(' · ')),
                        enabled: eventSpotsLeft(c['capacity'], c['taken']) != 'Full',
                        onTap: () => setState(() => _categoryId = int.tryParse('${c['id']}')),
                      ),
                  ]),
                ),
              // Your entry
              if (mine != null)
                _box(
                  color: const Color(0xFFE7F8F0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      eventEntryMessage(mine['state'], fee: mine['fee_amount'], payAtEvent: '${myCategory?['pay_at_event']}' == '1'),
                      style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF04603F)),
                    ),
                    if (eventTakenDown(event))
                      Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(tr('The organiser has taken this event down for now. Your entry is kept; contact them for details.'),
                            style: TextStyle(fontSize: 12, color: AppColors.error, height: 1.35)),
                      ),
                    if (mine['state'] == 'pending' && !eventTakenDown(event)) ...[
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: _saving ? null : () => _pay(int.tryParse('${mine['id']}')),
                        style: FilledButton.styleFrom(backgroundColor: tint.fg, minimumSize: const Size.fromHeight(48)),
                        child: Text(_saving ? tr('Paying…') : trf('Pay {0}', [eventFeeLabel(mine['fee_amount'])])),
                      ),
                    ],
                    if ('${mine['check_in_code'] ?? ''}'.length == 8) ...[
                      const SizedBox(height: 10),
                      Text(tr('Entry code'), style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                      SelectableText(
                        '${'${mine['check_in_code']}'.substring(0, 4)} ${'${mine['check_in_code']}'.substring(4)}',
                        style: AppFonts.display(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.5),
                      ),
                      Text(
                        mine['state'] == 'confirmed' ? tr('Show this to the organiser when you arrive.') : tr('You can check in with it once the organiser confirms you.'),
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.35),
                      ),
                    ],
                  ]),
                ),
              // 5. Who's going
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text('${event['entries'] ?? 0} registered', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ],
      ),
      // 6. One big action
      bottomNavigationBar: mine != null || _categories.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.playerBorder))),
                child: Row(children: [
                  Text(eventFeeLabel(chosen['fee']), style: AppFonts.score(fontSize: 24)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving || _categoryId == null || closed != null ? null : _register,
                      style: FilledButton.styleFrom(backgroundColor: tint.fg, minimumSize: const Size.fromHeight(52)),
                      child: Text(closed ?? (_saving ? tr('Registering…') : tr('Register'))),
                    ),
                  ),
                ]),
              ),
            ),
    );
  }

  Widget _box({required Widget child, Color color = Colors.white}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
        child: child,
      );
}
