import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'appointment_fields.dart';
import 'appointment_screens.dart';
import 'visit_fields.dart';
import 'class_fields.dart';
import 'class_screens.dart';
import 'licence_fields.dart';
import 'licence_screen.dart';
import 'owner_copy.dart';
import 'place_fields.dart';
import 'section_look.dart';

/// Setting up a hall, farm house or studio: what it is, its details and terms, its sessions
/// and their prices, and special-date rates (muhurtham days, seasons).
class PlaceSetupScreen extends StatefulWidget {
  final int courtId;
  /// The kind chosen while adding the business: shown as chosen until the owner saves.
  final String? initialCategory;
  const PlaceSetupScreen({super.key, required this.courtId, this.initialCategory});

  @override
  State<PlaceSetupScreen> createState() => _PlaceSetupScreenState();
}

class _PlaceSetupScreenState extends State<PlaceSetupScreen> {
  Map<String, dynamic>? _setup;
  String? _error;
  bool _saving = false;

  String? _category;
  String? _sector;
  bool _startApplied = false;
  final _capacity = TextEditingController();
  final _advance = TextEditingController();
  final _dueDays = TextEditingController();
  final _gstin = TextEditingController();
  final _eventsAtOnce = TextEditingController();
  final _priceFrom = TextEditingController();
  final _areaKm = TextEditingController();
  // A home service: urgent jobs today (how soon, the extra charge), and repeat visits it offers.
  bool _urgentOn = false;
  int _urgentMinutes = 90;
  final _urgentFee = TextEditingController();
  final Set<int> _repeat = {};
  final _atOnce = TextEditingController();
  String _open = '09:00';
  String _close = '20:00';
  final Set<int> _closedDays = {};
  int _menuCount = 0;
  // A clinic can give tokens by session instead of exact times.
  bool _tokensOn = false;
  final _tokenMinutes = TextEditingController(text: '10');
  final List<_TokenRow> _tokenRows = [];
  // Salons and the like: the people customers can pick, and minutes kept free after each customer.
  final List<({int? id, TextEditingController name})> _people = [];
  int _gap = 0;
  final Map<String, Object?> _details = {};
  final Map<String, TextEditingController> _numbers = {};
  bool _balanceOnline = false;
  bool _instant = false;
  bool _gst = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_capacity, _advance, _dueDays, _gstin, _eventsAtOnce, _priceFrom, _areaKm, _urgentFee, _atOnce, _tokenMinutes, ..._numbers.values]) {
      c.dispose();
    }
    for (final r in _tokenRows) {
      r.dispose();
    }
    for (final p in _people) {
      p.name.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/setup');
      if (!mounted) return;
      setState(() {
        _fill(Map<String, dynamic>.from(res.data as Map));
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: ot('Could not load the setup.')));
    }
  }

  void _fill(Map<String, dynamic> data) {
    _setup = data;
    final category = '${data['category']}';
    _category = categoryOf(data, category) != null ? category : null;
    final start = widget.initialCategory;
    if (!_startApplied && start != null && categoryOf(data, start) != null) {
      _startApplied = true;
      _category = start;
    }
    final p = data['profile'] is Map ? Map<String, dynamic>.from(data['profile']) : <String, dynamic>{};
    _capacity.text = p['capacity'] == null ? '' : '${p['capacity']}';
    // A venue with no saved details yet has no advance: start from 25%.
    final advance = p['advance_percent'];
    _advance.text = '${advance is num ? advance.round() : 25}';
    _dueDays.text = '${p['balance_due_days'] ?? 7}';
    _balanceOnline = p['balance_online'] == true;
    _instant = p['instant_booking'] == true;
    _details
      ..clear()
      ..addAll(p['details'] is Map ? Map<String, Object?>.from(p['details']) : {});
    for (final entry in _details.entries) {
      if (entry.value is num) _number(entry.key).text = '${entry.value}';
    }
    final gst = data['gst'] is Map ? data['gst'] as Map : const {};
    _gst = gst['registered'] == true;
    _gstin.text = '${gst['gstin'] ?? ''}';
    // A GST change waiting for the Reservd team shows as asked.
    final asked = data['pending_changes'] is Map && data['pending_changes']['changes'] is Map ? data['pending_changes']['changes'] as Map : const {};
    if (asked.containsKey('gst_registered')) _gst = asked['gst_registered'] == true;
    if (asked.containsKey('gstin')) _gstin.text = '${asked['gstin'] ?? ''}';
    final service = data['service'] is Map ? data['service'] as Map : const {};
    String text(Object? v) => v == null ? '' : '${v is num && v % 1 == 0 ? v.toInt() : v}';
    _eventsAtOnce.text = text(service['events_at_once'] ?? 1);
    _priceFrom.text = text(service['price_from']);
    _areaKm.text = text(service['area_km']);
    final appointment = data['appointment'] is Map ? data['appointment'] as Map : const {};
    _atOnce.text = text(appointment['at_once'] ?? 1);
    _open = '${appointment['open_time'] ?? '09:00'}';
    _close = '${appointment['close_time'] ?? '20:00'}';
    _closedDays
      ..clear()
      ..addAll([for (final d in (appointment['closed_days'] as List? ?? const [])) if (d is num) d.toInt()]);
    _menuCount = (appointment['menu'] as List? ?? const []).where((m) => m is Map && m['active'] == true).length;
    final tokens = appointment['tokens'];
    _tokensOn = tokens is Map;
    _tokenMinutes.text = tokens is Map ? '${tokens['minutes'] ?? 10}' : '10';
    for (final r in _tokenRows) {
      r.dispose();
    }
    for (final p in _people) {
      p.name.dispose();
    }
    _people
      ..clear()
      ..addAll([for (final p in peopleInputs(appointment['people'])) (id: p.id, name: TextEditingController(text: p.name))]);
    _gap = (appointment['gap_minutes'] as num?)?.toInt() ?? 0;
    _tokenRows
      ..clear()
      ..addAll([for (final i in tokenSessionInputs(tokens)) _TokenRow(i, ot)]);
    // A home service: the same hours and menu, with visits per window and how far it travels.
    final visit = data['visit'];
    if (visit is Map) {
      _atOnce.text = text(visit['per_window'] ?? 1);
      _open = '${visit['open_time'] ?? '09:00'}';
      _close = '${visit['close_time'] ?? '20:00'}';
      _closedDays
        ..clear()
        ..addAll([for (final d in (visit['closed_days'] as List? ?? const [])) if (d is num) d.toInt()]);
      _areaKm.text = text(visit['area_km'] ?? 10);
      final urgent = visit['urgent'];
      _urgentOn = urgent is Map;
      _urgentMinutes = urgent is Map ? (urgent['minutes'] as num?)?.toInt() ?? 90 : 90;
      _urgentFee.text = urgent is Map ? text(urgent['fee']) : '';
      _repeat
        ..clear()
        ..addAll([for (final m in (visit['repeat_months'] as List? ?? const [])) if (m is num) m.toInt()]);
      _menuCount = (visit['menu'] as List? ?? const []).where((m) => m is Map && m['active'] == true).length;
    }
    // A new home service starts at the usual travel distance, as picking its chip does.
    if (categoryOf(data, _category)?['model'] == 'visit' && _areaKm.text.trim().isEmpty) _areaKm.text = '10';
  }

  /// A salon, garage or similar, booked by time and paid at the shop.
  bool get _appointment => isAppointmentBusiness(_category) || categoryOf(_setup, _category)?['model'] == 'appointment';

  /// A home service (AC, plumbing, cleaning…), booked by arrival window and paid after the work.
  bool get _visit => isVisitBusiness(_category) || categoryOf(_setup, _category)?['model'] == 'visit';

  /// Tuition, music, dance and the like: batches with seats and a monthly fee.
  bool get _classes => isClassBusiness(_category) || categoryOf(_setup, _category)?['model'] == 'class';

  int get _openBatches => [
    for (final b in ((_setup?['classes'] as Map?)?['batches'] as List? ?? const []))
      if (b is Map && b['status'] == 'open') b,
  ].length;

  /// Booked by time from a menu: appointments and visits.
  bool get _byTime => _appointment || _visit;

  /// A business priced per job (caterer, photographer…) rather than a place by the session.
  bool get _service => isServiceBusiness(_category) || categoryOf(_setup, _category)?['model'] == 'quote';

  TextEditingController _number(String key) => _numbers.putIfAbsent(key, () => TextEditingController());

  Future<void> _save() async {
    if (_category == null) {
      context.toastError(ot('Choose what kind of place this is'));
      return;
    }
    final fields = detailFields(categoryOf(_setup, _category));
    for (final f in fields) {
      if (f['type'] == 'number') _details['${f['key']}'] = _number('${f['key']}').text.trim();
    }
    final tokens = tokenSetupFields(on: _tokensOn, minutes: _tokenMinutes.text, sessions: [for (final r in _tokenRows) r.input]);
    if (tokenKinds.contains(_category) && tokens.error != null) {
      context.toastError(ot(tokens.error!));
      return;
    }
    final people = peopleFields([for (final p in _people) (id: p.id, name: p.name.text)]);
    final care = visitCareFields(urgentOn: _urgentOn, minutes: _urgentMinutes, fee: _urgentFee.text, repeatMonths: _repeat);
    if (_visit && care.error != null) {
      context.toastError(ot(care.error!));
      return;
    }
    if (_appointment && people.error != null) {
      context.toastError(ot(people.error!));
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await Api().put(
        '/places/${widget.courtId}/setup',
        data: setupBody(
          category: _category!,
          capacity: _capacity.text,
          details: _details,
          fields: fields,
          advancePercent: _advance.text,
          balanceDueDays: _dueDays.text,
          balanceOnline: _balanceOnline,
          instantBooking: _instant,
          gstRegistered: _gst,
          gstin: _gstin.text,
          service: _service,
          eventsAtOnce: _eventsAtOnce.text,
          priceFrom: _priceFrom.text,
          areaKm: _areaKm.text,
          appointment: _appointment
              ? {
                  ...appointmentSetupFields(atOnce: _atOnce.text, openTime: _open, closeTime: _close, closedDays: _closedDays),
                  if (tokenKinds.contains(_category)) 'tokens': tokens.body,
                  if (!(tokenKinds.contains(_category) && _tokensOn)) 'people': people.body,
                  if (!(tokenKinds.contains(_category) && _tokensOn)) 'gap_minutes': _gap,
                }
              : null,
          visit: _visit
              ? {
                  ...visitSetupFields(perWindow: _atOnce.text, openTime: _open, closeTime: _close, closedDays: _closedDays, areaKm: _areaKm.text),
                  ...?care.body,
                }
              : null,
        ),
      );
      if (!mounted) return;
      setState(() => _fill(Map<String, dynamic>.from(res.data as Map)));
      context.toastSuccess(ot('Saved.'));
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not save.')));
    }
    if (mounted) setState(() => _saving = false);
  }

  /// For a sports venue set up as a hall, farm house or studio by mistake.
  Future<void> _backToHourly() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ot('Go back to hourly bookings?')),
        content: Text(ot('Players will book this venue by the hour again. Your sessions and prices are kept.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ot('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ot('Go back'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await Api().put('/places/${widget.courtId}/setup', data: hourlyAgainBody);
      if (!mounted) return;
      context.toastSuccess(ot('Saved.'));
      Navigator.pop(context);
      return;
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not save.')));
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_service || _byTime || _classes ? ot('Business setup') : ot('Place setup'))),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : _setup == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  _readiness(),
                  _section(ot('What kind of business is it?')),
                  _kinds(),
                  if (_category != null) ...[
                    const SizedBox(height: 12),
                    _detailsForm(),
                    if (_service) ...[_section(ot('How you work')), _serviceForm()],
                    if (_byTime) ...[_section(ot('How you work')), _appointmentForm()],
                    // Appointments are paid at the shop and visits after the work: no advance, balance or GST here.
                    // Classes too: the fee is paid at the class each month.
                    if (!_byTime && !_classes) ...[
                      _section(ot('Advance and balance')),
                      _terms(),
                      _section(ot('GST')),
                      _gstCard(),
                      _gstNote(),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? ot('Saving…') : (_classes ? ot('Save details') : (_byTime ? ot('Save details and hours') : ot('Save details and terms')))),
                    ),
                    if ((_appointment && _setup!['appointment'] != null) || (_visit && _setup!['visit'] != null)) ...[
                      _section(_visit ? ot('Menu of jobs') : ot('Menu of services')),
                      _menuCard(),
                    ],
                    if (_classes && _setup!['classes'] != null) ...[_section(ot('Batches')), _batchesCard()],
                    // Electricians, pest control and health care: hidden until Reservd checks the licence.
                    if (_setup!['licence'] is Map) ...[_section(ot('Licence')), _licenceCard()],
                    if (_setup!['profile'] != null && !_service && !_byTime && !_classes) ...[
                      _section(ot('Sessions and prices')),
                      _sessions(),
                      _section(ot('Special-date rates')),
                      _rates(),
                    ],
                  ],
                  if (isSessionPlace(_setup!['category'])) ...[
                    const SizedBox(height: 24),
                    TextButton(onPressed: _saving ? null : _backToHourly, child: Text(ot('Go back to hourly bookings'))),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _readiness() {
    final missing = missingSteps(_setup);
    final ready = missing.isEmpty;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ready ? AppColors.secondary.withValues(alpha: 0.08) : AppColors.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ready ? Icons.check_circle_outline : Icons.info_outline, color: ready ? AppColors.secondary : AppColors.accentDark),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ready
                      ? (_classes ? ot('Students can join your batches') : _visit ? ot('Customers can book visits') : (_appointment ? ot('Customers can book appointments') : ot('Customers can send enquiries')))
                      : ot('Before customers can book'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                if (ready && _classes)
                  Text(
                    ot('They pick a batch and join for a student. The fee is paid at the class each month.'),
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  )
                else if (ready && _visit)
                  Text(
                    ot('They pick a job, a day and an arrival window, give their address, and pay after the work.'),
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  )
                else if (ready && _appointment)
                  Text(
                    ot('They pick a service and a time, and pay you at the shop.'),
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  )
                else if (ready)
                  Text(
                    _instant
                        ? ot('Instant booking is on: customers can also pay the listed price straight away.')
                        : ot('You agree the price with each customer, then send a quote.'),
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  )
                else
                  for (final step in missing) Text('• ${ot(step)}', style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String label) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  String _label(Map c) => ownerLanguage.value == 'ta' && (c['label_ta'] ?? '') != '' ? '${c['label_ta']}' : '${c['label']}';

  /// Every kind this setup serves, in the server's order.
  List<Map<String, dynamic>> get _allKinds => [
        ...sessionCategories(_setup),
        ...serviceCategories(_setup),
        ...appointmentCategories(_setup),
        ...visitCategories(_setup),
        ...classCategories(_setup),
      ];

  String _sectorLabel(Map c) =>
      ownerLanguage.value == 'ta' && '${c['sector_label_ta'] ?? ''}' != '' ? '${c['sector_label_ta']}' : '${c['sector_label'] ?? ''}';

  void _pickKind(Map<String, dynamic> c) => setState(() {
        if (_category != c['key']) _details.clear();
        _category = '${c['key']}';
        // A new home service starts at the usual travel distance, as the server does.
        if (c['model'] == 'visit' && _areaKm.text.trim().isEmpty) _areaKm.text = '10';
      });

  /// Category, then sub category, in the colours customers see. Once the business is sent for
  /// review or listed, its type is fixed: only the Reservd team changes it.
  Widget _kinds() {
    final kinds = _allKinds;
    final current = categoryOf(_setup, _category);
    if (_setup?['type_locked'] == true && current != null) {
      final sector = '${current['sector'] ?? ''}';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fixedKind(ot('Category'), SectionOption(section: sector, label: _sectorLabel(current))),
          _fixedKind(ot('Sub category'), SectionOption(section: sector, label: _label(current), icon: kindIcon(current['icon'], sector))),
          Row(
            children: [
              Icon(Icons.lock_outline, size: 14, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(ot('Your business type is set. To change it, contact the Reservd team.'),
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ),
            ],
          ),
        ],
      );
    }
    final sectors = <String, String>{};
    for (final c in kinds) {
      sectors.putIfAbsent('${c['sector']}', () => _sectorLabel(c));
    }
    _sector ??= current == null ? null : '${current['sector']}';
    final subKinds = [for (final c in kinds) if ('${c['sector']}' == _sector) c];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _kindDropdown(
          key: const ValueKey('setup-sector'),
          label: ot('Category'),
          hint: ot('Choose a category'),
          value: sectors.containsKey(_sector) ? _sector : null,
          items: [for (final e in sectors.entries) DropdownMenuItem(value: e.key, child: SectionOption(section: e.key, label: e.value))],
          onChanged: (v) => setState(() {
            if (v == _sector) return;
            _sector = v;
            _category = null;
            _details.clear();
          }),
        ),
        if (subKinds.isNotEmpty)
          _kindDropdown(
            key: ValueKey('setup-sub-$_sector'),
            label: ot('Sub category'),
            hint: ot('Choose a sub category'),
            value: subKinds.any((c) => c['key'] == _category) ? _category : null,
            items: [
              for (final c in subKinds)
                DropdownMenuItem(
                  value: '${c['key']}',
                  child: SectionOption(section: '${c['sector']}', label: _label(c), icon: kindIcon(c['icon'], '${c['sector']}')),
                ),
            ],
            onChanged: (v) => _pickKind(subKinds.firstWhere((c) => c['key'] == v)),
          ),
        Text(ot('Choose carefully: once your business is sent for review, the type cannot be changed.'),
            style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
      ],
    );
  }

  Widget _kindDropdown({Key? key, required String label, required String hint, required String? value, required List<DropdownMenuItem<String>> items, required ValueChanged<String?> onChanged}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: key,
          initialValue: value,
          isExpanded: true,
          itemHeight: 56,
          menuMaxHeight: 460,
          borderRadius: BorderRadius.circular(14),
          items: items,
          onChanged: onChanged,
          hint: Text(hint),
          decoration: InputDecoration(labelText: label),
        ),
      );

  Widget _fixedKind(String label, Widget value) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InputDecorator(decoration: InputDecoration(labelText: label, enabled: false), child: value),
      );

  bool get _gstWaiting {
    final changes = _setup?['pending_changes'] is Map ? (_setup!['pending_changes'] as Map)['changes'] : null;
    return changes is Map && (changes.containsKey('gst_registered') || changes.containsKey('gstin'));
  }

  Widget _gstNote() {
    if (!_gstWaiting && _setup?['type_locked'] != true) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: _gstWaiting
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_top_rounded, size: 16, color: Color(0xFFB45309)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(ot('GST change waiting for Reservd approval'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary))),
                ],
              ),
            )
          : Text(ot('Once listed, GST changes are checked by the Reservd team.'), style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
    );
  }

  Widget _licenceCard() {
    final licence = _setup!['licence'] as Map;
    final state = '${licence['state']}';
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(licenceCleared(licence) ? Icons.verified_outlined : Icons.badge_outlined, color: licenceCleared(licence) ? AppColors.secondary : null),
        title: Text(ot(licenceTitle(state))),
        subtitle: Text(otf(licenceLine(licence), [licenceUntil(licence)])),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => LicenceScreen(courtId: widget.courtId)));
          if (mounted) _load();
        },
      ),
    );
  }

  Widget _batchesCard() {
    final n = _openBatches;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.groups_outlined),
        title: Text(n == 0 ? ot('No batches yet') : (n == 1 ? ot('1 batch taking students') : otf('{0} batches taking students', ['$n']))),
        subtitle: Text(ot('Each with its days, time, seats and monthly fee.')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => ClassBatchesScreen(courtId: widget.courtId)));
          if (mounted) _load();
        },
      ),
    );
  }

  /// "9:00 AM" for "09:00".
  String _clockOf(String hhmm) {
    final parts = hhmm.split(':');
    return clock(DateTime(2000, 1, 1, int.tryParse(parts[0]) ?? 0, int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0));
  }

  Future<void> _pickTime(bool open) async {
    final parts = (open ? _open : _close).split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.tryParse(parts[0]) ?? 9, minute: int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0),
    );
    if (picked == null || !mounted) return;
    final v = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() => open ? _open = v : _close = v);
  }

  Widget _appointmentForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_visit || _people.isEmpty) AppTextField(
          controller: _atOnce,
          label: _visit ? ot('Visits you can make in each window') : ot('Customers you serve at once'),
          helperText: _visit
              ? ot('Customers pick a two-hour arrival window. With 2 people or teams working, two visits can be booked in each.')
              : ot('Chairs, bays or people working. With 2, two customers can be booked at the same time.'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        if (_visit) ...[
          const SizedBox(height: 10),
          AppTextField(
            controller: _areaKm,
            label: ot('How far you travel (km)'),
            helperText: ot('From your location on the map. Customers further away cannot book. 1 to 50 km.'),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          ..._visitCareForm(),
        ],
        const SizedBox(height: 12),
        Text(_visit ? ot('Working hours') : ot('Opening hours'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => _pickTime(true), child: Text('${ot('Opens')} ${_clockOf(_open)}')),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(onPressed: () => _pickTime(false), child: Text('${ot('Closes')} ${_clockOf(_close)}')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(ot('Closed every week on'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var d = 0; d < 7; d++)
              ChoiceChip(
                label: Text(ot(weekdayNames[d])),
                selected: _closedDays.contains(d),
                onSelected: (on) => setState(() => on ? _closedDays.add(d) : _closedDays.remove(d)),
              ),
          ],
        ),
        if (!_visit && tokenKinds.contains(_category)) ..._tokenForm(),
        if (!_visit && !(tokenKinds.contains(_category) && _tokensOn)) ..._peopleForm(),
      ],
    );
  }

  /// Tokens: patients take a number in a session, with an estimated time, instead of an exact time.
  List<Widget> _tokenForm() => [
    const SizedBox(height: 12),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _tokensOn,
      onChanged: (v) => setState(() => _tokensOn = v),
      title: Text(ot('Give tokens instead of times'), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(ot('Patients take a token number for a session and see an estimated time. You call them in order.')),
    ),
    if (_tokensOn) ...[
      AppTextField(
        controller: _tokenMinutes,
        label: ot('Minutes per patient'),
        helperText: ot('Used for the estimated time: token 5 with 10 minutes is about 40 minutes after the start.'),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      ),
      const SizedBox(height: 10),
      for (final r in _tokenRows)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: r.name, label: ot('Session'))),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 96,
                      child: AppTextField(controller: r.limit, label: ot('Tokens'), keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly]),
                    ),
                    IconButton(
                      tooltip: ot('Remove'),
                      onPressed: _tokenRows.length < 2 ? null : () => setState(() => _tokenRows.remove(r..dispose())),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: OutlinedButton(onPressed: () => _pickTokenTime(r, true), child: Text('${ot('Starts')} ${_clockOf(r.start)}'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => _pickTokenTime(r, false), child: Text('${ot('Ends')} ${_clockOf(r.end)}'))),
                  ],
                ),
              ],
            ),
          ),
        ),
      if (_tokenRows.length < 3)
        TextButton.icon(
          onPressed: () => setState(() => _tokenRows.add(_TokenRow((name: '', start: '14:00', end: '16:00', limit: '20'), ot))),
          icon: const Icon(Icons.add_rounded),
          label: Text(ot('Add a session')),
        ),
    ],
  ];

  /// Urgent jobs today, and repeat visits every 3 or 6 months.
  List<Widget> _visitCareForm() => [
    const SizedBox(height: 8),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(ot('Take urgent jobs today')),
      subtitle: Text(ot('Customers can ask for a visit as soon as possible, while you are open.')),
      value: _urgentOn,
      onChanged: (v) => setState(() => _urgentOn = v),
    ),
    if (_urgentOn) ...[
      Text(ot('You arrive within'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        children: [
          for (final m in urgentMinuteChoices)
            ChoiceChip(label: Text(durationWord(m)), selected: _urgentMinutes == m, onSelected: (_) => setState(() => _urgentMinutes = m)),
        ],
      ),
      const SizedBox(height: 8),
      AppTextField(
        controller: _urgentFee,
        label: ot('Urgent charge (₹)'),
        helperText: ot('Added to the bill. 0 for none, up to ₹2000.'),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      ),
    ],
    const SizedBox(height: 8),
    Text(ot('Repeat visits'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
    const SizedBox(height: 6),
    Wrap(
      spacing: 6,
      children: [
        for (final m in repeatChoices)
          FilterChip(
            label: Text(otf('Every {0} months', ['$m'])),
            selected: _repeat.contains(m),
            onSelected: (on) => setState(() => on ? _repeat.add(m) : _repeat.remove(m)),
          ),
      ],
    ),
    const SizedBox(height: 4),
    Text(ot('For RO or pest control: customers are reminded a week before the next visit is due.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
  ];

  /// Who takes bookings (customers pick one, or anyone free), and a gap after each customer.
  List<Widget> _peopleForm() => [
    const SizedBox(height: 16),
    Text(ot('Who takes bookings?'), style: const TextStyle(fontWeight: FontWeight.w700)),
    const SizedBox(height: 2),
    Text(
      _people.isEmpty
          ? ot('Optional. Add the people who serve customers, and customers can pick one or anyone free.')
          : ot('Each person serves one customer at a time, so this sets how many can book at once.'),
      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
    ),
    const SizedBox(height: 6),
    for (final p in _people)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Expanded(child: AppTextField(controller: p.name, label: ot('Name'), maxLength: 40)),
            IconButton(
              tooltip: ot('Remove'),
              onPressed: () => setState(() => _people.remove(p..name.dispose())),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
      ),
    if (_people.length < 10)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => _people.add((id: null, name: TextEditingController()))),
          icon: const Icon(Icons.person_add_alt_rounded),
          label: Text(ot('Add a person')),
        ),
      ),
    const SizedBox(height: 12),
    Text(ot('Gap between customers'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
    const SizedBox(height: 6),
    Wrap(
      spacing: 6,
      children: [
        for (final g in gapChoices)
          ChoiceChip(
            label: Text(g == 0 ? ot('None') : otf('{0} min', ['$g'])),
            selected: _gap == g,
            onSelected: (_) => setState(() => _gap = g),
          ),
      ],
    ),
    const SizedBox(height: 4),
    Text(ot('Kept free after each customer, for cleaning or setting up.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
  ];

  Future<void> _pickTokenTime(_TokenRow r, bool start) async {
    final parts = (start ? r.start : r.end).split(':');
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.tryParse(parts[0]) ?? 9, minute: int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0));
    if (picked == null || !mounted) return;
    final v = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() => start ? r.start = v : r.end = v);
  }

  Widget _menuCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.list_alt_rounded),
        title: Text(
          _menuCount == 0 ? (_visit ? ot('No jobs yet') : ot('No services yet')) : otf(_visit ? '{0} jobs shown' : '{0} services shown', ['$_menuCount']),
        ),
        subtitle: Text(ot('Each with its time and price. Customers pick from these.')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => AppointmentMenuScreen(courtId: widget.courtId, kind: _category)));
          if (mounted) _load();
        },
      ),
    );
  }

  Widget _serviceForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          controller: _eventsAtOnce,
          label: ot('Events you can cover at the same time'),
          helperText: ot('With 2, you can take a lunch and a dinner, and one more at the same time as each.'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        const SizedBox(height: 10),
        AppTextField(
          controller: _priceFrom,
          label: ot('Prices from (₹)'),
          helperText: ot('Shown as “from ₹250”. Leave blank to show no price.'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        const SizedBox(height: 10),
        AppTextField(
          controller: _areaKm,
          label: ot('How far you travel (km)'),
          helperText: ot('Families further away do not see you. Leave blank to show to everyone.'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
      ],
    );
  }

  Widget _detailsForm() {
    final category = categoryOf(_setup, _category);
    final fields = detailFields(category);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Appointments and visits count customers at once, and each class batch has its own seats.
        if (!_byTime && !_classes)
        AppTextField(
          controller: _capacity,
          label: ot('${category?['capacity_label'] ?? 'Capacity'}'),
          hint: ot('How many people'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        for (final f in fields) ...[
          const SizedBox(height: 10),
          if (f['type'] == 'bool')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(ot('${f['label']}')),
              value: _details['${f['key']}'] == true,
              onChanged: (v) => setState(() => _details['${f['key']}'] = v),
            )
          else if (f['type'] == 'number')
            AppTextField(
              controller: _number('${f['key']}'),
              label: ot('${f['label']}'),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            )
          else ...[
            Text(ot('${f['label']}'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final o in (f['options'] as List? ?? const []))
                  ChoiceChip(
                    label: Text(ot(optionWord('$o'))),
                    selected: _details['${f['key']}'] == o,
                    onSelected: (_) => setState(() => _details['${f['key']}'] = '$o'),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _terms() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          controller: _advance,
          label: ot('Advance (%)'),
          helperText: ot('Paid when booking'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        const SizedBox(height: 10),
        AppTextField(
          controller: _dueDays,
          label: ot('Balance due (days before)'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(ot('Customers can pay the balance in the app')),
          subtitle: Text(_service ? ot('Off: they pay you the balance in person, and you record it.') : ot('Off: they pay the balance at the venue, and you record it.')),
          value: _balanceOnline,
          onChanged: (v) => setState(() => _balanceOnline = v),
        ),
        if (!_service)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(ot('Instant booking')),
            subtitle: Text(ot('Off: customers send an enquiry and you quote a price. On: they can also pay the listed price.')),
            value: _instant,
            onChanged: (v) => setState(() => _instant = v),
          ),
      ],
    );
  }

  Widget _gstCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(ot('Registered for GST')),
          subtitle: Text(ot('Customers’ receipts show your GSTIN and the GST.')),
          value: _gst,
          onChanged: (v) => setState(() => _gst = v),
        ),
        if (_gst)
          AppTextField(
            controller: _gstin,
            label: ot('GSTIN'),
            hint: '33AAAAA0000A1Z9',
            maxLength: 15,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9A-Za-z]')), _Upper()],
          ),
      ],
    );
  }

  // ── Sessions ─────────────────────────────────────────────────────────────

  List<Map<String, dynamic>> get _sessionRows => [
    for (final s in (_setup?['sessions'] as List? ?? const []))
      if (s is Map) Map<String, dynamic>.from(s),
  ];

  Widget _sessions() {
    final rows = _sessionRows.where((s) => s['active'] == true).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isEmpty)
          Text(ot('Add the sessions you rent, such as Morning 6 AM – 3 PM and Evening 4 PM – 1 AM.'), style: const TextStyle(color: AppColors.textSecondary)),
        for (final s in rows)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(sessionHours(s, nextDay: ot('next day'), dayBefore: ot('day before'))),
              trailing: Text(inr(s['price']), style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => _editSession(s),
            ),
          ),
        OutlinedButton.icon(onPressed: () => _editSession(null), icon: const Icon(Icons.add), label: Text(ot('Add a session'))),
        // Weddings run from the reception the evening before to the muhurtham: one ready-made session.
        if (weddingHallKinds.contains(_category) && !rows.any(startsDayBefore)) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _editSession(null, preset: weddingPackage(name: ot('Wedding (reception + muhurtham)'))),
            icon: const Icon(Icons.favorite_border),
            label: Text(ot('Add a wedding package')),
          ),
        ],
      ],
    );
  }

  Future<void> _editSession(Map<String, dynamic>? s, {Map<String, dynamic>? preset}) async {
    final changed = await showAppSheet<bool>(
      context: context,
      builder: (_) => _SessionSheet(
        courtId: widget.courtId,
        session: s,
        preset: preset,
        spaces: [
          for (final x in (_setup?['spaces'] as List? ?? const []))
            if (x is Map) Map<String, dynamic>.from(x),
        ],
      ),
    );
    if (changed == true) _load();
  }

  // ── Rates ────────────────────────────────────────────────────────────────

  Widget _rates() {
    final rows = [
      for (final r in (_setup?['rates'] as List? ?? const []))
        if (r is Map) Map<String, dynamic>.from(r),
    ];
    final names = {for (final s in _sessionRows) s['id']: '${s['name']}'};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          ot('Charge more on muhurtham days, or less in a quiet season. Dates without a rate use the session price.'),
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        for (final r in rows)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                r['label'] ?? (r['date_from'] == r['date_to'] ? '${r['date_from']}' : '${r['date_from']} – ${r['date_to']}'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  if (r['label'] != null) r['date_from'] == r['date_to'] ? '${r['date_from']}' : '${r['date_from']} – ${r['date_to']}',
                  r['session_id'] == null ? ot('All sessions') : (names[r['session_id']] ?? ''),
                ].join(' · '),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(otf(rateTemplate(r).$1, rateTemplate(r).$2), style: const TextStyle(fontWeight: FontWeight.w700)),
                  IconButton(tooltip: ot('Remove'), icon: const Icon(Icons.delete_outline), onPressed: () => _removeRate(r)),
                ],
              ),
            ),
          ),
        OutlinedButton.icon(onPressed: _addRate, icon: const Icon(Icons.add), label: Text(ot('Add a special-date rate'))),
      ],
    );
  }

  Future<void> _addRate() async {
    final changed = await showAppSheet<bool>(
      context: context,
      builder: (_) => _RateSheet(courtId: widget.courtId, sessions: _sessionRows.where((s) => s['active'] == true).toList()),
    );
    if (changed == true) _load();
  }

  Future<void> _removeRate(Map<String, dynamic> r) async {
    try {
      await Api().delete('/places/${widget.courtId}/rates/${r['id']}');
      if (mounted) context.toastSuccess(ot('Rate removed.'));
      _load();
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not remove the rate.')));
    }
  }
}

class _Upper extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) => newValue.copyWith(text: newValue.text.toUpperCase());
}

class _SessionSheet extends StatefulWidget {
  final int courtId;
  final Map<String, dynamic>? session;
  final Map<String, dynamic>? preset; // a new session filled in, such as a wedding package
  final List<Map<String, dynamic>> spaces;
  const _SessionSheet({required this.courtId, required this.session, required this.spaces, this.preset});

  @override
  State<_SessionSheet> createState() => _SessionSheetState();
}

class _SessionSheetState extends State<_SessionSheet> {
  late final Map _from = widget.session ?? widget.preset ?? const {};
  late final _name = TextEditingController(text: '${_from['name'] ?? ''}');
  late final _start = TextEditingController(text: '${_from['start_time'] ?? ''}');
  late final _end = TextEditingController(text: '${_from['end_time'] ?? ''}');
  late bool _dayBefore = startsDayBefore(_from);
  late final _price = TextEditingController(text: widget.session == null ? '' : '${(widget.session!['price'] as num).round()}');
  late int? _space = widget.session?['sub_court_id'] as int?;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _start, _end, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final start = cleanClock(_start.text);
    final end = cleanClock(_end.text);
    if (start == null || end == null) {
      context.toastError(ot('Enter the times as 06:00 or 16:30'));
      return;
    }
    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(),
      'start_time': start,
      'end_time': end,
      'ends_next_day': !_dayBefore && endsNextDay(start, end),
      'starts_day_before': _dayBefore,
      'price': num.tryParse(_price.text.trim()),
      'sub_court_id': _space,
    };
    try {
      if (widget.session == null) {
        await Api().post('/places/${widget.courtId}/sessions', data: body);
      } else {
        await Api().put('/places/${widget.courtId}/sessions/${widget.session!['id']}', data: body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not save the session.')));
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      await Api().delete('/places/${widget.courtId}/sessions/${widget.session!['id']}');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not remove the session.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final start = cleanClock(_start.text);
    final end = cleanClock(_end.text);
    return FormSheet(
      title: widget.session == null ? ot('Add a session') : ot('Edit session'),
      subtitle: ot('A session ending at or before its start time runs past midnight.'),
      submitLabel: ot('Save'),
      cancelLabel: ot('Cancel'),
      onSubmit: _busy ? null : _save,
      children: [
        AppTextField(controller: _name, label: ot('Name'), hint: ot('Morning, Evening, Full day')),
        Row(
          children: [
            Expanded(
              child: AppTextField(
                controller: _start,
                label: ot('Starts'),
                hint: '06:00',
                keyboardType: TextInputType.datetime,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppTextField(controller: _end, label: ot('Ends'), hint: '15:00', keyboardType: TextInputType.datetime, onChanged: (_) => setState(() {})),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _dayBefore,
          onChanged: (v) => setState(() => _dayBefore = v),
          title: Text(ot('Starts the day before')),
          subtitle: Text(ot('For a wedding: the reception the evening before, the muhurtham on the date booked.')),
        ),
        if (_dayBefore && start != null && end != null)
          Text(
            otf('Starts at {0} the day before and ends at {1} on the date booked. Prices for that date apply.', [
              hour12(start),
              hour12(end),
            ]),
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          )
        else if (start != null && end != null && endsNextDay(start, end))
          Text(ot('Ends the next day'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        AppTextField(controller: _price, label: ot('Price (₹)'), keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly]),
        if (widget.spaces.length > 1)
          DropdownButtonFormField<int?>(
            initialValue: _space,
            decoration: InputDecoration(labelText: ot('Space')),
            items: [
              DropdownMenuItem(value: null, child: Text(ot('Every space'))),
              for (final s in widget.spaces) DropdownMenuItem(value: s['id'] as int, child: Text('${s['name']}')),
            ],
            onChanged: (v) => setState(() => _space = v),
          ),
        if (widget.session != null)
          TextButton.icon(
            onPressed: _busy ? null : _remove,
            icon: const Icon(Icons.delete_outline, color: AppColors.error),
            label: Text(ot('Stop offering this session'), style: const TextStyle(color: AppColors.error)),
          ),
      ],
    );
  }
}

class _RateSheet extends StatefulWidget {
  final int courtId;
  final List<Map<String, dynamic>> sessions;
  const _RateSheet({required this.courtId, required this.sessions});

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  final _label = TextEditingController();
  final _value = TextEditingController();
  DateTime? _from;
  DateTime? _to;
  int? _session;
  bool _percent = false;
  bool _cheaper = false;
  bool _busy = false;

  @override
  void dispose() {
    _label.dispose();
    _value.dispose();
    super.dispose();
  }

  String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pick(bool from) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 3),
      initialDate: (from ? _from : _to) ?? _from ?? now,
    );
    if (d != null) setState(() => from ? _from = d : _to = d);
  }

  Future<void> _save() async {
    final v = num.tryParse(_value.text.trim());
    if (_from == null || v == null || v <= 0) {
      context.toastError(ot('Choose the date and enter the price'));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api().post(
        '/places/${widget.courtId}/rates',
        data: {
          'date_from': _ymd(_from!),
          'date_to': _ymd(_to ?? _from!),
          'session_id': _session,
          if (_percent) 'percent': _cheaper ? -v : v else 'price': v,
          'label': _label.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not add the rate.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: ot('Add a special-date rate'),
      submitLabel: ot('Save'),
      cancelLabel: ot('Cancel'),
      onSubmit: _busy ? null : _save,
      children: [
        AppTextField(controller: _label, label: ot('Name (optional)'), hint: ot('Muhurtham, Aadi month')),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => _pick(true), child: Text(_from == null ? ot('From date') : otShortDate(_from!))),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(onPressed: () => _pick(false), child: Text(_to == null ? ot('To date (optional)') : otShortDate(_to!))),
            ),
          ],
        ),
        DropdownButtonFormField<int?>(
          initialValue: _session,
          decoration: InputDecoration(labelText: ot('Sessions')),
          items: [
            DropdownMenuItem(value: null, child: Text(ot('All sessions'))),
            for (final s in widget.sessions) DropdownMenuItem(value: s['id'] as int, child: Text('${s['name']}')),
          ],
          onChanged: (v) => setState(() => _session = v),
        ),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(ot('Fixed price'))),
            ButtonSegment(value: true, label: Text(ot('Percentage'))),
          ],
          selected: {_percent},
          onSelectionChanged: (s) => setState(() => _percent = s.first),
        ),
        if (_percent)
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(ot('More'))),
              ButtonSegment(value: true, label: Text(ot('Less'))),
            ],
            selected: {_cheaper},
            onSelectionChanged: (s) => setState(() => _cheaper = s.first),
          ),
        AppTextField(
          controller: _value,
          label: _percent ? ot('Percentage') : ot('Price (₹)'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
      ],
    );
  }
}

/// One token session being edited in Business setup.
class _TokenRow {
  _TokenRow(TokenSessionInput i, String Function(String) t)
      : name = TextEditingController(text: t(i.name)),
        limit = TextEditingController(text: i.limit),
        start = i.start,
        end = i.end;
  final TextEditingController name;
  final TextEditingController limit;
  String start;
  String end;
  TokenSessionInput get input => (name: name.text, start: start, end: end, limit: limit.text);
  void dispose() {
    name.dispose();
    limit.dispose();
  }
}

