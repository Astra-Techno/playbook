import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../onboarding/onboarding_cases_screen.dart';
import '../onboarding/onboarding_fields.dart';

/// Admin: venues waiting for KoCourt's check, and the onboarding executives.
class VenueReviewsScreen extends StatefulWidget {
  const VenueReviewsScreen({super.key});

  @override
  State<VenueReviewsScreen> createState() => _VenueReviewsScreenState();
}

class _VenueReviewsScreenState extends State<VenueReviewsScreen> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _agents = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Future.wait([Api().get('/admin/venue-reviews'), Api().get('/onboarding/agents')]);
      _venues = asMapList(asMap(res[0].data)['venues']);
      _agents = asMapList(asMap(res[1].data)['agents']);
    } catch (_) {
      // The shared API layer shows the reason.
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _review(int id, String action, {bool needsNote = false}) async {
    String note = '';
    if (needsNote) {
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(action == 'suspend' ? 'Why suspend it?' : 'What should the owner change?'),
          content: TextField(controller: ctrl, maxLines: 3, autofocus: true),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send')),
          ],
        ),
      );
      note = ctrl.text.trim();
      ctrl.dispose();
      if (ok != true || note.isEmpty) return;
    }
    try {
      await Api().post('/courts/$id/review', data: {'action': action, 'note': note});
      if (mounted) context.toastSuccess('Saved');
      _load();
    } catch (_) {}
  }

  Future<void> _addAgent() async {
    final phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add an onboarding executive'),
        content: TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
          decoration: const InputDecoration(labelText: 'Their mobile number (they must have signed in once)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    final number = phone.text;
    phone.dispose();
    if (ok != true) return;
    try {
      await Api().post('/onboarding/agents', data: {'phone': number, 'active': true});
      _load();
    } catch (_) {}
  }

  Future<void> _setAgent(Map<String, dynamic> a, bool active) async {
    try {
      await Api().post('/onboarding/agents', data: {'phone': '${a['phone'] ?? ''}', 'active': active});
      _load();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Venue onboarding', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OnboardingCasesScreen())),
            child: const Text('All setups'),
          ),
        ],
      ),
      body: _loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text('Waiting for a check', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  const SizedBox(height: 8),
                  if (_venues.isEmpty) Text('Nothing waiting', style: TextStyle(color: AppColors.textMuted)),
                  for (final v in _venues) _venueCard(v),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      const Expanded(child: Text('Onboarding executives', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
                      TextButton.icon(onPressed: _addAgent, icon: const Icon(AppIcons.plus, size: 16), label: const Text('Add')),
                    ],
                  ),
                  for (final a in _agents)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${a['name'] ?? ''}'),
                      subtitle: Text('${a['phone'] ?? ''}'),
                      value: '${a['active']}' == '1' || a['active'] == true,
                      onChanged: (on) => _setAgent(a, on),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _venueCard(Map<String, dynamic> v) {
    final s = GoLiveStatus.fromJson(v['status']);
    final id = asInt(v['id']) ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${v['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          Text('${v['location'] ?? ''}', style: TextStyle(color: AppColors.textSecondary)),
          Text('Owner: ${v['owner_name'] ?? ''} · ${v['owner_phone'] ?? ''}', style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text('State: ${s.state}${s.suspended ? ' · suspended' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final m in s.missing) Text('• Missing: $m', style: const TextStyle(color: AppColors.error)),
          if (s.reviewNote != null) Text('Note: ${s.reviewNote}'),
          Wrap(
            spacing: 8,
            children: [
              if (s.state == 'pending_review') FilledButton(onPressed: () => _review(id, 'approve'), child: const Text('Approve')),
              if (s.state == 'pending_review' || s.state == 'approved')
                OutlinedButton(onPressed: () => _review(id, 'request_changes', needsNote: true), child: const Text('Ask for a change')),
              if (!s.suspended) TextButton(onPressed: () => _review(id, 'suspend', needsNote: true), child: const Text('Suspend')),
              if (s.suspended) TextButton(onPressed: () => _review(id, 'restore'), child: const Text('Restore')),
            ],
          ),
        ],
      ),
    );
  }
}
