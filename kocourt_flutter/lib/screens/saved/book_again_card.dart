// "Book again" on Home: the customer's weekly habit at a sports place, when its next date is free
// (GET /explore/again). Book opens the court with those hours picked; Not now hides this one.
// Design: the step 5 Reminders board, "On Home".
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/lang.dart';
import 'saved_logic.dart';

const _hiddenKey = 'book_again_hidden';

class BookAgainCard extends StatefulWidget {
  const BookAgainCard({super.key});

  @override
  State<BookAgainCard> createState() => _BookAgainCardState();
}

class _BookAgainCardState extends State<BookAgainCard> {
  Map<String, dynamic>? _again;
  bool _signedIn = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final signedIn = context.watch<AuthProvider>().isLoggedIn;
    if (signedIn != _signedIn) {
      _signedIn = signedIn;
      if (signedIn) {
        _load();
      } else {
        _again = null;
      }
    }
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/explore/again', quiet: true);
      final a = res.data is Map ? res.data['again'] : null;
      if (a is! Map) return;
      final prefs = await SharedPreferences.getInstance();
      final again = Map<String, dynamic>.from(a);
      if (prefs.getString(_hiddenKey) == againKey(again)) return;
      if (mounted) setState(() => _again = again);
    } catch (_) {
      // No suggestion: Home goes on without it.
    }
  }

  Future<void> _notNow() async {
    final a = _again;
    if (a == null) return;
    setState(() => _again = null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hiddenKey, againKey(a));
  }

  @override
  Widget build(BuildContext context) {
    final a = _again;
    if (!_signedIn || a == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          // A soft cream card with navy text, not a solid block: colour only on the label and button.
          color: AppColors.cream,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.replay_rounded, size: 16, color: AppColors.warningDark),
                const SizedBox(width: 6),
                Text(tr('Book again').toUpperCase(),
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.warningDark)),
              ],
            ),
            const SizedBox(height: 6),
            Text(againTitle(a), style: const TextStyle(fontSize: 18, height: 1.25, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            const SizedBox(height: 4),
            Text(againLine(a), style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  key: const ValueKey('book_again'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(0, 44),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => context.push(againLink(a)),
                  child: Text(againButton(a)),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: AppColors.primary, minimumSize: const Size(0, 44)),
                  onPressed: _notNow,
                  child: Text(tr('Not now')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
