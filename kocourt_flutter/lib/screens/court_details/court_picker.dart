import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../home/home_logic.dart' show hourLabel;
import 'day_board.dart';

/// Step 3 on the venue page: every court with its price for the chosen hours, or why it isn't free.
class CourtPicker extends StatelessWidget {
  const CourtPicker({super.key, required this.courts, required this.chosen, required this.onPick});

  /// Empty until a time is chosen.
  final List<CourtOption> courts;
  final CourtOption? chosen;
  final ValueChanged<CourtOption> onPick;

  static String note(CourtOption c) {
    if (c.taken.isNotEmpty) return tr('Not free at {0}', [c.taken.map(hourLabel).join(', ')]);
    if (c.locked.isNotEmpty) return tr('For members');
    return c.left != null ? tr('{0} left', [c.left]) : tr('Free');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Pick a court'), style: AppFonts.display(fontSize: 16)),
        const SizedBox(height: 8),
        if (courts.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.surfaceDim, borderRadius: BorderRadius.circular(16)),
            child: Text(tr('Pick a time to see which courts are free.'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          )
        else ...[
          if (!courts.any((c) => c.free))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(tr('No single court is free for all of these hours. Try fewer hours.'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            ),
          for (final c in courts) _row(context, c),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, CourtOption c) {
    final brand = context.brand.primary;
    final picked = chosen != null && chosen!.id == c.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: c.free,
        selected: picked,
        enabled: c.free,
        child: Material(
          color: picked ? brand.withValues(alpha: 0.06) : (c.free ? Colors.white : AppColors.surfaceDim),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: picked ? brand : AppColors.border, width: picked ? 2 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: c.free ? () => onPick(c) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(picked ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      size: 22, color: picked ? brand : AppColors.textDisabled),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.free ? AppColors.textPrimary : AppColors.textMuted)),
                        Text(note(c),
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.free ? AppColors.secondary : AppColors.textMuted)),
                      ],
                    ),
                  ),
                  if (c.free) Text(rupees(c.total), style: AppFonts.score(fontSize: 17, color: AppColors.textPrimary)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A full hour: take the next free one here, or see venues nearby that are free then.
class FullHourCard extends StatelessWidget {
  const FullHourCard({super.key, required this.hour, required this.next, required this.onTakeNext, this.onNearby});

  final int hour;
  final int? next;
  final VoidCallback onTakeNext;

  /// Null when the venue has no map position to look around.
  final VoidCallback? onNearby;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(tr('{0} is full here.', [hourLabel(hour)]), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (next != null) FilledButton(onPressed: onTakeNext, child: Text(tr('Take {0} instead', [hourLabel(next!)]))),
              if (onNearby != null) OutlinedButton(onPressed: onNearby, child: Text(tr('See venues free at {0}', [hourLabel(hour)]))),
            ],
          ),
        ],
      ),
    );
  }
}
