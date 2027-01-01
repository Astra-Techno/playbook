// Help: pick a booking and what went wrong, then chat with Reservd (POST /help).
// Design: the step 6 Help board (docs/trust/TRUST.md).
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../core/lang.dart';
import 'help_logic.dart';

class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key, this.bookingId});

  /// The booking to ask about, when opened from its ticket.
  final int? bookingId;

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  List<Map<String, dynamic>> _bookings = const [];
  List<Map> _chats = const [];
  int? _picked;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _picked = widget.bookingId;
    _load();
  }

  Future<void> _load() async {
    final userId = context.read<AuthProvider>().user?['id'];
    try {
      final results = await Future.wait([
        Api().get('/bookings', params: {'user_id': userId}),
        Api().get('/help'),
      ]);
      if (!mounted) return;
      final b = results[0].data;
      final rows = b is Map && b['records'] is List ? b['records'] as List : (b is List ? b : const []);
      final c = results[1].data;
      setState(() {
        _bookings = helpBookings(rows, DateTime.now());
        // A booking opened from its ticket stays first even when it is older than a month.
        if (_picked != null && !_bookings.any((r) => '${r['id']}' == '$_picked')) {
          final row = rows.whereType<Map>().where((r) => '${r['id']}' == '$_picked');
          if (row.isNotEmpty) _bookings = [Map<String, dynamic>.from(row.first), ..._bookings];
        }
        _picked ??= _bookings.isEmpty ? null : int.tryParse('${_bookings.first['id']}');
        _chats = c is Map && c['chats'] is List ? [for (final r in c['chats'] as List) if (r is Map) r] : const [];
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Map<String, dynamic>? get _booking => _bookings.where((r) => '${r['id']}' == '$_picked').firstOrNull;

  Future<void> _ask(String topic) async {
    final booking = topic == 'other' && _picked == null ? null : _booking;
    final sent = await showModalBottomSheet<Map>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surfaceWhite,
      builder: (_) => _AskSheet(topic: topic, booking: booking),
    );
    if (sent == null || !mounted) return;
    await context.push('/help/${sent['id']}');
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final name = '${context.watch<AuthProvider>().user?['name'] ?? ''}'.trim().split(' ').first;
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        title: Text(tr('Help'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name.isEmpty ? tr('How can we help?') : trf('Hi {0}, how can we help?', [name]),
                          style: AppFonts.display(fontSize: 20, color: Colors.white)),
                      const SizedBox(height: 4),
                      Text(tr('Chat with Reservd or the place. Write in Tamil or English.'),
                          style: TextStyle(fontSize: 13.5, height: 1.35, color: Colors.white.withValues(alpha: 0.88))),
                    ],
                  ),
                ),
                if (_chats.isNotEmpty) ...[
                  _label(tr('YOUR HELP CHATS')),
                  _box([
                    for (final c in _chats.take(5))
                      _ChatRow(chat: c, onTap: () async {
                        await context.push('/help/${c['id']}');
                        if (mounted) _load();
                      }),
                  ]),
                ],
                if (_bookings.isNotEmpty) ...[
                  _label(tr('WHICH BOOKING?')),
                  SizedBox(
                    height: 84,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _bookings.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, i) => _BookingCard(
                        booking: _bookings[i],
                        picked: '${_bookings[i]['id']}' == '$_picked',
                        onTap: () => setState(() => _picked = int.tryParse('${_bookings[i]['id']}')),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _box([
                  for (final t in helpTopics)
                    if (t == 'other' || _booking != null)
                      ListTile(
                        key: ValueKey('help_topic_$t'),
                        title: Text(topicLabel(t), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.primary)),
                        subtitle: topicHint(t) == null ? null : Text(topicHint(t)!, style: const TextStyle(fontSize: 12.5)),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _ask(t),
                      ),
                ]),
                _label(tr('QUICK ANSWERS')),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (q, a) in quickAnswers())
                      ActionChip(
                        label: Text(q),
                        backgroundColor: Colors.white,
                        shape: StadiumBorder(side: BorderSide(color: AppColors.playerBorder)),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          showDragHandle: true,
                          backgroundColor: Colors.white,
                          builder: (_) => SafeArea(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(q, style: AppFonts.display(fontSize: 18, color: AppColors.primary)),
                                const SizedBox(height: 8),
                                Text(a, style: const TextStyle(fontSize: 14.5, height: 1.45, color: AppColors.textSecondary)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.textSecondary)),
      );

  Widget _box(List<Widget> rows) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.playerBorder),
            r,
          ],
        ]),
      );
}

String _when(Map b) {
  final s = DateTime.tryParse('${b['start_time'] ?? ''}'.replaceFirst(' ', 'T'));
  final e = DateTime.tryParse('${b['end_time'] ?? ''}'.replaceFirst(' ', 'T'));
  if (s == null) return '';
  final day = cancelDay('${b['start_time']}');
  return e == null ? '$day · ${clock(s)}' : '$day · ${clock(s)}–${clock(e)}';
}

class _BookingCard extends StatelessWidget {
  const _BookingCard({required this.booking, required this.picked, required this.onTap});

  final Map booking;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final space = '${booking['sub_court_name'] ?? booking['space_name'] ?? ''}';
    final price = num.tryParse('${booking['total_price'] ?? ''}');
    final cancelled = booking['status'] == 'cancelled';
    final upcoming = DateTime.tryParse('${booking['start_time'] ?? ''}'.replaceFirst(' ', 'T'))?.isAfter(DateTime.now()) == true;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: picked ? AppColors.primary : AppColors.playerBorder, width: picked ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 236,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(cancelled ? '${tr('Cancelled')} · ${_when(booking)}' : _when(booking),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: upcoming && !cancelled ? AppColors.secondary : AppColors.textSecondary)),
              Text('${booking['court_name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary)),
              Text([if (space.isNotEmpty) space, if (price != null && price > 0) rupees(price)].join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({required this.chat, required this.onTap});

  final Map chat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = '${chat['status']}';
    final (label, color) = switch (status) {
      'answered' => (tr('Answered'), AppColors.secondary),
      'solved' => (tr('Solved'), AppColors.textSecondary),
      _ => (tr('Waiting for a reply'), AppColors.warningDark),
    };
    return ListTile(
      onTap: onTap,
      title: Text(topicLabel('${chat['topic']}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
      subtitle: Text([if ('${chat['court_name'] ?? ''}'.isNotEmpty) '${chat['court_name']}', '${chat['last'] ?? ''}'].join(' · '),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
    );
  }
}

/// Write what happened; sends POST /help and returns the new chat.
class _AskSheet extends StatefulWidget {
  const _AskSheet({required this.topic, this.booking});

  final String topic;
  final Map? booking;

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final res = await Api().post('/help', data: {
        'topic': widget.topic,
        'message': body,
        if (widget.booking != null) 'booking_id': widget.booking!['id'],
      });
      if (!mounted) return;
      Navigator.pop(context, (res.data as Map)['chat'] as Map);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      context.toastError(Api.failureMessage(e, fallback: tr('Could not send. Try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(topicLabel(widget.topic), style: AppFonts.display(fontSize: 18, color: AppColors.primary)),
          if (b != null) ...[
            const SizedBox(height: 2),
            Text('${b['court_name'] ?? ''} · ${_when(b)}', style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: tr('Tell us what happened'),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.playerBorder)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _text.text.trim().isEmpty || _sending ? null : _send,
              style: FilledButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: AppColors.primary, shape: const StadiumBorder()),
              child: _sending
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : Text(tr('Send'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
