import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

class ReviewsScreen extends StatefulWidget {
  final int? courtId; // null = my reviews
  const ReviewsScreen({super.key, this.courtId});

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  List<Map<String, dynamic>> _reviews = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final courtId = widget.courtId;
    if (courtId == null || courtId < 1) {
      final signedIn = context.read<AuthProvider>().isLoggedIn;
      if (!signedIn) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = tr('Sign in to see your reviews.');
          });
        }
        return;
      }
    }
    try {
      final res = await Api().get('/reviews', params: reviewListParams(courtId: courtId));
      _reviews = List<Map<String, dynamic>>.from(
        (res.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      _error = null;
    } catch (e) {
      final message = Api.failureMessage(e);
      _error = message == 'court_id required' ? tr('Sign in to see your reviews.') : message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _edit(Map<String, dynamic> r) async {
    final saved = await ReviewSheet.show(
      context,
      courtId: int.tryParse('${r['court_id']}') ?? 0,
      userId: context.read<AuthProvider>().userId ?? 0,
      courtName: r['court_name']?.toString(),
      existing: r,
    );
    if (saved == true) {
      if (mounted) context.toastSuccess(tr('Review updated'));
      _load();
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: tr('Delete this review?'),
      body: trf('It is removed from {0} and its rating.', [r['court_name'] ?? 'the venue']),
      cancelLabel: tr('Keep'),
      confirmLabel: tr('Delete'),
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (ok != true || !mounted) return;
    try {
      await Api().delete('/reviews/${r['id']}');
      if (mounted) context.toastSuccess(tr('Review deleted'));
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Could not delete the review.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(widget.courtId != null && widget.courtId! > 0 ? tr('Reviews') : tr('Your reviews'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: _loading
          ? const AppLoader()
          : _error != null && _reviews.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextButton(onPressed: _load, child: Text(tr('Try again'))),
                    ],
                  ),
                )
              : _reviews.isEmpty
              ? Center(child: Text(tr('No reviews yet'), style: TextStyle(color: AppColors.textMuted)))
              : RefreshIndicator(
                  onRefresh: _load,
                  color: AppColors.playerPrimary,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: _reviews.length,
                    itemBuilder: (_, i) {
                      final r = _reviews[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.playerBorder)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: AppColors.playerBorder,
                                  child: Text((r['user_name'] ?? 'U')[0].toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Text(r['user_name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
                                Row(
                                  children: List.generate(5, (j) => Icon(
                                    j < (int.tryParse('${r['rating'] ?? 0}') ?? 0) ? AppIcons.star : Icons.star_border,
                                    size: 14,
                                    color: Colors.amber,
                                  )),
                                ),
                              ],
                            ),
                            if (r['court_name'] != null) ...[
                              const SizedBox(height: 4),
                              Text(r['court_name'], style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            ],
                            const SizedBox(height: 8),
                            Text(plainText(r['comment']), style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4)),
                            if (r['reply'] != null && r['reply'].toString().isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppColors.playerPrimary.withValues(alpha: 0.04),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border(left: BorderSide(color: AppColors.playerPrimary, width: 3)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(tr('Owner Reply'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 4),
                                    Text(plainText(r['reply']), style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                                  ],
                                ),
                              ),
                            ],
                            if (widget.courtId == null)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton(onPressed: () => _edit(r), child: Text(tr('Edit'))),
                                  TextButton(
                                    onPressed: () => _delete(r),
                                    style: TextButton.styleFrom(foregroundColor: AppColors.error),
                                    child: Text(tr('Delete')),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
