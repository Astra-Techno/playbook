// A taken hour on a court's page: "7 – 8 PM is full. Want a message if it frees up?" (step 5 Saved board).
// Tell me watches the hour (POST /places/{id}/watch); the next free hour is offered too.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';

import '../../core/lang.dart';
import '../saved/saved_logic.dart';

/// Shows the sheet for [hour] on [date] (yyyy-MM-dd). [spaceName] is the court the customer is looking at,
/// and [manySpaces] says whether "Any court" means something. [nextFree] is the next free hour's label, if any.
Future<void> showFullSlotSheet(
  BuildContext context, {
  required int placeId,
  required String date,
  required int hour,
  int? spaceId,
  String? spaceName,
  bool manySpaces = false,
  String? nextFree,
  VoidCallback? onPickNext,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surfaceWhite,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _FullSlotSheet(
      placeId: placeId,
      date: date,
      hour: hour,
      spaceId: spaceId,
      spaceName: spaceName,
      manySpaces: manySpaces,
      nextFree: nextFree,
      onPickNext: onPickNext,
    ),
  );
}

class _FullSlotSheet extends StatefulWidget {
  const _FullSlotSheet({
    required this.placeId,
    required this.date,
    required this.hour,
    this.spaceId,
    this.spaceName,
    required this.manySpaces,
    this.nextFree,
    this.onPickNext,
  });
  final int placeId, hour;
  final String date;
  final int? spaceId;
  final String? spaceName;
  final bool manySpaces;
  final String? nextFree;
  final VoidCallback? onPickNext;

  @override
  State<_FullSlotSheet> createState() => _FullSlotSheetState();
}

class _FullSlotSheetState extends State<_FullSlotSheet> {
  late bool _anyCourt = widget.manySpaces;
  bool _saving = false;
  bool _done = false;

  Future<void> _watch() async {
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) {
      Navigator.pop(context);
      context.push('/login?return=1&reason=watch');
      return;
    }
    setState(() => _saving = true);
    try {
      await Api().post('/places/${widget.placeId}/watch', data: {
        'day': widget.date,
        'start_hour': widget.hour,
        'end_hour': widget.hour + 1,
        if (!_anyCourt && widget.spaceId != null) 'sub_court_id': widget.spaceId,
      });
      if (mounted) setState(() => _done = true);
    } catch (_) {
      // The error bus shows the server's reason (ten watches, a passed day…).
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hours = hoursLabel(widget.hour, widget.hour + 1);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_done ? tr("We'll tell you") : trf('{0} is full', [hours]),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            Text(
              _done
                  ? tr('If someone cancels, we send you a message straight away. The first to book gets it. See it in Saved.')
                  : tr('Want a message if it frees up? The first to book gets it.'),
              style: const TextStyle(fontSize: 14.5, height: 1.4, color: AppColors.textSecondary),
            ),
            if (!_done && widget.manySpaces) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(tr('Any court')),
                    selected: _anyCourt,
                    onSelected: (_) => setState(() => _anyCourt = true),
                  ),
                  if (widget.spaceName != null)
                    ChoiceChip(
                      label: Text(trf('Only {0}', [widget.spaceName])),
                      selected: !_anyCourt,
                      onSelected: (_) => setState(() => _anyCourt = false),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            if (_done)
              SizedBox(
                height: 52,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('Done')),
                ),
              )
            else ...[
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  key: const ValueKey('watch_tell_me'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: AppColors.primary,
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _saving ? null : _watch,
                  icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.notifications_active_outlined),
                  label: Text(tr('Tell me')),
                ),
              ),
              if (widget.nextFree != null && widget.onPickNext != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 48,
                  child: TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onPickNext!();
                    },
                    child: Text(trf('Pick {0} instead', [widget.nextFree])),
                  ),
                ),
              ] else if (widget.nextFree == null) ...[
                const SizedBox(height: 10),
                Text(tr('No later hour is free today. Try another date.'),
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
