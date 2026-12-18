import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner_copy.dart';

class ManagePlansScreen extends StatefulWidget {
  final int courtId;
  final int? spaceId;
  const ManagePlansScreen({super.key, required this.courtId, this.spaceId});

  @override
  State<ManagePlansScreen> createState() => _ManagePlansScreenState();
}

class _ManagePlansScreenState extends State<ManagePlansScreen> {
  List<Map<String, dynamic>> _plans = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/plans', params: {'court_id': widget.courtId, 'manage': 1});
      _plans = List<Map<String, dynamic>>.from(
        (res.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _addPlan() => _editPlan();

  /// Creates a plan, or edits [plan] when given. Memberships already sold keep their dates.
  Future<void> _editPlan([Map<String, dynamic>? plan]) async {
    String plain(Object? v) {
      final n = double.tryParse('${v ?? ''}');
      if (n == null) return '';
      return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(2);
    }

    final editing = plan != null;
    final nameCtrl = TextEditingController(text: editing ? '${plan['name'] ?? ''}' : '');
    String? nameError;
    final priceCtrl = TextEditingController(text: editing ? plain(plan['price']) : '');
    final durationCtrl = TextEditingController(text: editing ? plain(plan['duration_days']) : '30');
    final detailCtrl = TextEditingController(
      text: editing ? '${(plan['description'] ?? '').toString().isNotEmpty ? plan['description'] : (plan['benefits'] ?? '')}' : '',
    );
    var active = true;

    final result = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => FormSheet(
          title: editing ? ot('Edit plan') : ot('Create plan'),
          submitLabel: editing ? ot('Save') : ot('Create'),
          onSubmit: () => nameCtrl.text.trim().isEmpty
              ? setDialog(() => nameError = ot('Enter a plan name'))
              : Navigator.pop(ctx, {
                  'name': nameCtrl.text.trim(),
                  'description': detailCtrl.text.trim(),
                  'benefits': detailCtrl.text.trim(),
                  'price': priceCtrl.text.trim(),
                  'duration_days': int.tryParse(durationCtrl.text.trim()) ?? 30,
                  if (!editing) 'is_active': active,
                }),
          children: [
            AppTextField(controller: nameCtrl, label: ot('Plan name'), hint: 'e.g. Monthly Pro', errorText: nameError, autofocus: true),
            AppTextField(controller: detailCtrl, label: ot('Benefits and description'), maxLines: 2),
            Row(
              children: [
                Expanded(child: AppTextField(controller: priceCtrl, label: ot('Price'), prefix: const Padding(padding: EdgeInsets.all(14), child: Text('₹')), keyboardType: TextInputType.number)),
                const SizedBox(width: 12),
                Expanded(child: AppTextField(controller: durationCtrl, label: ot('Duration (days)'), keyboardType: TextInputType.number)),
              ],
            ),
            if (editing)
              Text(ot('Changes apply to new memberships. Members who already paid keep their dates.'),
                  style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textSecondary)),
            if (!editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(ot('Active')),
              subtitle: Text(ot('Players can buy this plan')),
              value: active,
              activeThumbColor: AppColors.primary,
              onChanged: (value) => setDialog(() => active = value),
            ),
          ],
        ),
      ),
    );
    for (final c in [nameCtrl, priceCtrl, durationCtrl, detailCtrl]) {
      c.dispose();
    }
    if (result == null || result['name'].toString().isEmpty) return;
    try {
      if (editing) {
        await Api().put('/plans/${plan['id']}', data: result);
        if (mounted) context.toastSuccess(ot('Plan saved'));
      } else {
        await Api().post('/plans', data: {...result, 'court_id': widget.courtId});
      }
      _load();
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: editing ? ot('Could not save the plan.') : ot('Could not create the plan.')));
    }
  }

  Future<void> _deletePlan(int id) async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: ot('Delete plan?'),
      body: ot('This removes the membership plan from the venue. Existing members keep their current period.'),
      confirmLabel: ot('Delete'),
      destructive: true,
      icon: Icons.delete_forever_rounded,
    );
    if (confirm != true) return;
    try {
      await Api().delete('/plans/$id');
      _load();
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: ot('Could not delete the plan.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(ot('Plans'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(onPressed: _addPlan, tooltip: ot('Create plan'), icon: const Icon(AppIcons.plus))],
      ),
      body: _loading
          ? const AppLoader()
          : _plans.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(AppIcons.award, size: 48, color: AppColors.textDisabled),
                      const SizedBox(height: 16),
                      Text(ot('No plans yet'), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(onPressed: _addPlan, icon: const Icon(AppIcons.plus, size: 16), label: Text(ot('Create Plan'))),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  color: AppColors.primary,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: _plans.length,
                    itemBuilder: (_, i) {
                      final p = _plans[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44, height: 44,
                              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                              child: const Icon(AppIcons.award, size: 22, color: AppColors.primary),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                                  const SizedBox(height: 4),
                                  Text('\u20B9${p['price'] ?? 0} \u2022 ${p['duration_days'] ?? 30} days', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                                  Text('${p['is_active']}' == '0' ? ot('Inactive') : ot('Active'), style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () async {
                                final next = '${p['is_active']}' == '0';
                                try {
                                  await Api().post('/plans/${p['id']}/active', data: {'active': next});
                                  _load();
                                } catch (caught) {
                                  if (context.mounted) context.toastError(Api.failureMessage(caught, fallback: ot('Could not change this plan.')));
                                }
                              },
                              tooltip: '${p['is_active']}' == '0' ? ot('Show to players') : ot('Hide from players'),
                              icon: Icon('${p['is_active']}' == '0' ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20, color: AppColors.textSecondary),
                            ),
                            IconButton(onPressed: () => _editPlan(p), tooltip: ot('Edit plan'), icon: Icon(Icons.edit_outlined, size: 20, color: AppColors.textSecondary)),
                            IconButton(onPressed: () => _deletePlan(int.tryParse('${p['id']}') ?? 0), tooltip: ot('Delete plan'), icon: Icon(Icons.delete_outline, size: 20, color: AppColors.textMuted)),
                          ],
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
