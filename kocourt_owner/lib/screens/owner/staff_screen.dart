import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../widgets/tab_status.dart';
import 'staff_fields.dart';
import 'owner_copy.dart';

class StaffScreen extends StatefulWidget {
  final int courtId;
  const StaffScreen({super.key, required this.courtId});

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  List<Map<String, dynamic>> _staff = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    var staff = _staff;
    try {
      final res = await Api().get('/court-staff', params: {'court_id': widget.courtId});
      staff = staffRows(res.data);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load staff.'));
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (error == null) _staff = staff;
      _loading = false;
    });
  }

  Future<void> _addStaff() async {
    final phoneCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    var role = 'viewer';
    var saving = false;
    // The request runs inside the sheet so a failure leaves it open with
    // what the owner typed, instead of closing it and losing the details.
    final added = await showAppSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          Future<void> submit() async {
            if (nameCtrl.text.trim().isEmpty) {
              ctx.toastError("Enter the staff member's name");
              return;
            }
            if (!isTenDigitMobile(phoneCtrl.text)) {
              ctx.toastError(ot('Enter a 10-digit mobile number'));
              return;
            }
            setDialog(() => saving = true);
            try {
              await Api().post('/court-staff', data: staffInviteBody(
                courtId: widget.courtId,
                phone: normalizeIndianMobile(phoneCtrl.text),
                name: nameCtrl.text.trim(),
                role: role,
              ));
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (caught) {
              if (!ctx.mounted) return;
              setDialog(() => saving = false);
              // The shared API layer already toasts server errors.
              if (caught is PhoneFieldError) ctx.toastError(caught.message);
            }
          }

          return FormGap(
            children: [
              Text(
                ot('Add staff'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink),
              ),
              AppTextField(
                controller: nameCtrl,
                label: ot('Staff name'),
                autofocus: true,
                maxLength: 100,
              ),
              PhoneField(
                controller: phoneCtrl,
                label: ot('Staff mobile'),
                helperText: ot('They sign in to the KoCourt Partner app with this number'),
              ),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'viewer', label: Text(ot('Viewer'))),
                  ButtonSegment(value: 'manager', label: Text(ot('Manager'))),
                ],
                selected: {role},
                onSelectionChanged: (next) => setDialog(() => role = next.first),
              ),
              Text(staffPermissionLine(role), style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.3)),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: saving ? null : () => Navigator.pop(ctx),
                      child: Text(ot('Cancel')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: saving ? null : submit,
                      child: Text(saving ? ot('Adding...') : ot('Add')),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    phoneCtrl.dispose();
    nameCtrl.dispose();
    if (added == true) _load();
  }

  Future<void> _changeRole(Map<String, dynamic> member) async {
    final current = staffRole(member['role']) ?? 'viewer';
    final next = current == 'manager' ? 'viewer' : 'manager';
    try {
      await Api().post('/court-staff/${member['id']}/role', data: staffRoleBody(next));
      _load();
    } catch (caught) {
      if (mounted) {
        context.toastError(Api.failureMessage(caught, fallback: ot('Could not change the role')));
      }
    }
  }

  Future<void> _removeStaff(Map<String, dynamic> member) async {
    final name = '${member['name'] ?? member['phone'] ?? 'this person'}';
    final ok = await AppConfirmDialog.show(
      context,
      title: otf('Remove {0}?', [name]),
      body: ot('They lose access to this venue straight away. You can add them again later.'),
      cancelLabel: ot('Keep'),
      confirmLabel: ot('Remove'),
      destructive: true,
      icon: Icons.person_remove_outlined,
    );
    if (ok != true || !mounted) return;
    final id = int.tryParse('${member['id']}') ?? 0;
    try {
      await Api().delete('/court-staff/$id');
      _load();
    } catch (caught) {
      if (mounted) {
        context.toastError(Api.failureMessage(caught, fallback: ot('Could not remove staff')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(ot('Staff'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(onPressed: _addStaff, tooltip: ot('Add staff'), icon: const Icon(AppIcons.plus)),
        ],
      ),
      body: _loading
          ? AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              color: brand.primary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                  if (_error == null && _staff.isEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: TabEmptyMessage(
                        icon: AppIcons.users,
                        title: ot('No staff members'),
                        subtitle: ot('Add a manager or a viewer with their name and mobile number'),
                      ),
                    ),
                  for (final member in _staff)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
                      child: Row(
                        children: [
                          TimePlate(
                            top: ((member['name'] ?? 'S').toString().isEmpty ? 'S' : (member['name'] ?? 'S').toString())[0].toUpperCase(),
                            filled: member['role'] == 'manager',
                            width: 44,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text((member['name'] ?? member['phone'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                const SizedBox(height: 2),
                                Text(staffPermissionLine(member['role']), style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.3)),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _changeRole(member),
                            child: Text(staffRoleLabel(member['role'])),
                          ),
                          IconButton(
                            onPressed: () => _removeStaff(member),
                            tooltip: ot('Remove'),
                            icon: Icon(Icons.close, size: 18, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
