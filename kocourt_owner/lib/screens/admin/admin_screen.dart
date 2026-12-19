import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'ledger_screen.dart';
import 'venue_reviews_screen.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  List<Map<String, dynamic>> _claims = [];
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _payoutRequests = [];
  List<Map<String, dynamic>> _events = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final claimsRes = await Api().get('/courts/claims');
      _claims = List<Map<String, dynamic>>.from(
        (claimsRes.data['claims'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      final usersRes = await Api().get('/admin/users');
      _users = List<Map<String, dynamic>>.from(
        (usersRes.data['users'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      final payoutRes = await Api().get('/payout-requests');
      _payoutRequests = List<Map<String, dynamic>>.from(
        (payoutRes.data['requests'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      final eventsRes = await Api().get('/tournaments/pending-review');
      _events = List<Map<String, dynamic>>.from(
        (eventsRes.data['events'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _handleClaim(Object? id, String action) async {
    try {
      final endpoint = action == 'approved' ? 'approve' : 'reject';
      final res = await Api().put('/courts/claims/$id/$endpoint');
      if (mounted) context.toastSuccess('${res.data['message'] ?? 'Saved.'}');
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Admin', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Venue onboarding',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VenueReviewsScreen())),
            icon: const Icon(Icons.storefront_outlined),
          ),
          IconButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LedgerScreen())),
            icon: const Icon(Icons.receipt_long),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.textPrimary,
          unselectedLabelColor: Colors.grey,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          tabs: const [Tab(text: 'Claims'), Tab(text: 'Users'), Tab(text: 'Payouts'), Tab(text: 'Events')],
        ),
      ),
      body: _loading
          ? const AppLoader()
          : TabBarView(
              controller: _tabCtrl,
              children: [_buildClaims(), _buildUsers(), _buildPayoutRequests(), _buildEvents()],
            ),
    );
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

  /// Public events from organisers without a venue wait here before players can see them.
  Widget _buildEvents() {
    if (_events.isEmpty) {
      return Center(child: Text('No events waiting for approval', style: TextStyle(color: AppColors.textMuted)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: _events.length,
      itemBuilder: (_, i) {
        final e = _events[i];
        final start = DateTime.tryParse('${e['start_time'] ?? ''}');
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: KoCard(
            sport: e['sport'],
            kicker: start == null ? '${e['kind'] ?? 'event'}' : '${e['kind'] ?? 'event'} · ${friendlyDay(start)} ${clock(start)}',
            title: '${e['title'] ?? ''}',
            meta: [e['place'], e['venue_name'], e['organizer_name'], e['organizer_phone']]
                .where((v) => '${v ?? ''}'.isNotEmpty)
                .join(' · '),
            middle: '${e['description'] ?? ''}'.isEmpty ? null : Text('${e['description']}', maxLines: 4, overflow: TextOverflow.ellipsis),
            actionLabel: 'Approve',
            onAction: () => _approveEvent(e['id']),
          ),
        );
      },
    );
  }

  Widget _buildPayoutRequests() {
    if (_payoutRequests.isEmpty) {
      return Center(child: Text('No payout requests', style: TextStyle(color: AppColors.textMuted)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: _payoutRequests.length,
      itemBuilder: (_, i) {
        final row = _payoutRequests[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${row['owner_name'] ?? 'Owner'} · ${rupees(row['amount'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('${row['owner_phone'] ?? ''}', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              if ('${row['note'] ?? ''}'.isNotEmpty)
                Text('${row['note']}', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              Text('Requested. This is not a recorded payout.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildClaims() {
    if (_claims.isEmpty) return Center(child: Text('No venue claims', style: TextStyle(color: AppColors.textMuted)));
    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.primary,
      child: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: _claims.length,
        itemBuilder: (_, i) {
          final c = _claims[i];
          final status = '${c['claim_status'] ?? 'pending'}';
          final isPending = status == 'pending';
          final proof = '${c['claim_proof_url'] ?? ''}';
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${c['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 4),
                Text('Claimed by: ${c['owner_name'] ?? c['owner_phone'] ?? ''}', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                Text('Phone: ${c['owner_phone'] ?? ''}', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                Text('Rate: ${rupees(c['hourly_rate'])}/hr', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                if (proof.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: Image.network(proof, height: 140, width: double.infinity, fit: BoxFit.cover),
                  ),
                ] else
                  Text('No proof uploaded', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                if (status == 'rejected' && '${c['claim_rejection_reason'] ?? ''}'.isNotEmpty)
                  Text('${c['claim_rejection_reason']}', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(height: 4),
                StatusTag(
                  status[0].toUpperCase() + status.substring(1),
                  tone: isPending ? TagTone.ending : TagTone.free,
                ),
                if (isPending) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _handleClaim(c['id'], 'rejected'),
                          style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.error)),
                          child: const Text('Reject', style: TextStyle(color: AppColors.error)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _handleClaim(c['id'], 'approved'),
                          child: const Text('Approve'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildUsers() {
    if (_users.isEmpty) {
      return Center(child: Text('No users found', style: TextStyle(color: AppColors.textMuted)));
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.primary,
      child: ListView.separated(
        padding: const EdgeInsets.all(20),
        itemCount: _users.length,
        separatorBuilder: (context, index) => const Divider(),
        itemBuilder: (_, i) {
          final user = _users[i];
          final name = (user['name'] ?? 'Unnamed user').toString();
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(child: Text(name.substring(0, 1).toUpperCase())),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(user['phone'] ?? ''),
            trailing: Text((user['role'] ?? 'user').toString().toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          );
        },
      ),
    );
  }
}
