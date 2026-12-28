import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../app_loader.dart';
import 'package:flutter/services.dart';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../reviews/review_body.dart';
import '../forms/app_sheet.dart';
import '../forms/app_text_field.dart';
import '../forms/form_gap.dart';

class ReviewSheet extends StatefulWidget {
  final int courtId;
  final int userId;
  final String? courtName;
  final int? bookingId;

  /// Set to edit an existing review instead of adding one.
  final Map<String, dynamic>? existing;

  const ReviewSheet({super.key, required this.courtId, required this.userId, this.courtName, this.bookingId, this.existing});

  static Future<bool?> show(BuildContext context,
      {required int courtId, required int userId, String? courtName, int? bookingId, Map<String, dynamic>? existing}) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReviewSheet(courtId: courtId, userId: userId, courtName: courtName, bookingId: bookingId, existing: existing),
    );
  }

  @override
  State<ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<ReviewSheet> {
  int _rating = 0;
  final _commentController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _rating = (int.tryParse('${existing['rating'] ?? 0}') ?? 0).clamp(0, 5);
      _commentController.text = plainText(existing['comment']);
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_rating == 0) return;

    final courtId = positiveId(widget.courtId);
    if (courtId == null) {
      setState(() => _error = 'This venue could not be identified.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    final existingIdOrNull = positiveId(widget.existing?['id']);
    try {
      final existingId = existingIdOrNull;
      if (existingId != null) {
        await Api().put('/reviews/$existingId', data: {'rating': _rating, 'comment': _commentController.text});
      } else {
        await Api().post('/reviews', data: reviewRequestBody(
          courtId: courtId,
          rating: _rating,
          comment: _commentController.text,
          bookingId: positiveId(widget.bookingId),
          userId: positiveId(widget.userId),
        ));
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      // Already reviewed (one review per venue): close with false, so the caller
      // stops asking instead of showing the same error again.
      if (existingIdOrNull == null && e is DioException && e.response?.statusCode == 409) {
        Navigator.pop(context, false);
        return;
      }
      setState(() {
        _submitting = false;
        _error = Api.failureMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSheetScaffold(
      child: FormGap(
        children: [
          Text(
            'Rate ${widget.courtName ?? 'this venue'}',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: context.brand.ink),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final filled = i < _rating;
              return Semantics(
                label: '${i + 1} ${i == 0 ? 'star' : 'stars'}',
                button: true,
                selected: _rating == i + 1,
                excludeSemantics: true,
                child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _rating = i + 1);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: AnimatedScale(
                    scale: filled ? 1.2 : 1.0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      filled ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: 40,
                      color: filled ? AppColors.accent : AppColors.textDisabled,
                    ),
                  ),
                ),
                ),
              );
            }),
          ),
          Center(
            child: Text(
              _rating == 0
                  ? 'Tap to rate'
                  : ['', 'Poor', 'Fair', 'Good', 'Great', 'Excellent'][_rating],
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: _rating == 0 ? AppColors.textMuted : AppColors.accent,
              ),
            ),
          ),
          AppTextField(
            controller: _commentController,
            hint: 'Share your experience (optional)',
            maxLines: 3,
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _rating == 0 || _submitting ? null : _submit,
              child: _submitting
                  ? const AppSpinner(color: Colors.white)
                  : Text(widget.existing != null ? 'Save review' : 'Submit review', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}
