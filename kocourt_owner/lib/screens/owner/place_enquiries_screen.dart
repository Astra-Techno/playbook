import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'owner_copy.dart';
import 'place_fields.dart';

/// Enquiries at a hall, farm house or studio: who asked for which dates, and the owner's
/// reply: a quote (which holds the dates for that customer) or a decline.
class PlaceEnquiriesScreen extends StatefulWidget {
  final int courtId;
  final bool canReply;
  const PlaceEnquiriesScreen({super.key, required this.courtId, this.canReply = true});

  @override
  State<PlaceEnquiriesScreen> createState() => _PlaceEnquiriesScreenState();
}

class _PlaceEnquiriesScreenState extends State<PlaceEnquiriesScreen> {
  bool _open = true;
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
      final res = await Api().get('/places/${widget.courtId}/enquiries', params: {'status': _open ? 'open' : 'all'});
      if (!mounted) return;
      final rows = enquiryRows(res.data);
      setState(() {
        _rows = _open ? rows : rows.where((e) => !enquiryOpen(e)).toList();
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = Api.failureMessage(e, fallback: ot('Could not load enquiries.'));
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(ot('Enquiries'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (v, label) in [(true, ot('Waiting for you')), (false, ot('Closed'))])
                  ChoiceChip(
                    label: Text(label),
                    selected: _open == v,
                    onSelected: (_) {
                      setState(() => _open = v);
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
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(32),
                                child: Text(
                                  _open ? ot('No enquiries waiting. Customers’ enquiries appear here.') : ot('No closed enquiries yet.'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: AppColors.textSecondary),
                                ),
                              ),
                            ],
                          )
                        : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [for (final e in _rows) _card(e)]),
                  ),
          ),
        ],
      ),
    );
  }

  Color _statusColor(String s) => switch (s) {
    'new' => AppColors.ownerPrimary,
    'quoted' => AppColors.accentDark,
    'booked' => AppColors.secondary,
    _ => AppColors.textMuted,
  };

  Widget _card(Map<String, dynamic> e) {
    final status = '${e['status']}';
    final customer = e['customer'] is Map ? e['customer'] as Map : const {};
    final phone = '${customer['phone'] ?? ''}';
    final quote = e['quote'] is Map ? e['quote'] as Map : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${customer['name'] ?? ot('Customer')} · ${e['event_type']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: _statusColor(status).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    ot(enquiryStatusWord(status)),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _statusColor(status)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final (date, names) in enquiryDates(e))
              Text('${otDay(DateTime.parse(date), relative: false)} · ${names.join(', ')}', style: const TextStyle(fontWeight: FontWeight.w600)),
            if (e['guests'] != null) Text(otf('{0} guests', [e['guests']]), style: const TextStyle(color: AppColors.textSecondary)),
            // A service goes to the family's event: where it is.
            if ('${e['venue'] ?? ''}'.trim().isNotEmpty) Text(otf('At {0}', [e['venue']]), style: const TextStyle(color: AppColors.textSecondary)),
            if (siteVisit(e) case final v?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Icon(Icons.home_work_outlined, size: 16, color: v.at != null ? AppColors.secondary : AppColors.accentDark),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        v.at != null
                            ? otf('Site visit: {0}, {1}', [otDay(v.at!), clock(v.at!)])
                            : otf('Asks for a site visit first: {0}, {1}', [otDay(DateTime.parse(v.wanted!)), ot(v.window)]),
                        style: TextStyle(fontWeight: FontWeight.w700, color: v.at != null ? AppColors.secondary : AppColors.accentDark),
                      ),
                    ),
                  ],
                ),
              ),
            if ('${e['message'] ?? ''}'.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '“${e['message']}”',
                style: const TextStyle(fontStyle: FontStyle.italic, color: AppColors.textSecondary),
              ),
            ],
            if (quote != null) ...[
              const SizedBox(height: 8),
              Text(otf('Your quote: {0}', [inr(quote['price'])]), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (status == 'quoted')
                Text(
                  otf('Dates held for them until {0}', [_when('${quote['expires_at']}')]),
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
            ],
            Wrap(
              spacing: 4,
              children: [
                if (phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: Text(ot('Call')),
                  ),
                if (widget.canReply && enquiryOpen(e)) ...[
                  if (e['can_set_visit'] == true)
                    TextButton.icon(
                      onPressed: () => _visit(e),
                      icon: const Icon(Icons.event_available_outlined, size: 18),
                      label: Text(siteVisit(e)?.at != null ? ot('Change visit') : ot('Set visit time')),
                    ),
                  TextButton.icon(
                    onPressed: () => _quote(e),
                    icon: const Icon(Icons.request_quote_outlined, size: 18),
                    label: Text(status == 'quoted' ? ot('New quote') : ot('Send quote')),
                  ),
                  TextButton.icon(
                    onPressed: () => _decline(e),
                    icon: const Icon(Icons.close, size: 18, color: AppColors.error),
                    label: Text(ot('Decline'), style: const TextStyle(color: AppColors.error)),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _when(String at) {
    final d = DateTime.tryParse(at.replaceFirst(' ', 'T'));
    if (d == null) return at;
    return '${otDay(d)}, ${clock(d)}';
  }

  Future<void> _quote(Map<String, dynamic> e) async {
    final sent = await showAppSheet<bool>(
      context: context,
      builder: (_) => _QuoteSheet(enquiry: e),
    );
    if (sent == true) _load();
  }

  Future<void> _visit(Map<String, dynamic> e) async {
    final sent = await showAppSheet<bool>(
      context: context,
      builder: (_) => _VisitSheet(enquiry: e),
    );
    if (sent == true) _load();
  }

  Future<void> _decline(Map<String, dynamic> e) async {
    final sent = await showAppSheet<bool>(
      context: context,
      builder: (_) => _DeclineSheet(enquiry: e),
    );
    if (sent == true) _load();
  }
}

class _QuoteSheet extends StatefulWidget {
  final Map<String, dynamic> enquiry;
  const _QuoteSheet({required this.enquiry});

  @override
  State<_QuoteSheet> createState() => _QuoteSheetState();
}

class _QuoteSheetState extends State<_QuoteSheet> {
  late final _price = TextEditingController(text: widget.enquiry['quote'] is Map ? '${(widget.enquiry['quote']['price'] as num).round()}' : '');
  final _note = TextEditingController();
  final _token = TextEditingController();
  int _hours = 48;
  bool _busy = false;

  @override
  void dispose() {
    _price.dispose();
    _note.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final r = quoteBody(price: _price.text, note: _note.text, hours: _hours, token: _token.text);
    if (r.error != null) {
      context.toastError(ot(r.error!));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api().post('/enquiries/${widget.enquiry['id']}/quote', data: r.body);
      if (!mounted) return;
      context.toastSuccess(ot('Quote sent. The dates are held for the customer until it runs out.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not send the quote.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: ot('Send a quote'),
      subtitle: ot('The price for everything they asked. The dates are held for them while the quote is open.'),
      submitLabel: _busy ? ot('Sending…') : ot('Send'),
      cancelLabel: ot('Cancel'),
      onSubmit: _busy ? null : _send,
      children: [
        AppTextField(
          controller: _price,
          label: ot('Total price (₹)'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        AppTextField(controller: _note, label: ot('Note (optional)'), hint: ot('What the price includes'), maxLines: 2, maxLength: 300),
        Text(ot('Valid for'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        Wrap(
          spacing: 8,
          children: [
            for (final h in quoteHours)
              ChoiceChip(
                label: Text(h >= 168 ? otf('{0} days', [h ~/ 24]) : otf('{0} hours', [h])),
                selected: _hours == h,
                onSelected: (_) => setState(() => _hours = h),
              ),
          ],
        ),
        Text(ot('7 or 14 days: for peak dates booked months ahead, while the family decides.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        AppTextField(
          controller: _token,
          label: ot('Token to book the date (optional, ₹)'),
          helperText: ot('For peak muhurtham dates: the family pays this instead of the usual advance, and the rest is the balance. At least ₹500.'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
      ],
    );
  }
}

/// When the business comes to see the site, before it sends a price.
class _VisitSheet extends StatefulWidget {
  final Map<String, dynamic> enquiry;
  const _VisitSheet({required this.enquiry});

  @override
  State<_VisitSheet> createState() => _VisitSheetState();
}

class _VisitSheetState extends State<_VisitSheet> {
  late final List<DateTime> _days = visitDays(widget.enquiry, DateTime.now());
  late DateTime? _day = _firstDay();
  late String _time = _firstTime();
  bool _busy = false;

  DateTime? _firstDay() {
    final v = siteVisit(widget.enquiry);
    final want = v?.at ?? (v?.wanted != null ? DateTime.parse(v!.wanted!) : null);
    return _days.where((d) => want != null && d.year == want.year && d.month == want.month && d.day == want.day).firstOrNull ?? _days.firstOrNull;
  }

  String _firstTime() {
    final v = siteVisit(widget.enquiry);
    if (v?.at != null) return '${v!.at!.hour.toString().padLeft(2, '0')}:${v.at!.minute.toString().padLeft(2, '0')}';
    return visitStart(v?.window ?? '');
  }

  Future<void> _send() async {
    final d = _day;
    if (d == null) return;
    setState(() => _busy = true);
    try {
      final at = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} $_time';
      await Api().post('/enquiries/${widget.enquiry['id']}/visit', data: {'at': at});
      if (!mounted) return;
      context.toastSuccess(ot('Visit time sent. The customer is told.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not set the visit.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = siteVisit(widget.enquiry);
    return FormSheet(
      title: ot('Site visit'),
      subtitle: v?.wanted != null
          ? otf('They asked for {0}, {1}. Pick when you will come; send the price after the visit.', [otDay(DateTime.parse(v!.wanted!)), ot(v.window)])
          : ot('Pick when you will come to see the site; send the price after the visit.'),
      submitLabel: _busy ? ot('Sending…') : ot('Send visit time'),
      cancelLabel: ot('Cancel'),
      onSubmit: _busy || _day == null ? null : _send,
      children: [
        if (_days.isEmpty) Text(ot('The work starts too soon for a visit.'), style: const TextStyle(color: AppColors.error)),
        Text(ot('Day'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [for (final d in _days) ChoiceChip(label: Text(otDay(d)), selected: _day == d, onSelected: (_) => setState(() => _day = d))],
        ),
        DropdownButtonFormField<String>(
          initialValue: _time,
          decoration: InputDecoration(labelText: ot('Time')),
          items: [for (final t in visitTimes()) DropdownMenuItem(value: t, child: Text(clock(DateTime.parse('2000-01-01T$t'))))],
          onChanged: (t) => setState(() => _time = t ?? _time),
        ),
      ],
    );
  }
}

class _DeclineSheet extends StatefulWidget {
  final Map<String, dynamic> enquiry;
  const _DeclineSheet({required this.enquiry});

  @override
  State<_DeclineSheet> createState() => _DeclineSheetState();
}

class _DeclineSheetState extends State<_DeclineSheet> {
  final _reason = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      await Api().post('/enquiries/${widget.enquiry['id']}/decline', data: {'reason': _reason.text.trim()});
      if (!mounted) return;
      context.toastSuccess(ot('Enquiry declined.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not decline the enquiry.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: ot('Decline this enquiry?'),
      subtitle: ot('The customer is told, and any dates held for them are free again.'),
      submitLabel: ot('Decline'),
      cancelLabel: ot('Keep'),
      destructive: true,
      onSubmit: _busy ? null : _send,
      children: [AppTextField(controller: _reason, label: ot('Reason (optional)'), hint: ot('Those dates are booked'), maxLength: 200)],
    );
  }
}
