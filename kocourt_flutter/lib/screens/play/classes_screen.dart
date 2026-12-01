import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

/// Upcoming coaching classes at venues; join or give the spot back.
class ClassesScreen extends StatefulWidget {
  const ClassesScreen({super.key});

  @override
  State<ClassesScreen> createState() => _ClassesScreenState();
}

class _ClassesScreenState extends State<ClassesScreen> {
  List<Map<String, dynamic>> _classes = const [];
  bool _loading = true;
  String? _error;
  int? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/coaching');
      final rows = res.data is Map ? res.data['sessions'] : null;
      if (!mounted) return;
      setState(() {
        _classes = rows is List ? rows.map((r) => Map<String, dynamic>.from(r as Map)).toList() : const [];
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = Api.failureMessage(error, fallback: 'Could not load classes.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _toggle(Map<String, dynamic> c) async {
    final id = int.tryParse('${c['id']}');
    if (id == null) return;
    final joined = c['joined'] == true;
    if (joined) {
      final ok = await AppConfirmDialog.show(context, title: 'Give your spot back?', body: 'Someone else can take it.', confirmLabel: 'Give back', cancelLabel: 'Keep');
      if (ok != true || !mounted) return;
    }
    setState(() => _busyId = id);
    try {
      final res = await Api().post('/coaching-sessions/$id/${joined ? 'leave' : 'join'}');
      if (mounted) context.toastSuccess('${res.data['message'] ?? 'Done'}');
      await _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error));
    }
    if (mounted) setState(() => _busyId = null);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        children: [
          if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.error)),
          if (_error == null && _classes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 80),
              child: Text('No classes coming up yet.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
            ),
          for (final c in _classes) _card(c),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> c) {
    final start = DateTime.tryParse('${c['start_time'] ?? ''}');
    final end = DateTime.tryParse('${c['end_time'] ?? ''}');
    final joined = c['joined'] == true;
    final left = eventSpotsLeft(c['capacity'], c['taken']);
    final full = left == 'Full';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KoCard(
        sport: c['sport'],
        kicker: ['Class', if (start != null) '${friendlyDay(start)} ${end == null ? clock(start) : clockRange(start, end)}'].join(' · '),
        title: '${c['title'] ?? ''}',
        meta: [
          c['venue_name'],
          if ('${c['instructor_name'] ?? ''}'.isNotEmpty) 'Coach ${c['instructor_name']}',
          (num.tryParse('${c['fee'] ?? 0}') ?? 0) > 0 ? '${eventFeeLabel(c['fee'])} · pay at the class' : 'Free',
        ].where((v) => '${v ?? ''}'.isNotEmpty).join(' · '),
        badge: joined ? "You're in" : (left ?? 'Open'),
        actionLabel: _busyId == int.tryParse('${c['id']}') ? '…' : (joined ? 'Give spot back' : (full ? null : 'Join class')),
        secondaryAction: joined,
        onAction: () => _toggle(c),
      ),
    );
  }
}
