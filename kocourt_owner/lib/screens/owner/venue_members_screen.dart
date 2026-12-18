import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/phone_fields.dart';
import '../../widgets/phone_field.dart';
import '../../widgets/tab_status.dart';
import 'member_fields.dart';
import 'owner_copy.dart';

class VenueMembersScreen extends StatefulWidget {
  final int courtId;
  const VenueMembersScreen({super.key, required this.courtId});

  @override
  State<VenueMembersScreen> createState() => _VenueMembersScreenState();
}

class _VenueMembersScreenState extends State<VenueMembersScreen> {
  List<Map<String, dynamic>> _members = [];
  MemberFilter _filter = MemberFilter.all;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    var members = _members;
    try {
      final res = await Api().get(
        '/subscriptions/members',
        params: {'court_id': widget.courtId},
      );
      members = memberRows(res.data);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load members.'));
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (error == null) _members = members;
      _loading = false;
    });
  }

  Future<void> _desk() async {
    List<Map<String, dynamic>> plans = [];
    try {
      final res = await Api().get(
        '/plans',
        params: {'court_id': widget.courtId},
      );
      final records = res.data is Map ? res.data['records'] : null;
      if (records is List) {
        plans = records
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
      }
    } catch (error) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(error));
      return;
    }
    if (!mounted) return;
    if (plans.isEmpty) {
      context.toastInfo(
        ot('Create a subscription plan before recording a desk membership.'),
      );
      return;
    }
    final phone = TextEditingController();
    final name = TextEditingController();
    var planId = plans.first['id'].toString();
    String planPrice(String id) {
      final plan = plans.firstWhere((p) => '${p['id']}' == id, orElse: () => const {});
      final price = double.tryParse('${plan['price'] ?? ''}');
      return price == null ? '' : (price == price.roundToDouble() ? price.toInt().toString() : price.toStringAsFixed(2));
    }
    final amount = TextEditingController(text: planPrice(planId));
    var method = 'cash';
    final today = DateUtils.dateOnly(DateTime.now());
    var start = today;
    final saved = await showAppSheet<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialog) {
            return FormSheet(
          title: ot('Membership at the desk'),
          submitLabel: ot('Add member'),
          onSubmit: () async {
                    try {
                      final mobile = normalizeIndianMobile(phone.text);
                      await Api().post(
                        '/subscriptions/desk',
                        data: {
                          'plan_id': int.parse(planId),
                          'phone': mobile,
                          if (name.text.trim().isNotEmpty) 'name': name.text.trim(),
                          'start_date': DateFormat('yyyy-MM-dd').format(start),
                          'payment_method': method,
                          if (method != 'none') 'amount': amount.text.trim(),
                        },
                      );
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext, true);
                      }
                    } catch (error) {
                      if (!dialogContext.mounted) return;
                      dialogContext.toastError(
                        error is PhoneFieldError
                            ? error.message
                            : Api.failureMessage(error),
                      );
                    }
                  },
          children: [
                  DropdownButtonFormField<String>(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    initialValue: planId,
                    decoration: InputDecoration(labelText: ot('Plan')),
                    items: [
                      for (final plan in plans)
                        DropdownMenuItem(
                          value: plan['id'].toString(),
                          child: Text('${plan['name']}'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialog(() {
                          planId = value;
                          amount.text = planPrice(value);
                        });
                      }
                    },
                  ),
                  PhoneField(
                    controller: phone,
                    label: ot('Player mobile'),
                    autofocus: true,
                  ),
                  AppTextField(
                    controller: name,
                    label: ot('Name'),
                    helperText: ot('Needed only if they are new to KoCourt'),
                    maxLength: 100,
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined),
                    title: Text(ot('Starts')),
                    subtitle: Text(friendlyDay(start)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: start,
                        firstDate: today.subtract(const Duration(days: 30)),
                        lastDate: today.add(const Duration(days: 90)),
                      );
                      if (picked != null) setDialog(() => start = picked);
                    },
                  ),
                  DropdownButtonFormField<String>(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    initialValue: method,
                    decoration: InputDecoration(labelText: ot('Paid by')),
                    items: [
                      DropdownMenuItem(value: 'cash', child: Text(ot('Cash'))),
                      DropdownMenuItem(value: 'external_upi', child: Text(ot('UPI'))),
                      DropdownMenuItem(value: 'none', child: Text(ot('Not paid (free or later)'))),
                    ],
                    onChanged: (value) => setDialog(() => method = value ?? 'cash'),
                  ),
                  if (method != 'none')
                    AppTextField(
                      controller: amount,
                      label: ot('Amount taken (₹)'),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      helperText: ot('Counts in Report and desk takings, not in payouts'),
                    ),
          ],
        );
          },
        );
      },
    );
    phone.dispose();
    name.dispose();
    amount.dispose();
    if (saved == true) _load();
  }

  Future<void> _act(String path, {Map<String, dynamic>? data}) async {
    try {
      final res = await Api().post(path, data: data ?? const {});
      if (mounted) {
        context.toastSuccess(
          '${(res.data is Map ? res.data['message'] : null) ?? ot('Done')}',
        );
      }
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error));
    }
  }

  /// Desk actions for one member: nudge, pause, resume.
  Future<void> _memberActions(Map<String, dynamic> m) async {
    final id = m['id'];
    if (id == null) return;
    final frozen = memberFrozenUntil(m) != null;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                '${m['user_name'] ?? ot('Member')}',
                style: AppFonts.display(fontSize: 18),
              ),
              subtitle: Text(memberVisitLine(m)),
            ),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: Text(ot('Send a reminder')),
              subtitle: Text(
                ot('Renewal if it ends this week, otherwise "we miss you"'),
              ),
              onTap: () => Navigator.pop(sheet, 'remind'),
            ),
            if (frozen)
              ListTile(
                leading: const Icon(Icons.play_circle_outline),
                title: Text(ot('End the freeze today')),
                subtitle: Text(ot('Unused days go back to the member')),
                onTap: () => Navigator.pop(sheet, 'unfreeze'),
              )
            else
              for (final days in const [7, 14, 30])
                ListTile(
                  leading: const Icon(Icons.ac_unit_rounded),
                  title: Text(otf('Freeze for {0} days', [days])),
                  subtitle: Text(
                    ot('The end date moves out by the same days'),
                  ),
                  onTap: () => Navigator.pop(sheet, 'freeze:$days'),
                ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'remind') return _act('/subscriptions/$id/remind');
    if (choice == 'unfreeze') return _act('/subscriptions/$id/unfreeze');
    final days = int.tryParse(choice.split(':').last);
    if (days != null) {
      return _act('/subscriptions/$id/freeze', data: {'days': days});
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _members.where((m) => memberMatches(m, _filter)).toList();
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(
          ot('Members'),
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton(
            onPressed: _loading ? null : _desk,
            child: Text(ot('At the desk')),
          ),
        ],
      ),
      body: _loading
          ? const AppLoader()
          : _error != null
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [TabErrorBanner(message: _error!, onRetry: _load)],
            )
          : _members.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(AppIcons.award, size: 48, color: AppColors.textDisabled),
                  const SizedBox(height: 16),
                  Text(
                    ot('No active members'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.primary,
              child: ListView.builder(
                padding: const EdgeInsets.all(20),
                itemCount: shown.length + 1,
                itemBuilder: (_, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final f in MemberFilter.values)
                            ChoiceChip(
                              label: Text(
                                '${memberFilterLabels[f]} · ${_members.where((m) => memberMatches(m, f)).length}',
                              ),
                              selected: _filter == f,
                              onSelected: (_) => setState(() => _filter = f),
                            ),
                        ],
                      ),
                    );
                  }
                  final m = shown[i - 1];
                  final isActive = m['status'] == 'active';
                  final frozen = memberFrozenUntil(m) != null;
                  return InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: () => _memberActions(m),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          TimePlate(
                            top: '${m['user_name'] ?? 'M'}'.characters.first
                                .toUpperCase(),
                            filled: isActive,
                            width: 44,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m['user_name'] ?? '',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  '${m['plan_name'] ?? ''} · ${membershipSlotLabel(m['slot_type'])}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                Text(
                                  memberVisitLine(m),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          frozen
                              ? StatusTag(ot('Frozen'), tone: TagTone.brand)
                              : isActive
                              ? StatusTag(ot('Active'), tone: TagTone.free)
                              : StatusTag(ot('Expired'), tone: TagTone.due),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
