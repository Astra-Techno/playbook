import 'dart:async';
import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'offer_fields.dart';
import 'owner_copy.dart';

/// The place's offers: running ones with how often they were used, and ended ones.
class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key, required this.courtId});
  final int courtId;

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  List<Map> offers = const [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/offers', params: {'manage': 1});
      if (!mounted) return;
      setState(() {
        offers = [for (final o in (res.data['offers'] as List? ?? const [])) if (o is Map) o];
        loading = false;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { loading = false; error = Api.failureMessage(e, fallback: ot('Offers could not be loaded.')); });
    }
  }

  Future<void> _end(Map o) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: ot('End this offer?'),
      body: ot('Customers stop getting it now. Bookings already made keep their price.'),
      cancelLabel: ot('Keep'),
      confirmLabel: ot('End offer'),
      destructive: true,
      icon: Icons.local_offer_outlined,
    );
    if (ok != true) return;
    try {
      await Api().post('/offers/${o['id']}/end');
      if (mounted) context.toastSuccess(ot('Offer ended'));
      await _load();
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not end the offer.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final running = offers.where((o) => o['running'] == true).toList();
    final ended = offers.where((o) => o['running'] != true).toList();
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(title: Text(ot('Offers'), style: const TextStyle(fontWeight: FontWeight.w800))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final made = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => NewOfferScreen(courtId: widget.courtId)));
          if (made == true) _load();
        },
        backgroundColor: AppColors.amber,
        foregroundColor: AppColors.primary,
        icon: const Icon(Icons.add_rounded),
        label: Text(ot('New offer'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                children: [
                  if (error != null) Text(error!, style: const TextStyle(color: AppColors.error)),
                  Text(ot("You give the discount: it comes off your price. KoCourt's fee stays the same."),
                      style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary)),
                  const SizedBox(height: 14),
                  if (running.isEmpty && error == null)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.playerBorder)),
                      child: Text(ot('No offers running. Start one to fill quiet hours or bring players back with a stamp card.'),
                          style: const TextStyle(height: 1.4, color: AppColors.textSecondary)),
                    ),
                  for (final o in running) ...[
                    OfferCoupon(
                      badge: PaymentService.pick(o, 'badge'),
                      title: PaymentService.pick(o, 'title'),
                      line: [
                        PaymentService.pick(o, 'line'),
                        if (o['sample'] == true) ot('Sample from KoCourt, ends by itself'),
                        if (o['code'] != null) otf('Code {0}', [o['code']]),
                        otf('Used {0} times', [o['used'] ?? 0]),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      action: '',
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(onPressed: () => _end(o), child: Text(ot('End offer'), style: const TextStyle(color: AppColors.error))),
                    ),
                  ],
                  if (ended.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(ot('ENDED'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: AppColors.textSecondary)),
                    const SizedBox(height: 8),
                    for (final o in ended)
                      OfferCoupon(
                        badge: PaymentService.pick(o, 'badge'),
                        title: PaymentService.pick(o, 'title'),
                        line: otf('Used {0} times', [o['used'] ?? 0]),
                        dim: true,
                        action: '',
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// New offer: kind, how much, when, who gets it, a preview and what last month says it costs.
class NewOfferScreen extends StatefulWidget {
  const NewOfferScreen({super.key, required this.courtId});
  final int courtId;

  @override
  State<NewOfferScreen> createState() => _NewOfferScreenState();
}

class _NewOfferScreenState extends State<NewOfferScreen> {
  final draft = OfferDraft();
  late final value = TextEditingController(text: '${draft.value}');
  late final maxOff = TextEditingController(text: '${draft.maxOff ?? ''}');
  final code = TextEditingController();
  Map? estimate;
  Timer? _wait;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    _estimate();
  }

  @override
  void dispose() {
    _wait?.cancel();
    value.dispose();
    maxOff.dispose();
    code.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 500), _estimate);
  }

  Future<void> _estimate() async {
    if (draft.problem() != null) return;
    try {
      final res = await Api().post('/places/${widget.courtId}/offers/estimate', data: draft.body());
      if (mounted) setState(() => estimate = res.data['estimate'] is Map ? res.data['estimate'] as Map : null);
    } catch (_) {
      if (mounted) setState(() => estimate = null);
    }
  }

  Future<void> _save() async {
    final problem = draft.problem();
    if (problem != null) {
      context.toastError(problem);
      return;
    }
    setState(() => saving = true);
    try {
      await Api().post('/places/${widget.courtId}/offers', data: draft.body());
      if (!mounted) return;
      context.toastSuccess(ot('Offer started'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not start the offer.')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.primary)),
      );

  Widget _chip(String label, bool on, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: on,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: AppColors.primary,
        backgroundColor: Colors.white,
        side: BorderSide(color: on ? AppColors.primary : AppColors.playerBorder),
        labelStyle: TextStyle(fontWeight: FontWeight.w700, color: on ? Colors.white : AppColors.primary),
      );

  InputDecoration _box(String? hint, {String? prefix, String? suffix}) => InputDecoration(
        hintText: hint,
        prefixText: prefix,
        suffixText: suffix,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.playerBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.playerBorder)),
      );

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final hours = [for (var h = 0; h <= 24; h++) h];
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(title: Text(ot('New offer'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          _label(ot('What kind?')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in offerKinds)
              _chip(offerKindLabel(k), d.kind == k, () {
                d.kind = k;
                d.value = switch (k) { 'percent' => 20, 'nth_free' => 6, 'first_visit' => 100, _ => 50 };
                value.text = '${d.value}';
                _changed();
              }),
          ]),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _label(d.kind == 'nth_free' ? ot('Which game is free?') : ot('How much')),
                  TextField(
                    controller: value,
                    keyboardType: TextInputType.number,
                    decoration: _box(null, prefix: d.kind == 'flat' || d.kind == 'first_visit' ? '₹ ' : null, suffix: d.kind == 'percent' ? '%' : (d.kind == 'nth_free' ? ot('th') : null)),
                    onChanged: (t) { d.value = int.tryParse(t) ?? 0; _changed(); },
                  ),
                ]),
              ),
              if (d.kind == 'percent') ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _label(ot('Up to')),
                    TextField(
                      controller: maxOff,
                      keyboardType: TextInputType.number,
                      decoration: _box(ot('No limit'), prefix: '₹ '),
                      onChanged: (t) { d.maxOff = int.tryParse(t); _changed(); },
                    ),
                  ]),
                ),
              ],
            ],
          ),
          _label(ot('When')),
          Row(children: [
            for (var i = 0; i < 7; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    final c = d.days.split('');
                    c[i] = c[i] == '1' ? '0' : '1';
                    d.days = c.join();
                    _changed();
                  },
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: d.days[i] == '1' ? AppColors.primary : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: d.days[i] == '1' ? AppColors.primary : AppColors.playerBorder),
                    ),
                    child: Text(ot(weekDays[i]), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: d.days[i] == '1' ? Colors.white : AppColors.primary)),
                  ),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _chip(ot('All day'), d.fromHour == null, () { d.fromHour = null; d.toHour = null; _changed(); }),
            const SizedBox(width: 8),
            _chip(ot('Some hours'), d.fromHour != null, () { d.fromHour ??= 17; d.toHour ??= 20; _changed(); }),
          ]),
          if (d.fromHour != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: d.fromHour,
                  decoration: _box(ot('From')),
                  items: [for (final h in hours.take(24)) DropdownMenuItem(value: h, child: Text(hourLabel(h)))],
                  onChanged: (h) { d.fromHour = h; _changed(); },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: d.toHour,
                  decoration: _box(ot('To')),
                  items: [for (final h in hours.skip(1)) DropdownMenuItem(value: h, child: Text(hourLabel(h)))],
                  onChanged: (h) { d.toHour = h; _changed(); },
                ),
              ),
            ]),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 365)), initialDate: now.add(const Duration(days: 30)));
              if (picked == null) return;
              d.endsOn = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
              _changed();
            },
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text(d.endsOn == null ? ot('Runs until you end it · set a last day') : otf('Last day {0}', [d.endsOn!])),
          ),
          if (d.kind != 'first_visit') ...[
            _label(ot('Who gets it')),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final a in offerAudiences) _chip(offerAudienceLabel(a), d.audience == a, () { d.audience = a; _changed(); }),
            ]),
            if (d.audience == 'code') ...[
              const SizedBox(height: 10),
              TextField(
                controller: code,
                textCapitalization: TextCapitalization.characters,
                decoration: _box(ot('Code, e.g. SMASH20')),
                onChanged: (t) { d.code = t; _changed(); },
              ),
            ],
          ],
          _label(ot('CUSTOMERS SEE')),
          OfferCoupon(badge: d.badge, title: d.title, line: d.line, action: ''),
          Text(ot("You give the discount; KoCourt's fee stays the same."),
              style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary)),
          if (estimateLine(estimate).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(estimateLine(estimate), style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary)),
            ),
          if (d.problem() != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(d.problem()!, style: const TextStyle(fontSize: 13, color: AppColors.error))),
          const SizedBox(height: 18),
          SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: saving ? null : _save,
              style: FilledButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: AppColors.primary, shape: const StadiumBorder()),
              child: Text(ot('Start offer'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
