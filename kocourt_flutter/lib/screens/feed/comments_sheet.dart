import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

/// Comments in a bottom sheet, so reading or replying never leaves the feed.
/// Returns the new comment count when closed.
class CommentsSheet extends StatefulWidget {
  const CommentsSheet({super.key, required this.postId, required this.userId, this.onCount});

  final int postId;
  final Object? userId;
  /// Called with the comment total each time the list loads, so the feed card stays in step
  /// however the sheet is closed (drag, tap outside, back).
  final ValueChanged<int>? onCount;

  static Future<int?> open(BuildContext context, {required int postId, required Object? userId, ValueChanged<int>? onCount}) {
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => CommentsSheet(postId: postId, userId: userId, onCount: onCount),
    );
  }

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final _ctrl = TextEditingController();
  List<Map<String, dynamic>> _comments = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/posts/${widget.postId}');
      final post = res.data['post'] ?? res.data;
      final rows = List<Map<String, dynamic>>.from(((post is Map ? post['comments'] : null) ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
      if (mounted) {
        setState(() {
          _comments = rows;
          _loading = false;
          _error = null;
        });
        widget.onCount?.call(rows.length);
      }
    } catch (caught) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = Api.failureMessage(caught, fallback: tr('Comments could not be loaded.'));
        });
      }
    }
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await Api().post('/posts/${widget.postId}/comment', data: {'user_id': widget.userId, 'content': text});
      _ctrl.clear();
      await _load();
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: tr('Could not post your comment.')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _comments.length);
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.62,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Text(tr('Comments'), style: AppFonts.display(fontSize: 18)),
                    const SizedBox(width: 8),
                    if (!_loading) Text('${_comments.length}', style: AppFonts.score(fontSize: 16, color: AppColors.textMuted)),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _loading
                    ? const AppLoader()
                    : _error != null
                        ? Center(child: TextButton(onPressed: _load, child: Text(trf('{0} Try again', [_error]))))
                        : _comments.isEmpty
                            ? Center(child: Text(tr('No comments yet. Start the conversation.'), style: TextStyle(color: AppColors.textSecondary)))
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                                itemCount: _comments.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 14),
                                itemBuilder: (_, i) {
                                  final c = _comments[i];
                                  final name = '${c['user_name'] ?? 'Player'}';
                                  return Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: AppColors.playerPrimary.withValues(alpha: 0.1),
                                        child: Text(jerseyInitials(name), style: AppFonts.score(fontSize: 12, color: AppColors.playerPrimary)),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text.rich(TextSpan(children: [
                                              TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                              TextSpan(text: '  ${timeAgo(c['created_at'])}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                                            ])),
                                            const SizedBox(height: 2),
                                            Text('${c['content'] ?? ''}', style: const TextStyle(fontSize: 14, height: 1.4)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
              ),
              const Divider(height: 1),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(hintText: tr('Add a comment…'), isDense: true),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Send comment'),
                        onPressed: _sending ? null : _send,
                        icon: _sending
                            ? const AppSpinner(size: 18)
                            : const Icon(Icons.send_rounded, color: AppColors.playerPrimary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
