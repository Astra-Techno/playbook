import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';

import '../../widgets/tab_status.dart';
import '../owner/owner_copy.dart';
import 'onboarding_case_screen.dart';
import 'onboarding_fields.dart';
import '../help/help_screen.dart';

/// The executive's venue setups: open ones first, and a button to start a new one.
class OnboardingCasesScreen extends StatefulWidget {
  const OnboardingCasesScreen({super.key});

  @override
  State<OnboardingCasesScreen> createState() => _OnboardingCasesScreenState();
}

class _OnboardingCasesScreenState extends State<OnboardingCasesScreen> {
  List<SetupCase> _cases = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    var cases = _cases;
    try {
      final res = await Api().get('/onboarding/cases');
      cases = asMapList(asMap(res.data)['cases']).map(SetupCase.fromJson).toList();
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load venue setups.'));
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (error == null) _cases = cases;
      _loading = false;
    });
  }

  Future<void> _open(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => OnboardingCaseScreen(caseId: id)));
    if (mounted) _load();
  }

  /// Step 1: pick the venue (from the nearby list, or a new name) and the owner's number.
  Future<void> _newSetup() async {
    final venues = context.read<VenueProvider>();
    final places = venues.ghostPlaces;
    final phone = TextEditingController();
    final name = TextEditingController();
    int? placeId;
    var saving = false;
    final createdId = await showAppSheet<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FormGap(
          children: [
            Text(ot('Set up a venue'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink)),
            if (places.isNotEmpty) ...[
              Text(ot('Pick it from nearby venues, or type a new name'), style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in places.take(8))
                    ChoiceChip(
                      label: Text('${p['name'] ?? ''}'),
                      selected: placeId == asInt(p['id']),
                      onSelected: (on) => setSheet(() {
                        placeId = on ? asInt(p['id']) : null;
                        if (on) name.text = '${p['name'] ?? ''}';
                      }),
                    ),
                ],
              ),
            ],
            AppTextField(controller: name, label: ot('Venue name'), maxLength: 120, onChanged: (_) => setSheet(() {})),
            AppTextField(
              controller: phone,
              label: ot('Owner’s mobile number'),
              helperText: ot('The owner signs in with this number on their own phone to confirm'),
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!isTenDigitMobile(phone.text)) {
                        ctx.toastError(ot('Enter a 10-digit mobile number'));
                        return;
                      }
                      if (name.text.trim().isEmpty && placeId == null) {
                        ctx.toastError(ot('Enter the venue name.'));
                        return;
                      }
                      setSheet(() => saving = true);
                      try {
                        final res = await Api().post('/onboarding/cases', data: {
                          'owner_phone': normalizeIndianMobile(phone.text),
                          'name': name.text.trim(),
                          'place_id': ?placeId,
                        });
                        if (ctx.mounted) Navigator.pop(ctx, asInt(asMap(asMap(res.data)['case'])['id']));
                      } catch (_) {
                        if (ctx.mounted) setSheet(() => saving = false);
                      }
                    },
              child: Text(saving ? ot('Starting...') : ot('Start setup')),
            ),
          ],
        ),
      ),
    );
    phone.dispose();
    name.dispose();
    if (createdId != null && mounted) await _open(createdId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        title: Text(ot('Venue setups'), style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: ot('How to set up a venue'),
            icon: const Icon(Icons.help_outline),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpTopicScreen(topicId: 'setup'))),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newSetup,
        icon: const Icon(AppIcons.plus),
        label: Text(ot('Set up a venue')),
      ),
      body: _loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
                children: [
                  if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                  if (_error == null && _cases.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 80),
                      child: TabEmptyMessage(
                        icon: Icons.store_mall_directory_outlined,
                        title: ot('No venue setups yet'),
                        subtitle: ot('Start one at the venue with the owner beside you'),
                      ),
                    ),
                  for (final c in _cases)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: KoCard(
                        kicker: c.accepted ? ot('Confirmed by the owner') : (c.canConfirm ? ot('Ready for the owner') : ot('In progress')),
                        title: c.venueName.isEmpty ? ot('Unnamed venue') : c.venueName,
                        meta: otf('Owner {0}', [spokenPhone(c.ownerPhone)]),
                        onTap: () => _open(c.id),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
