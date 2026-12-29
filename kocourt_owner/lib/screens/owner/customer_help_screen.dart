import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import 'customer_help_fields.dart';
import 'owner_copy.dart';

/// Customer help at one place (step 6): customers who asked for help with a booking here,
/// waiting ones first. Open one to read it with the booking and refund, and answer as the place.
class CustomerHelpScreen extends StatefulWidget {
  const CustomerHelpScreen({super.key, required this.courtId});

  final int courtId;

  @override
  State<CustomerHelpScreen> createState() => _CustomerHelpScreenState();
}

class _CustomerHelpScreenState extends State<CustomerHelpScreen> {
  String _status = '';
  List<Map<String, dynamic>> _rows = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api().get('/help/inbox', params: {'court_id': widget.courtId, if (_status.isNotEmpty) 'status': _status});
      if (!mounted) return;
      setState(() {
        _rows = helpRows(res.data);
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = Api.failureMessage(e, fallback: ot('Could not load help chats.'));
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(ot('Customer help'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (v, label) in [('', ot('All')), ('open', ot('Waiting for you')), ('answered', ot('Answered')), ('solved', ot('Solved'))])
                  ChoiceChip(
                    label: Text(label),
                    selected: _status == v,
                    onSelected: (_) {
                      setState(() => _status = v);
                      _load();
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _error != null
                ? LoadError(message: _error!, onRetry: _load)
                : _loading && _rows.isEmpty
                    ? const AppLoader()
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: _rows.isEmpty
                            ? ListView(
                                padding: const EdgeInsets.all(32),
                                children: [
                                  const Icon(Icons.support_agent_outlined, size: 40, color: AppColors.textSecondary),
                                  const SizedBox(height: 10),
                                  Text(ot('No help chats'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 4),
                                  Text(ot('When a customer asks for help with a booking here, it shows up here.'),
                                      textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
                                ],
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                                itemCount: _rows.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 8),
                                itemBuilder: (context, i) => _row(_rows[i]),
                              ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _row(Map<String, dynamic> c) {
    final status = '${c['status'] ?? ''}';
    final (bg, ink) = switch (status) {
      'open' => (const Color(0xFFFFF4DF), AppColors.warningDark),
      'answered' => (const Color(0xFFE6F4EE), AppColors.secondary),
      _ => (AppColors.creamDeep, AppColors.textSecondary),
    };
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.playerBorder)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          final id = int.tryParse('${c['id']}');
          if (id == null) return;
          await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerHelpChatScreen(chatId: id)));
          if (mounted) _load();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(helpTopicLabel('${c['topic']}'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text([helpSender('customer', '${c['customer'] ?? ''}'), timeAgo(c['updated_at'])].where((s) => s.isNotEmpty).join(' · '),
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    if ('${c['last'] ?? ''}'.isNotEmpty)
                      Text('${c['last']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
                child: Text(helpStatusLabel(status), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One help chat, answered as the place. The customer gets a notification.
class CustomerHelpChatScreen extends StatefulWidget {
  const CustomerHelpChatScreen({super.key, required this.chatId});

  final int chatId;

  @override
  State<CustomerHelpChatScreen> createState() => _CustomerHelpChatScreenState();
}

class _CustomerHelpChatScreenState extends State<CustomerHelpChatScreen> {
  Map? _chat;
  bool _failed = false;
  bool _sending = false;
  final _text = TextEditingController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/help/${widget.chatId}');
      if (!mounted) return;
      setState(() {
        _chat = (res.data as Map)['chat'] as Map?;
        _failed = _chat == null;
      });
    } catch (_) {
      if (mounted && _chat == null) setState(() => _failed = true);
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final res = await Api().post('/help/${widget.chatId}/messages', data: {'message': body});
      if (!mounted) return;
      setState(() {
        _chat = (res.data as Map)['chat'] as Map?;
        _text.clear();
        _sending = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      context.toastError(Api.failureMessage(e, fallback: ot('Could not send. Try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _chat;
    return Scaffold(
      appBar: AppBar(title: Text(c == null ? ot('Customer help') : helpTopicLabel('${c['topic']}'))),
      body: c == null
          ? (_failed ? LoadError(message: ot('Could not load help chats.'), onRetry: _load) : const AppLoader())
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    children: [
                      if (c['booking'] is Map) _bookingCard(c['booking'] as Map, c),
                      if (c['refund'] is Map) _refundCard(c['refund'] as Map),
                      for (final m in (c['messages'] as List? ?? const []).whereType<Map>()) _bubble(m, c),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _text,
                            minLines: 1,
                            maxLines: 5,
                            maxLength: 2000,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: ot('Answer the customer'),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: AppColors.playerBorder)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          tooltip: ot('Send'),
                          onPressed: _text.text.trim().isEmpty || _sending ? null : _send,
                          style: IconButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: AppColors.primary, minimumSize: const Size(48, 48)),
                          icon: const Icon(Icons.send_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _bookingCard(Map b, Map c) {
    final price = num.tryParse('${b['total_price'] ?? ''}');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.playerBorder)),
      child: Text(
        [
          otf('Booking #{0}', [b['id'] ?? '']),
          if (DateTime.tryParse('${b['start_time'] ?? ''}'.replaceFirst(' ', 'T')) case final day?) friendlyDay(day),
          clockRange(b['start_time'], b['end_time']),
          if ('${b['space_name'] ?? ''}'.isNotEmpty) '${b['space_name']}',
          if (price != null && price > 0) rupees(price),
          if (b['status'] == 'cancelled') ot('cancelled'),
        ].where((s) => s.isNotEmpty).join(' · '),
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _refundCard(Map r) {
    final stage = '${r['stage'] ?? ''}';
    final good = stage == 'done' || stage == 'sent';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: good ? const Color(0xFFE6F4EE) : const Color(0xFFFFF4DF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: good ? AppColors.secondary : AppColors.amber),
      ),
      child: Text(
        '${helpRefundStage(stage)} · ${rupees(num.tryParse('${r['amount'] ?? ''}') ?? 0)}',
        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: good ? AppColors.secondary : AppColors.warningDark),
      ),
    );
  }

  Widget _bubble(Map m, Map c) {
    final mine = m['side'] == 'business';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: mine ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: mine ? null : Border.all(color: AppColors.playerBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${helpSender('${m['side']}', '${m['name'] ?? c['customer'] ?? ''}')} · ${clock(m['at'])}',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: mine ? Colors.white70 : AppColors.textSecondary)),
            const SizedBox(height: 2),
            Text('${m['body'] ?? ''}', style: TextStyle(fontSize: 15, color: mine ? Colors.white : AppColors.textPrimary)),
          ],
        ),
      ),
    );
  }
}
