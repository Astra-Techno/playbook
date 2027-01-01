import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../widgets/tab_status.dart';
import '../owner/owner_copy.dart';
import '../owner/venue_detail_screen.dart';
import 'member_import_screen.dart';
import 'onboarding_fields.dart';
import 'setup_summary_card.dart';

/// One venue setup. The executive answers the six questions here; the owner, on their own
/// phone, sees only the summary and one button. A self-service owner fills it in too.
class OnboardingCaseScreen extends StatefulWidget {
  final int caseId;
  const OnboardingCaseScreen({super.key, required this.caseId});

  @override
  State<OnboardingCaseScreen> createState() => _OnboardingCaseScreenState();
}

class _OnboardingCaseScreenState extends State<OnboardingCaseScreen> {
  SetupCase? _case;
  bool _loading = true;
  bool _confirming = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    SetupCase? loaded;
    try {
      final res = await Api().get('/onboarding/cases/${widget.caseId}');
      loaded = SetupCase.fromJson(asMap(res.data)['case']);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load this setup.'));
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (loaded != null) _case = loaded;
      _loading = false;
    });
  }

  /// Saves one step. On a stale revision the screen reloads and says why.
  Future<bool> _save(String step, dynamic value) async {
    final current = _case;
    if (current == null) return false;
    try {
      final res = await Api().put('/onboarding/cases/${current.id}', data: saveStepBody(revision: current.revision, step: step, value: value));
      final next = SetupCase.fromJson(asMap(res.data)['case']);
      if (!mounted) return true;
      setState(() => _case = next);
      context.toastSuccess(ot('Saved'));
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 409 && mounted) {
        context.toastWarning(ot('Someone else changed this setup. Showing the latest.'));
        await _load();
      }
      return false;
    }
  }

  Future<void> _confirm() async {
    final current = _case;
    if (current == null) return;
    setState(() => _confirming = true);
    try {
      final res = await Api().post('/onboarding/cases/${current.id}/accept', data: {'revision': current.revision});
      final courtId = asInt(asMap(res.data)['court_id']);
      if (!mounted) return;
      context.toastSuccess(ot('Your venue is set up. It stays private until you start taking bookings.'));
      if (courtId != null) {
        await Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => VenueDetailScreen(courtId: courtId, openedAsOwner: true)));
      }
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _confirming = false);
      if (e.response?.statusCode == 409) await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _case;
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(title: Text(c == null || c.venueName.isEmpty ? ot('Venue setup') : c.venueName, style: const TextStyle(fontWeight: FontWeight.w800))),
      body: _loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                  if (c != null) ..._body(c),
                ],
              ),
            ),
    );
  }

  List<Widget> _body(SetupCase c) {
    if (c.cancelled) {
      return [TabEmptyMessage(icon: Icons.block, title: ot('This setup was cancelled'), subtitle: ot('Ask the Reservd team if this is a mistake.'))];
    }
    if (c.accepted) {
      return [
        TabEmptyMessage(icon: Icons.check_circle_outline, title: ot('The owner has confirmed this venue'), subtitle: ot('Changes now happen on the venue screens.')),
        if (c.courtId != null && c.role == 'owner')
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: FilledButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VenueDetailScreen(courtId: c.courtId!, openedAsOwner: true))),
              child: Text(ot('Open the venue')),
            ),
          ),
      ];
    }
    final owner = c.role == 'owner';
    return [
      if (c.canEdit) ...[
        _stepTile(
          number: 1,
          title: ot('Venue'),
          done: '${c.venue['name'] ?? ''}'.trim().isNotEmpty,
          detail: [c.venue['name'], c.venue['location']].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
          onTap: () => _editVenue(c),
        ),
        _stepTile(
          number: 2,
          title: ot('Six questions'),
          done: c.schedule.isNotEmpty,
          detail: c.schedule.isEmpty ? ot('Sport, courts, hours, two prices, how players pay') : _scheduleLine(c.schedule),
          onTap: () => _editSchedule(c),
        ),
        _stepTile(
          number: 3,
          title: ot('Monthly plans'),
          done: c.plans.isNotEmpty,
          detail: c.plans.isEmpty ? ot('Skip if the venue has no members') : c.plans.map((p) => p['name']).join(', '),
          onTap: () => _editPlans(c),
        ),
        _stepTile(
          number: 4,
          title: ot('Members from the ledger'),
          done: asMap(c.summary['members']).isNotEmpty,
          detail: _membersLine(asMap(c.summary['members'])),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemberImportScreen(caseId: c.id))).then((_) => _load()),
        ),
        const SizedBox(height: 8),
      ],
      Text(owner ? ot('Check your venue') : ot('What the owner will see'), style: AppFonts.display(fontSize: 18, fontWeight: FontWeight.w900)),
      const SizedBox(height: 10),
      SetupSummaryCard(summary: c.summary, venueName: c.venueName),
      const SizedBox(height: 14),
      if (!c.canConfirm)
        for (final line in missingLines(c.missing))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('• ${ot(line)}', style: const TextStyle(fontSize: 15, color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
      if (owner && c.canConfirm) ...[
        Text(ot('If anything is wrong, tell the Reservd executive now. They fix it while you wait.'), style: TextStyle(fontSize: 15, color: AppColors.textSecondary, height: 1.4)),
        const SizedBox(height: 14),
        SizedBox(
          height: 56,
          child: FilledButton(
            onPressed: _confirming ? null : _confirm,
            child: Text(_confirming ? ot('Saving...') : ot('This is correct'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
        ),
      ],
      if (c.isExecutive) _handover(c),
    ];
  }

  Widget _handover(SetupCase c) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFFF1F8F3), borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ot('Hand over to the owner'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 6),
          Text(
            otf('Ask the owner to sign in to Reservd Partner on their own phone with {0}. Their phone shows this summary with one button.', [spokenPhone(c.ownerPhone)]),
            style: const TextStyle(fontSize: 15, height: 1.4),
          ),
        ],
      ),
    );
  }

  String _scheduleLine(Map<String, dynamic> s) {
    final sport = setupSports['${s['sport']}'] ?? '';
    return '${s['courts']} ${ot('courts')} · $sport · ${clockLabel('${s['open']}')}–${clockLabel('${s['close']}')} · ${inr(s['price_normal'])}/${inr(s['price_peak'])}';
  }

  String _membersLine(Map<String, dynamic> m) {
    if (m.isEmpty) return ot('Type them from a photo of the ledger. Skip if none.');
    return otf('{0} ready · {1} need a fix', [asInt(m['ready']) ?? 0, asInt(m['needs_fix']) ?? 0]);
  }

  Widget _stepTile({required int number, required String title, required bool done, required String detail, required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: done ? AppColors.secondary : AppColors.border,
                  child: done ? const Icon(Icons.check, size: 18, color: Colors.white) : Text('$number', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(detail, style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.3)),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Step 1: venue ─────────────────────────────────────────────────────────

  Future<void> _editVenue(SetupCase c) async {
    final v = c.venue;
    final name = TextEditingController(text: '${v['name'] ?? ''}');
    final address = TextEditingController(text: '${v['location'] ?? ''}');
    final landmark = TextEditingController(text: '${v['landmark'] ?? ''}');
    final phone = TextEditingController(text: '${v['contact_phone'] ?? ''}');
    var saving = false;
    await showAppSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FormGap(
          children: [
            Text(ot('Venue'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink)),
            AppTextField(controller: name, label: ot('Venue name'), maxLength: 120),
            AppTextField(controller: address, label: ot('Address'), maxLength: 255),
            AppTextField(controller: landmark, label: ot('Landmark (optional)'), maxLength: 160),
            AppTextField(
              controller: phone,
              label: ot('Venue phone for customers (optional)'),
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (name.text.trim().isEmpty) {
                        ctx.toastError(ot('Enter the venue name.'));
                        return;
                      }
                      setSheet(() => saving = true);
                      final ok = await _save('venue', {
                        ...v,
                        'name': name.text.trim(),
                        'location': address.text.trim(),
                        'landmark': landmark.text.trim(),
                        'contact_phone': phone.text.trim(),
                      });
                      if (ctx.mounted) {
                        if (ok) {
                          Navigator.pop(ctx, true);
                        } else {
                          setSheet(() => saving = false);
                        }
                      }
                    },
              child: Text(saving ? ot('Saving...') : ot('Save')),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    address.dispose();
    landmark.dispose();
    phone.dispose();
  }

  // ── Step 2: the six questions ─────────────────────────────────────────────

  Future<void> _editSchedule(SetupCase c) async {
    final a = SixAnswers.fromSchedule(c.schedule);
    final courts = TextEditingController(text: a.courts);
    final normal = TextEditingController(text: a.priceNormal);
    final peak = TextEditingController(text: a.pricePeak);
    var saving = false;
    await showAppSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FormGap(
          children: [
            Text(ot('Six questions'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink)),
            Text(ot('1. Sport'), style: const TextStyle(fontWeight: FontWeight.w700)),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in setupSports.entries)
                  ChoiceChip(label: Text(ot(e.value)), selected: a.sport == e.key, onSelected: (_) => setSheet(() => a.sport = e.key)),
              ],
            ),
            AppTextField(
              controller: courts,
              label: ot('2. How many courts?'),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            Text(ot('3. Opening and closing time'), style: const TextStyle(fontWeight: FontWeight.w700)),
            Row(
              children: [
                Expanded(child: _hourPicker(a.open, setupHours(), (v) => setSheet(() => a.open = v))),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('–')),
                Expanded(child: _hourPicker(a.close, setupHours(closing: true), (v) => setSheet(() => a.close = v))),
              ],
            ),
            AppTextField(
              controller: normal,
              label: ot('4. Normal price per hour (₹)'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            AppTextField(
              controller: peak,
              label: ot('5. Evening and weekend price per hour (₹)'),
              helperText: ot('Weekdays 5 PM to 9 PM and all weekend. Leave blank if it is the same.'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            Text(ot('6. How do players pay?'), style: const TextStyle(fontWeight: FontWeight.w700)),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'desk', label: Text(ot('Cash or UPI at the desk'))),
                ButtonSegment(value: 'desk_and_online', label: Text(ot('Also online later'))),
              ],
              selected: {a.collection},
              onSelectionChanged: (next) => setSheet(() => a.collection = next.first),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      a
                        ..courts = courts.text
                        ..priceNormal = normal.text
                        ..pricePeak = peak.text;
                      final problems = a.problems();
                      if (problems.isNotEmpty) {
                        ctx.toastError(ot(problems.first));
                        return;
                      }
                      setSheet(() => saving = true);
                      final ok = await _save('schedule', a.toStep());
                      if (ctx.mounted) {
                        if (ok) {
                          Navigator.pop(ctx, true);
                        } else {
                          setSheet(() => saving = false);
                        }
                      }
                    },
              child: Text(saving ? ot('Saving...') : ot('Save')),
            ),
          ],
        ),
      ),
    );
    courts.dispose();
    normal.dispose();
    peak.dispose();
  }

  Widget _hourPicker(String value, List<String> options, ValueChanged<String> onChanged) {
    return DropdownButtonFormField<String>(
      initialValue: options.contains(value) ? value : options.first,
      items: [for (final h in options) DropdownMenuItem(value: h, child: Text(ot(clockLabel(h))))],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  // ── Step 3: plans ─────────────────────────────────────────────────────────

  Future<void> _editPlans(SetupCase c) async {
    final plans = c.plans.map(PlanDraft.fromJson).toList();
    if (plans.isEmpty) plans.add(PlanDraft(clientId: 'plan-1'));
    var saving = false;
    await showAppSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FormGap(
          children: [
            Text(ot('What plans do you sell?'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink)),
            for (final p in plans)
              Row(
                key: ValueKey(p.clientId),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 4, child: TextFormField(initialValue: p.name, decoration: InputDecoration(labelText: ot('Plan name')), onChanged: (v) => p.name = v)),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      initialValue: p.days,
                      decoration: InputDecoration(labelText: ot('Days')),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (v) => p.days = v,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      initialValue: p.price,
                      decoration: InputDecoration(labelText: ot('Price ₹')),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (v) => p.price = v,
                    ),
                  ),
                  IconButton(
                    tooltip: ot('Remove'),
                    onPressed: () => setSheet(() => plans.remove(p)),
                    icon: Icon(Icons.close, size: 18, color: AppColors.textMuted),
                  ),
                ],
              ),
            TextButton.icon(
              onPressed: () => setSheet(() => plans.add(PlanDraft(clientId: nextPlanId(plans)))),
              icon: const Icon(AppIcons.plus, size: 16),
              label: Text(ot('Add a plan')),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setSheet(() => saving = true);
                      final ok = await _save('plans', plansStep(plans));
                      if (ctx.mounted) {
                        if (ok) {
                          Navigator.pop(ctx, true);
                        } else {
                          setSheet(() => saving = false);
                        }
                      }
                    },
              child: Text(saving ? ot('Saving...') : ot('Save')),
            ),
          ],
        ),
      ),
    );
  }
}
