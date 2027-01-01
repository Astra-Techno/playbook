// One help chat: messages from the customer, Reservd help and the place, the booking it is about,
// the refund card and "Did this solve it?". Design: the step 6 HelpChat board (docs/trust/TRUST.md).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../core/lang.dart';
import 'help_logic.dart';

class HelpChatScreen extends StatefulWidget {
  const HelpChatScreen({super.key, required this.chatId});

  final int chatId;

  @override
  State<HelpChatScreen> createState() => _HelpChatScreenState();
}

class _HelpChatScreenState extends State<HelpChatScreen> {
  Map? _chat;
  bool _failed = false;
  bool _sending = false;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    // Answers come from people: a slow check while the chat is open.
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final res = await Api().get('/help/${widget.chatId}');
      if (!mounted) return;
      final next = (res.data as Map)['chat'] as Map;
      final grew = (next['messages'] as List).length != ((_chat?['messages'] as List?)?.length ?? 0);
      setState(() {
        _chat = next;
        _failed = false;
      });
      if (grew) _toEnd();
    } catch (_) {
      if (mounted && !quiet) setState(() => _failed = true);
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final res = await Api().post('/help/${widget.chatId}/messages', data: {'message': body});
      if (!mounted) return;
      _text.clear();
      setState(() {
        _chat = (res.data as Map)['chat'] as Map;
        _sending = false;
      });
      _toEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      context.toastError(Api.failureMessage(e, fallback: tr('Could not send. Try again.')));
    }
  }

  Future<void> _solved(bool yes) async {
    try {
      final res = await Api().post('/help/${widget.chatId}/solved', data: {'solved': yes});
      if (!mounted) return;
      setState(() => _chat = (res.data as Map)['chat'] as Map);
      if (yes) {
        context.toastSuccess(tr('Glad it is sorted'));
      } else {
        context.toastSuccess(tr('Tell us what is still wrong, and we will look again'));
      }
    } catch (_) {
      if (mounted) context.toastError(tr('Could not send. Try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _chat;
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: Row(children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
            child: const Text('K', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.amber)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Reservd help'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              if (c != null)
                Text(c['status'] == 'solved' ? tr('Solved') : (c['status'] == 'answered' ? tr('Answered') : tr('We will answer here')),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.secondary)),
            ]),
          ),
        ]),
      ),
      body: c == null
          ? Center(
              child: _failed ? TextButton(onPressed: _load, child: Text(tr('Try again'))) : const CircularProgressIndicator(),
            )
          : Column(children: [
              Expanded(child: _messages(c)),
              _composer(),
            ]),
    );
  }

  Widget _messages(Map c) {
    final msgs = [for (final m in (c['messages'] as List)) if (m is Map) m];
    final booking = c['booking'] is Map ? c['booking'] as Map : null;
    final refund = c['refund'] is Map ? c['refund'] as Map : null;
    final place = '${c['court_name'] ?? ''}';
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      children: [
        if (booking != null)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.playerBorder)),
            child: Row(children: [
              const Icon(Icons.receipt_long_outlined, size: 20, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: place, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                    TextSpan(text: ' · ${cancelDay('${booking['start_time']}')}'),
                    if (booking['status'] == 'cancelled') TextSpan(text: ' · ${tr('cancelled')}'),
                  ]),
                  maxLines: 2,
                  style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                ),
              ),
              TextButton(
                onPressed: () => context.push('/booking-confirmation/${booking['id']}'),
                child: Text(tr('Ticket'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        const SizedBox(height: 10),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: AppColors.creamDeep, borderRadius: BorderRadius.circular(99)),
            child: Text(topicLabel('${c['topic']}'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary)),
          ),
        ),
        const SizedBox(height: 6),
        for (final (i, m) in msgs.indexed) ...[
          _bubble(m, place, showName: i == 0 || msgs[i - 1]['side'] != m['side']),
          // The refund card follows the customer's first message.
          if (i == 0 && refund != null) _refundCard(refund),
        ],
        if (c['status'] == 'answered') _solvedCard(),
      ],
    );
  }

  Widget _bubble(Map m, String place, {required bool showName}) {
    final mine = m['side'] == 'customer';
    final at = DateTime.tryParse('${m['at'] ?? ''}'.replaceFirst(' ', 'T'));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (!mine && showName)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Text(helpSideName('${m['side']}', place), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              decoration: BoxDecoration(
                color: mine ? AppColors.primary : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: mine ? null : Border.all(color: AppColors.playerBorder),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('${m['body']}', style: TextStyle(fontSize: 15, height: 1.4, color: mine ? Colors.white : AppColors.primary)),
                ),
                if (at != null)
                  Text(clock(at), style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : AppColors.textSecondary)),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _refundCard(Map r) {
    final stage = '${r['stage'] ?? ''}';
    final good = stage == 'done' || stage == 'sent';
    final amount = num.tryParse('${r['amount'] ?? ''}') ?? 0;
    final ref = '${r['bank_reference'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 260,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: good ? const Color(0xFFE6F4EE) : const Color(0xFFFFF4DF),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: good ? AppColors.secondary : AppColors.amber),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(stage == 'done' ? Icons.check_circle_outline_rounded : Icons.sync_rounded, size: 17, color: good ? AppColors.secondary : AppColors.warningDark),
              const SizedBox(width: 6),
              Text(refundStageLabel(stage).toUpperCase(),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: good ? AppColors.secondary : AppColors.warningDark)),
            ]),
            const SizedBox(height: 4),
            Text(rupees(amount), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.primary)),
            Text([if (ref.isNotEmpty) trf('Reference {0}', [ref]), if ('${r['asked_on'] ?? ''}'.isNotEmpty) trf('Asked {0}', [cancelDay('${r['asked_on']}')])].join(' · '),
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ]),
        ),
      ),
    );
  }

  Widget _solvedCard() => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
        child: Column(children: [
          Text(tr('Did this solve it?'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary)),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            FilledButton(
              onPressed: () => _solved(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary, shape: const StadiumBorder()),
              child: Text(tr('Yes, thanks'), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: () => _solved(false),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary, shape: const StadiumBorder(), side: const BorderSide(color: AppColors.primary)),
              child: Text(tr('No'), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ]),
      );

  Widget _composer() => SafeArea(
        top: false,
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 4,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: tr('Write a message'),
                  counterText: '',
                  filled: true,
                  fillColor: AppColors.cream,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _text.text.trim().isEmpty || _sending ? null : _send,
              style: IconButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: AppColors.primary, fixedSize: const Size(48, 48)),
              icon: const Icon(Icons.send_rounded),
              tooltip: tr('Send'),
            ),
          ]),
        ),
      );
}
