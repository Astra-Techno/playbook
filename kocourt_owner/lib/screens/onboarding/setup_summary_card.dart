import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../owner/owner_copy.dart';
import 'onboarding_fields.dart';

/// The one card the owner checks: courts, hours, prices, plans, members and every default.
class SetupSummaryCard extends StatelessWidget {
  final Map<String, dynamic> summary;
  final String venueName;

  const SetupSummaryCard({super.key, required this.summary, required this.venueName});

  @override
  Widget build(BuildContext context) {
    final lines = summaryLines(summary);
    final venue = asMap(summary['venue']);
    final where = [venue['location'], venue['landmark']].whereType<String>().where((s) => s.trim().isNotEmpty).join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            venueName.isEmpty ? ot('Your venue') : venueName,
            style: AppFonts.display(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          if (where.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(where, style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
          ],
          const SizedBox(height: 14),
          for (final (label, value) in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 112,
                    child: Text(ot(label), style: TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                  ),
                  Expanded(child: Text(ot(value), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.35))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
