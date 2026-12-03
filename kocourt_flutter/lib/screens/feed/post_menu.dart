import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

const _reasons = {
  'spam': 'Spam or advertising',
  'abuse': 'Abusive or harassing',
  'inappropriate': 'Inappropriate content',
  'other': 'Something else',
};

/// The ⋯ on a post: delete your own, report someone else's. [onRemoved] runs when the
/// post should leave the list (deleted, or reported so this player no longer sees it).
class PostMenu extends StatelessWidget {
  const PostMenu({super.key, required this.post, required this.onRemoved});
  final Map<String, dynamic> post;
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) return const SizedBox.shrink();
    final mine = '${post['user_id']}' == '${auth.userId}';
    return PopupMenuButton<String>(
      tooltip: 'Post options',
      icon: const Icon(Icons.more_horiz_rounded, color: AppColors.textMuted),
      onSelected: (choice) => choice == 'delete' ? _delete(context) : _report(context),
      itemBuilder: (_) => [
        mine
            ? const PopupMenuItem(value: 'delete', child: Text('Delete post'))
            : const PopupMenuItem(value: 'report', child: Text('Report post')),
      ],
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Delete this post?',
      body: 'It is removed for everyone, with its likes and comments.',
      cancelLabel: 'Keep',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (ok != true || !context.mounted) return;
    try {
      await Api().delete('/posts/${post['id']}');
      if (context.mounted) context.toastSuccess('Post deleted');
      onRemoved();
    } catch (error) {
      if (context.mounted) context.toastError(Api.failureMessage(error, fallback: 'Could not delete the post.'));
    }
  }

  Future<void> _report(BuildContext context) async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Why are you reporting this post?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            for (final r in _reasons.entries)
              ListTile(title: Text(r.value), onTap: () => Navigator.pop(sheet, r.key)),
          ],
        ),
      ),
    );
    if (reason == null || !context.mounted) return;
    try {
      final res = await Api().post('/posts/${post['id']}/report', data: {'reason': reason});
      if (context.mounted) context.toastSuccess('${res.data['message'] ?? 'Thanks for reporting.'}');
      onRemoved();
    } catch (error) {
      if (context.mounted) context.toastError(Api.failureMessage(error, fallback: 'Could not send the report.'));
    }
  }
}
