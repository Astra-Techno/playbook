import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'admin_fields.dart';
import 'ledger_screen.dart';
import 'venue_reviews_screen.dart';

/// The admin team's screen in the business app: claims, users, payout requests and, for full
/// admins, events. It uses the same calls as the web dashboard, so staff permissions apply
/// and every change is in the admin log. Everything else is on the web dashboard.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> with SingleTickerProviderStateMixin {
  TabController? _tabCtrl;
  List<String> _permissions = const [];
  List<Map<String, dynamic>> _claims = [];
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _payouts = [];
  List<Map<String, dynamic>> _events = [];
  bool _loading = true;
  String? _error;

  bool get _fullAdmin => adminMay(_permissions, 'staff');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabCtrl?.dispose();
    super.dispose();
  }

  static List<Map<String, dynamic>> _rows(Object? raw) =>
      raw is List ? raw.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];

  Future<void> _load() async {
    try {
      final me = await Api().get('/admin/me');
      final permissions = adminPermissions(me.data['permissions']);
      final full = adminMay(permissions, 'staff');
      final res = await Future.wait([
        Api().get('/admin/claims?status=all'),
        Api().get('/admin/people?per_page=50'),
        Api().get('/admin/payouts'),
        if (full) Api().get('/tournaments/pending-review'),
      ]);
      if (!mounted) return;
      setState(() {
        _permissions = permissions;
        _claims = _rows(res[0].data['claims']);
        _users = _rows(res[1].data['users']);
        _payouts = _rows(res[2].data['owners']).where((o) => o['request'] != null).toList();
        _events = full ? _rows(res[3].data['events']) : [];
        final tabs = full ? 4 : 3;
        if (_tabCtrl?.length != tabs) {
          _tabCtrl?.dispose();
          _tabCtrl = TabController(length: tabs, vsync: this);
        }
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = Api.failureMessage(error); _loading = false; });
    }
  }

  Future<void> _openDashboard() async {
    final ok = await launchUrl(Uri.parse(adminDashboardUrl), mode: LaunchMode.externalApplication);
    if (!ok && mounted) context.toastError('Could not open the browser. Go to $adminDashboardUrl');
  }

  Future<void> _approveClaim(Map<String, dynamic> c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approve this claim?'),
        content: Text('${c['owner_name'] ?? 'They'} will run ${c['name'] ?? 'this business'} as its owner.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Approve')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final res = await Api().post('/admin/claims/${c['id']}/approve');
      if (!mounted) return;
      context.toastSuccess(res.data['claim']?['live'] == true ? 'Approved. The business is live.' : 'Approved.');
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error));
    }
  }

  Future<void> _rejectClaim(Map<String, dynamic> c) async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _ReasonDialog());
    if (reason == null) return;
    try {
      await Api().post('/admin/claims/${c['id']}/reject', data: {'reason': reason});
      if (!mounted) return;
      context.toastSuccess('Rejected. They see your reason.');
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error));
    }
  }

  Future<void> _approveEvent(Object? id) async {
    try {
      final res = await Api().post('/tournaments/$id/verify');
      if (mounted) context.toastSuccess('${res.data['message'] ?? 'Approved'}');
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabCtrl;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Admin', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(tooltip: 'Open the full dashboard', onPressed: _openDashboard, icon: const Icon(Icons.open_in_new)),
          if (_fullAdmin) ...[
            IconButton(
              tooltip: 'Venue onboarding',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VenueReviewsScreen())),
              icon: const Icon(Icons.storefront_outlined),
            ),
            IconButton(
              tooltip: 'Ledger',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LedgerScreen())),
              icon: const Icon(Icons.receipt_long),
            ),
          ],
        ],
        bottom: tabs == null
            ? null
            : TabBar(
                controller: tabs,
                indicatorColor: AppColors.primary,
                labelColor: AppColors.textPrimary,
                unselectedLabelColor: Colors.grey,
                labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                tabs: [const Tab(text: 'Claims'), const Tab(text: 'Users'), const Tab(text: 'Payouts'), if (_fullAdmin) const Tab(text: 'Events')],
              ),
      ),
      body: _loading
          ? const AppLoader()
          : tabs == null
              ? _message(_error ?? 'Could not load the admin screen', action: 'Try again', onAction: () {
                  setState(() => _loading = true);
                  _load();
                })
              : Column(
                  children: [
                    _dashboardBanner(),
                    Expanded(
                      child: TabBarView(
                        controller: tabs,
                        children: [_buildClaims(), _buildUsers(), _buildPayouts(), if (_fullAdmin) _buildEvents()],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _dashboardBanner() => Material(
        color: AppColors.surface,
        child: InkWell(
          onTap: _openDashboard,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.dashboard_outlined, size: 20, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Bookings, money, refunds, reports and the admin team are on the web dashboard.',
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                ),
                const Icon(Icons.open_in_new, size: 16, color: AppColors.primary),
              ],
            ),
          ),
        ),
      );

  Widget _message(String text, {String? action, VoidCallback? onAction}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
              if (action != null) ...[const SizedBox(height: 12), OutlinedButton(onPressed: onAction, child: Text(action))],
            ],
          ),
        ),
      );

  Widget _list(int count, IndexedWidgetBuilder item) => RefreshIndicator(
        onRefresh: _load,
        color: AppColors.primary,
        child: ListView.builder(padding: const EdgeInsets.all(20), itemCount: count, itemBuilder: item),
      );

  Widget _buildClaims() {
    if (_claims.isEmpty) return _message('No ownership claims');
    final canDecide = adminMay(_permissions, 'businesses');
    return _list(_claims.length, (_, i) {
      final c = _claims[i];
      final status = '${c['claim_status'] ?? 'pending'}';
      final pending = status == 'pending';
      final proof = '${c['claim_proof_url'] ?? ''}';
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${c['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text('Claimed by ${c['owner_name'] ?? ''} · ${c['owner_phone'] ?? ''}', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            if ('${c['location'] ?? ''}'.isNotEmpty) Text('${c['location']}', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            const SizedBox(height: 8),
            if (proof.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Image.network(proof, height: 140, width: double.infinity, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Text('Proof: $proof', style: TextStyle(fontSize: 12, color: AppColors.textMuted))),
              )
            else
              Text('No proof sent. Call them before approving.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            if (status == 'rejected' && '${c['claim_rejection_reason'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Why: ${c['claim_rejection_reason']}', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ),
            const SizedBox(height: 8),
            StatusTag(claimStateWords(status), tone: pending ? TagTone.ending : TagTone.free),
            if (pending && canDecide) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _rejectClaim(c),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.error)),
                      child: const Text('Reject', style: TextStyle(color: AppColors.error)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: ElevatedButton(onPressed: () => _approveClaim(c), child: const Text('Approve'))),
                ],
              ),
            ],
          ],
        ),
      );
    });
  }

  Widget _buildUsers() {
    if (_users.isEmpty) return _message('No users found');
    return _list(_users.length, (_, i) {
      final user = _users[i];
      final name = '${user['name'] ?? ''}'.trim().isEmpty ? 'No name' : '${user['name']}';
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(child: Text(name.substring(0, 1).toUpperCase())),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${user['phone'] ?? ''} · ${accountWords(user)}'),
        trailing: Text('${user['bookings'] ?? 0} bookings', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
      );
    });
  }

  Widget _buildPayouts() {
    if (_payouts.isEmpty) return _message('No owner is asking to be paid');
    return _list(_payouts.length, (_, i) {
      final o = _payouts[i];
      final request = Map<String, dynamic>.from(o['request'] as Map);
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${o['name'] ?? 'Owner'} asks for ${rupees(request['amount'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('${o['phone'] ?? ''} · KoCourt holds ${rupees(o['to_pay'])}', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            if ('${request['note'] ?? ''}'.isNotEmpty) Text('${request['note']}', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            Text('Send it by bank or UPI, then record it on the web dashboard.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          ],
        ),
      );
    });
  }

  /// Public events from organisers without a venue wait here before players can see them.
  Widget _buildEvents() {
    if (_events.isEmpty) return _message('No events waiting for approval');
    return _list(_events.length, (_, i) {
      final e = _events[i];
      final start = DateTime.tryParse('${e['start_time'] ?? ''}');
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: KoCard(
          sport: e['sport'],
          kicker: start == null ? '${e['kind'] ?? 'event'}' : '${e['kind'] ?? 'event'} · ${friendlyDay(start)} ${clock(start)}',
          title: '${e['title'] ?? ''}',
          meta: [e['place'], e['venue_name'], e['organizer_name'], e['organizer_phone']].where((v) => '${v ?? ''}'.isNotEmpty).join(' · '),
          middle: '${e['description'] ?? ''}'.isEmpty ? null : Text('${e['description']}', maxLines: 4, overflow: TextOverflow.ellipsis),
          actionLabel: 'Approve',
          onAction: () => _approveEvent(e['id']),
        ),
      );
    });
  }
}

/// Asks why a claim is rejected; the person who claimed it sees the reason.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog();

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _send() {
    final error = adminReasonError(_ctrl.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _ctrl.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Reject this claim?'),
        content: TextField(
          controller: _ctrl,
          autofocus: true,
          maxLength: 300,
          maxLines: 3,
          decoration: InputDecoration(labelText: 'Why? They see this.', errorText: _error),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(onPressed: _send, child: const Text('Reject')),
        ],
      );
}
