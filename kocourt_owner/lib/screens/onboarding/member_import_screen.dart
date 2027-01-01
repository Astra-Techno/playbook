import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../widgets/tab_status.dart';
import '../owner/owner_copy.dart';
import 'onboarding_fields.dart';

/// Members from the ledger (plan section 6A). The executive types one short row per member
/// from a photo of the ledger; each row turns green or amber with a plain reason. Plan words
/// are matched to the venue's plans once. Nothing reaches the venue until the owner confirms.
class MemberImportScreen extends StatefulWidget {
  final int caseId;
  const MemberImportScreen({super.key, required this.caseId});

  @override
  State<MemberImportScreen> createState() => _MemberImportScreenState();
}

class _MemberImportScreenState extends State<MemberImportScreen> {
  final List<LedgerRow> _rows = [];
  List<CheckedRow> _checked = [];
  List<PlanWord> _words = [];
  List<Map<String, dynamic>> _plans = [];
  Map<String, dynamic> _counts = {};
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    try {
      final results = await Future.wait([
        Api().get('/onboarding/cases/${widget.caseId}'),
        Api().get('/onboarding/cases/${widget.caseId}/members'),
      ]);
      final setup = SetupCase.fromJson(asMap(results[0].data)['case']);
      _plans = setup.plans;
      _apply(asMap(asMap(results[1].data)['members']), replaceRows: true);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load the members.'));
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      _loading = false;
    });
  }

  void _apply(Map<String, dynamic> review, {bool replaceRows = false}) {
    _checked = asMapList(review['rows']).map(CheckedRow.fromJson).toList();
    _words = asMapList(review['plan_words']).map(PlanWord.fromJson).toList();
    _counts = asMap(review['counts']);
    if (replaceRows) {
      _rows
        ..clear()
        ..addAll(_checked.map((c) => c.row));
      if (_rows.isEmpty) _rows.addAll(List.generate(5, (_) => LedgerRow()));
    }
  }

  CheckedRow? _checkFor(int index) {
    // The server numbers saved rows 1..n in grid order, skipping blanks.
    var n = 0;
    for (var i = 0; i <= index && i < _rows.length; i++) {
      if (!_rows[i].isBlank) n++;
    }
    if (_rows[index].isBlank || _dirty) return null;
    for (final c in _checked) {
      if (c.rowNo == n) return c;
    }
    return null;
  }

  Future<void> _saveRows() async {
    setState(() => _saving = true);
    try {
      final res = await Api().put('/onboarding/cases/${widget.caseId}/members', data: {'rows': ledgerRowsBody(_rows)});
      if (!mounted) return;
      setState(() {
        _apply(asMap(asMap(res.data)['members']), replaceRows: true);
        _dirty = false;
      });
      context.toastSuccess(ot('Saved and checked'));
    } on DioException catch (_) {
      // The shared API layer already shows the server's reason.
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePlans() async {
    try {
      final res = await Api().put('/onboarding/cases/${widget.caseId}/member-plans', data: planMapBody(_words));
      if (!mounted) return;
      setState(() => _apply(asMap(asMap(res.data)['members'])));
      context.toastSuccess(ot('Plans matched'));
    } on DioException catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(title: Text(ot('Members from the ledger'), style: const TextStyle(fontWeight: FontWeight.w800))),
      bottomNavigationBar: _loading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: _saving ? null : _saveRows,
                    child: Text(_saving ? ot('Checking...') : ot('Save and check'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ),
      body: _loading
          ? const AppLoader()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                _countsCard(),
                if (_words.isNotEmpty) _plansCard(),
                const SizedBox(height: 8),
                Text(ot('One row per member, as written in the ledger'), style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                const SizedBox(height: 8),
                for (var i = 0; i < _rows.length; i++) _rowCard(i),
                TextButton.icon(
                  onPressed: () => setState(() {
                    _rows.addAll(List.generate(5, (_) => LedgerRow()));
                    _dirty = true;
                  }),
                  icon: const Icon(AppIcons.plus, size: 16),
                  label: Text(ot('Add 5 more rows')),
                ),
                const SizedBox(height: 40),
              ],
            ),
    );
  }

  Widget _countsCard() {
    if (_counts.isEmpty || (asInt(_counts['total']) ?? 0) == 0) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          ot('Type each member from the photo: name, phone if the ledger has one, plan, the date they paid or the date it ends, and anything they still owe. Skip this step if the venue has no members.'),
          style: const TextStyle(fontSize: 15, height: 1.4),
        ),
      );
    }
    final sub = importSubline(_counts);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ot(importHeadline(_counts)), style: AppFonts.display(fontSize: 18, fontWeight: FontWeight.w900)),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(ot(sub), style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
          ],
          if (_dirty) ...[
            const SizedBox(height: 6),
            Text(ot('You have changes. Press Save and check.'), style: const TextStyle(fontSize: 13, color: AppColors.primary, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }

  Widget _plansCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ot('Which plan is each ledger word?'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 4),
          if (_plans.isEmpty)
            Text(ot('Add the venue’s monthly plans first (step 3).'), style: const TextStyle(color: AppColors.error)),
          for (final w in _words)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(child: Text(w.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _plans.any((p) => p['client_id'] == w.planClientId) ? w.planClientId : null,
                      hint: Text(ot('Pick a plan')),
                      items: [
                        for (final p in _plans) DropdownMenuItem(value: '${p['client_id']}', child: Text('${p['name']}')),
                      ],
                      onChanged: (v) => setState(() => w.planClientId = v),
                    ),
                  ),
                ],
              ),
            ),
          if (_plans.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: _savePlans, child: Text(ot('Save plan matches'))),
            ),
        ],
      ),
    );
  }

  Widget _rowCard(int i) {
    final r = _rows[i];
    final check = _checkFor(i);
    final lang = ownerLanguage.value;
    final tone = r.setAside
        ? AppColors.textMuted
        : check == null
            ? AppColors.border
            : check.ready
                ? AppColors.secondary
                : const Color(0xFFE0A100);
    void changed(void Function() edit) => setState(() {
          edit();
          _dirty = true;
        });
    return Container(
      key: ObjectKey(r),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: tone, width: check == null ? 1 : 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(flex: 3, child: _field(r.name, ot('Name'), (v) => changed(() => r.name = v))),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _field(r.phone, ot('Phone'), (v) => changed(() => r.phone = v),
                    keyboard: TextInputType.phone, format: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))]),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _field(r.plan, ot('Plan'), (v) => changed(() => r.plan = v))),
              const SizedBox(width: 8),
              Expanded(child: _field(r.paidOn, ot('Paid on'), (v) => changed(() => r.paidOn = v), hint: 'DD-MM-YYYY', keyboard: TextInputType.datetime)),
              const SizedBox(width: 8),
              Expanded(child: _field(r.endsOn, ot('Ends on'), (v) => changed(() => r.endsOn = v), hint: 'DD-MM-YYYY', keyboard: TextInputType.datetime)),
              const SizedBox(width: 8),
              Expanded(
                child: _field(r.stillOwes, ot('Owes ₹'), (v) => changed(() => r.stillOwes = v),
                    keyboard: const TextInputType.numberWithOptions(decimal: true)),
              ),
            ],
          ),
          Row(
            children: [
              if (check != null && !r.setAside)
                Expanded(
                  child: Text(
                    check.ready ? (check.status == 'expired' ? ot('Ready · ended recently, comes in as expired') : ot('Ready')) : check.reason(lang),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: check.ready ? AppColors.secondary : const Color(0xFF9A6B00)),
                  ),
                )
              else
                const Spacer(),
              if (check != null && check.duplicateName && !r.keepBoth)
                TextButton(onPressed: () => changed(() => r.keepBoth = true), child: Text(ot('Keep both'))),
              if (!r.isBlank)
                TextButton(
                  onPressed: () => changed(() => r.setAside = !r.setAside),
                  child: Text(r.setAside ? ot('Bring back') : ot('Set aside')),
                ),
            ],
          ),
          if (r.setAside) Text(ot('Set aside, not imported. It stays in the list.'), style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
        ],
      ),
    );
  }

  Widget _field(String value, String label, ValueChanged<String> onChanged, {String? hint, TextInputType? keyboard, List<TextInputFormatter>? format}) {
    return TextFormField(
      initialValue: value,
      decoration: InputDecoration(labelText: label, hintText: hint, isDense: true),
      keyboardType: keyboard,
      inputFormatters: format,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 15),
    );
  }
}
