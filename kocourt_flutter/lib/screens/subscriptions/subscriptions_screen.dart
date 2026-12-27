import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  List<Map<String, dynamic>> _subs = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final userId = auth.userId;
    if (userId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final res = await Api().get('/subscriptions', params: {'user_id': userId});
      _subs = List<Map<String, dynamic>>.from(
        (res.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      _error = null;
    } catch (error) {
      _error = Api.failureMessage(error, fallback: tr('Could not load. Check your connection.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _renew(Map<String, dynamic> sub) async {
    final price = double.tryParse('${sub['plan_price'] ?? 0}') ?? 0;
    if (price <= 0) {
      // Free plan: the server renews it directly (paid plans must go through checkout)
      try {
        await Api().post('/subscriptions/renew', data: {'subscription_id': sub['id']});
        _load();
        if (mounted) context.toastSuccess(tr('Renewed!'));
      } catch (error) {
        if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Renewal failed')));
      }
      return;
    }

    final result = await PaymentService.processPayment(
        context: context,
      amount: price,
      type: 'subscription',
      payload: {
        'plan_id': sub['plan_id'],
        'court_id': sub['court_id'],
        'slot_type': sub['slot_type'] ?? 'full_day',
        'duration_days': sub['duration_days'] ?? 30,
      },
      summary: [
        '${sub['plan_name'] ?? 'Membership'}${'${sub['court_name'] ?? ''}'.isEmpty ? '' : ' · ${sub['court_name']}'}',
        trf('Renews for {0} days', [sub['duration_days'] ?? 30]),
      ],
    );

    if (!mounted) return;

    if (result.success) {
      context.toastSuccess(tr('Subscription renewed!'));
      _load();
    } else {
      context.toastError(result.error ?? tr('Renewal failed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(tr('My Memberships'), style: TextStyle(fontWeight: FontWeight.w800))),
      body: _loading
          ? const AppLoader()
          : _error != null && _subs.isEmpty
              ? LoadError(message: _error!, onRetry: () {
                  setState(() => _loading = true);
                  _load();
                })
              : _subs.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(AppIcons.award, size: 48, color: AppColors.textDisabled),
                      const SizedBox(height: 16),
                      Text(tr('No memberships'), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                      const SizedBox(height: 8),
                      Text(tr('Subscribe to a venue plan to get started'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  color: AppColors.playerPrimary,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: _subs.length,
                    itemBuilder: (_, i) {
                      final s = _subs[i];
                      final isActive = s['status'] == 'active';
                      final daysRemaining = int.tryParse('${s['days_remaining'] ?? 100}') ?? 100;
                      final isExpiring = s['days_remaining'] != null && daysRemaining <= 7;
                      final ends = DateTime.tryParse('${s['end_date'] ?? ''}');
                      final pausedUntil = isActive ? frozenUntil(s['frozen_from'], s['frozen_until']) : null;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: KoCard(
                          kicker: isActive ? tr('Membership') : tr('Membership ended'),
                          title: '${s['court_name'] ?? ''}',
                          meta: '${s['plan_name'] ?? ''}',
                          badge: isActive && s['days_remaining'] != null ? '${daysRemaining}d' : null,
                          stats: [
                            if (isActive && s['days_remaining'] != null) KoStat('$daysRemaining', tr('days left')),
                            if (ends != null) KoStat('${ends.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][ends.month - 1]}', isActive ? tr('renews or ends') : 'ended'),
                          ],
                          middle: Row(
                            children: [
                              pausedUntil != null
                                  ? StatusTag(trf('Frozen until {0}', [trDay(pausedUntil)]), tone: TagTone.brand)
                                  : isActive
                                      ? StatusTag(tr('Active'), tone: TagTone.free)
                                      : StatusTag(tr('Expired'), tone: TagTone.due),
                              if (isExpiring && isActive) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(trf('Expiring in {0} days', [daysRemaining]),
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warningDark)),
                                ),
                              ],
                            ],
                          ),
                          actionLabel: !isActive || isExpiring ? tr('Renew') : tr('Show pass'),
                          onAction: () => !isActive || isExpiring ? _renew(s) : showMemberPass(context, s),
                          onTap: isActive ? () => showMemberPass(context, s) : null,
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}

/// The member's door pass: the venue scans this QR, or types the code. Also opened from the venue page.
Future<void> showMemberPass(BuildContext context, Map<String, dynamic> sub) async {
  Map<String, dynamic> pass;
  try {
    final res = await Api().get('/subscriptions/${sub['id']}/check-in-code');
    pass = Map<String, dynamic>.from(res.data as Map);
  } catch (error) {
    if (context.mounted) context.toastError(Api.failureMessage(error, fallback: tr('Could not load your pass.')));
    return;
  }
  final payload = '${pass['payload'] ?? ''}';
  if (payload.isEmpty || !context.mounted) return;
  final visits = int.tryParse('${pass['visits_this_month'] ?? ''}') ?? 0;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${sub['court_name'] ?? ''}', style: AppFonts.display(fontSize: 22), textAlign: TextAlign.center),
            const SizedBox(height: 2),
            Text('${sub['plan_name'] ?? ''}', style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
            const SizedBox(height: 18),
            QrImageView(data: payload, size: 220, padding: EdgeInsets.zero),
            const SizedBox(height: 14),
            Text('${pass['code'] ?? ''}', style: AppFonts.score(fontSize: 28, letterSpacing: 4)),
            const SizedBox(height: 6),
            Text(tr('Show this at the door'), style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            Text(trf('{0} {1} this month', [visits, visits == 1 ? 'visit' : 'visits']), style: AppFonts.score(fontSize: 20, color: AppColors.playerPrimary)),
          ],
        ),
      ),
    ),
  );
}

