import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

/// "Licence checked by Reservd" for electricians, pest control and health care, with what the
/// customer needs to check it themselves (docs/services/LICENCES.md). Null when there is none.
String? licenceBadgeLine(Object? licence) {
  if (licence is! Map || licence['checked'] != true) return null;
  final parts = <String>[
    trf('No. {0}', [licence['number']]),
    if ('${licence['holder_name'] ?? ''}'.isNotEmpty) '${licence['holder_name']}',
    if ('${licence['issued_by'] ?? ''}'.isNotEmpty) '${licence['issued_by']}',
  ];
  final until = DateTime.tryParse('${licence['valid_until'] ?? ''}');
  // A licence for life is stored without an end date.
  if (until != null) {
    final months = [tr('Jan'), tr('Feb'), tr('Mar'), tr('Apr'), tr('May'), tr('Jun'), tr('Jul'), tr('Aug'), tr('Sep'), tr('Oct'), tr('Nov'), tr('Dec')];
    parts.add(trf('valid until {0} {1} {2}', [until.day, months[until.month - 1], until.year]));
  }
  return parts.join(' · ');
}

class LicenceBadge extends StatelessWidget {
  const LicenceBadge({super.key, required this.licence});
  final Object? licence;

  @override
  Widget build(BuildContext context) {
    final line = licenceBadgeLine(licence);
    if (line == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.secondary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.secondary.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.verified_outlined, color: AppColors.secondary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Licence checked by Reservd'), style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(line, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
