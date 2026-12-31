// Reminders: how long before a booking to be reminded, and whether to hear about watched slots and
// offers at saved places (GET/POST /me/reminders). Design: the step 5 Reminders board.
import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../core/lang.dart';
import 'saved_logic.dart';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  int _lead = 120;
  bool _watch = true, _offers = true;
  bool _loaded = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final res = await Api().get('/me/reminders');
      final d = res.data is Map ? res.data as Map : const {};
      if (!mounted) return;
      setState(() {
        _lead = int.tryParse('${d['reminder_minutes']}') ?? 120;
        _watch = d['notify_watch'] != false;
        _offers = d['notify_offers'] != false;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _save(Map<String, dynamic> change) async {
    try {
      await Api().post('/me/reminders', data: change);
      if (mounted) context.toastSuccess(tr('Changes saved'));
    } catch (_) {
      if (mounted) _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        title: Text(tr('Reminders'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: _failed
          ? Center(child: TextButton(onPressed: _load, child: Text(tr('Try again'))))
          : !_loaded
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.playerBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tr('Before a booking'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                                const SizedBox(height: 2),
                                Text(tr('A message with your ticket before you play'),
                                    style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final m in reminderLeads)
                                      ChoiceChip(
                                        key: ValueKey('reminder_lead_$m'),
                                        label: Text(leadLabel(m)),
                                        selected: _lead == m,
                                        onSelected: (_) {
                                          if (_lead == m) return;
                                          setState(() => _lead = m);
                                          _save({'reminder_minutes': m});
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.playerBorder),
                          SwitchListTile(
                            title: Text(tr("Slots I'm watching"), style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(tr('When a full hour frees up')),
                            value: _watch,
                            onChanged: (v) {
                              setState(() => _watch = v);
                              _save({'notify_watch': v});
                            },
                          ),
                          const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.playerBorder),
                          SwitchListTile(
                            title: Text(tr('Offers at saved places'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(tr('When a place you saved starts an offer')),
                            value: _offers,
                            onChanged: (v) {
                              setState(() => _offers = v);
                              _save({'notify_offers': v});
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(tr('Reminders come on your phone and in Notifications. They are for sports bookings for now.'),
                        style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary)),
                  ],
                ),
    );
  }
}
