import 'package:flutter/material.dart';
import '../core/theme.dart';

/// Shown for a link the app doesn't know (an old or mistyped address), in
/// place of the router's developer message.
class NotFoundScreen extends StatelessWidget {
  final String title;
  final String message;
  final String buttonLabel;
  final VoidCallback onHome;

  const NotFoundScreen({
    super.key,
    this.title = "We can't find that page",
    this.message = 'The link may be old or mistyped.',
    this.buttonLabel = 'Go to Home',
    required this.onHome,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.explore_off_rounded, size: 48, color: AppColors.textMuted),
                const SizedBox(height: 16),
                Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: AppColors.textSecondary)),
                const SizedBox(height: 24),
                FilledButton(onPressed: onHome, child: Text(buttonLabel)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
