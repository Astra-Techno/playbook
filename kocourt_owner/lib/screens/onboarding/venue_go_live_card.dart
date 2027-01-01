import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../owner/owner_copy.dart';
import 'onboarding_fields.dart';
import '../help/help_screen.dart';

/// The owner's status card on a venue: private or public, what is missing, the first-week day,
/// KoCourt's note, and the one button that fits: send for a check, or Start taking bookings.
class VenueGoLiveCard extends StatefulWidget {
  final int courtId;
  final bool isOwner;

  /// Called after the state changes (for example the venue went public).
  final VoidCallback? onChanged;

  const VenueGoLiveCard({super.key, required this.courtId, required this.isOwner, this.onChanged});

  @override
  State<VenueGoLiveCard> createState() => _VenueGoLiveCardState();
}

class _VenueGoLiveCardState extends State<VenueGoLiveCard> {
  GoLiveStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/courts/${widget.courtId}/setup');
      if (!mounted) return;
      setState(() => _status = GoLiveStatus.fromJson(asMap(res.data)['setup']));
    } catch (_) {
      // The venue screen still works without the card (older server).
    }
  }

  Future<void> _post(String path, {String? confirmTitle, String? confirmBody, String? confirmLabel}) async {
    if (confirmTitle != null) {
      final ok = await AppConfirmDialog.show(context, title: confirmTitle, body: confirmBody ?? '', confirmLabel: confirmLabel ?? ot('Confirm'));
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final res = await Api().post('/courts/${widget.courtId}/$path');
      if (!mounted) return;
      final msg = asMap(res.data)['message'];
      if (msg is String) context.toastSuccess(ot(msg));
      setState(() => _status = GoLiveStatus.fromJson(asMap(res.data)['setup']));
      widget.onChanged?.call();
    } on DioException catch (e) {
      if (e.response?.statusCode == 409) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s == null) return const SizedBox.shrink();
    final private = !s.isPublic;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: private ? const Color(0xFFFFF7E8) : const Color(0xFFF1F8F3),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: private ? const Color(0xFFF0D9A8) : const Color(0xFFBFE3C9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ot(s.headline), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(ot(s.detail), style: const TextStyle(fontSize: 15, height: 1.4)),
          if (s.firstWeekDay != null && s.firstWeekDay! <= 14) ...[
            const SizedBox(height: 6),
            Text(otf('Day {0} of your first week', [s.firstWeekDay!]), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ],
          if (s.reviewNote != null && !s.isPublic) ...[
            const SizedBox(height: 8),
            Text(otf('KoCourt says: {0}', [s.reviewNote!]), style: const TextStyle(fontSize: 14, color: AppColors.error, fontWeight: FontWeight.w600)),
          ],
          if (s.changedSinceApproval) ...[
            const SizedBox(height: 8),
            Text(ot('The venue changed after the check, so pressing Start sends it for a quick check again.'), style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          ],
          if (private && s.missing.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(ot('Still needed:'), style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final m in s.missing) Text('• ${ot(m)}', style: const TextStyle(fontSize: 14, height: 1.4)),
          ],
          if (private)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpTopicScreen(topicId: 'first-week'))),
                child: Text(ot('How the first week works')),
              ),
            ),
          if (widget.isOwner && s.canSubmit) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _busy ? null : () => _post('submit-review'),
                child: Text(ot('Ask KoCourt to check it')),
              ),
            ),
          ],
          if (widget.isOwner && (s.canPublish || (s.state == 'approved' && s.changedSinceApproval))) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: _busy
                    ? null
                    : () => _post(
                          'publish',
                          confirmTitle: ot('Start taking bookings?'),
                          confirmBody: ot('Customers will be able to find this venue and book it. You can pause new bookings any time.'),
                          confirmLabel: ot('Start'),
                        ),
                child: Text(ot('Start taking bookings'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
