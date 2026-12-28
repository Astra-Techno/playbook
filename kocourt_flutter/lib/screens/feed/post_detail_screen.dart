import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'post_images.dart';
import 'post_menu.dart';
import '../../core/lang.dart';

class PostDetailScreen extends StatefulWidget {
  final int postId;
  const PostDetailScreen({super.key, required this.postId});

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  Map<String, dynamic>? _post;
  List<Map<String, dynamic>> _comments = [];
  bool _loading = true;
  String? _error;
  final _commentCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/posts/${widget.postId}');
      _post = Map<String, dynamic>.from(res.data['post'] ?? res.data);
      _comments = List<Map<String, dynamic>>.from(
        (_post!['comments'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      _error = null;
    } catch (error) {
      _error = Api.failureMessage(error, fallback: tr('Post could not be loaded.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _comment() async {
    if (_commentCtrl.text.trim().isEmpty) return;
    final auth = context.read<AuthProvider>();
    try {
      await Api().post('/posts/${widget.postId}/comment', data: {
        'user_id': auth.userId,
        'content': _commentCtrl.text.trim(),
      });
      _commentCtrl.clear();
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Comment not posted. Try again.')));
    }
  }

  // The api sends is_liked; user_liked is the older name.
  bool get _liked => _post?['is_liked'] == true || _post?['user_liked'] == true;

  Future<void> _like() async {
    final auth = context.read<AuthProvider>();
    try {
      await Api().post('/posts/${widget.postId}/like', data: {'user_id': auth.userId});
      _load();
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Could not update your like.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: AppLoader.page());
    if (_post == null) return Scaffold(appBar: AppBar(), body: Center(child: Text(_error ?? tr('Post not found'), textAlign: TextAlign.center)));

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(tr('Post'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [PostMenu(post: _post!, onRemoved: () => Navigator.of(context).maybePop())],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Author
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: AppColors.playerBorder,
                        child: Text((_post!['user_name'] ?? 'U')[0].toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_post!['user_name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                            Text(_post!['created_at'] ?? '', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if ('${_post!['content'] ?? ''}'.trim().isNotEmpty)
                    Text('${_post!['content']}'.trim(), style: const TextStyle(fontSize: 15, height: 1.5)),
                  for (final url in postImageUrls(_post!)) ...[
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(imageUrl: url, fit: BoxFit.cover),
                    ),
                  ],
                  const SizedBox(height: 16),
                  // Like button
                  Row(
                    children: [
                      GestureDetector(
                        onTap: _like,
                        child: Row(
                          children: [
                            Icon(_liked ? AppIcons.heartFilled : AppIcons.heart,
                                size: 20, color: _liked ? AppColors.error : AppColors.textMuted),
                            const SizedBox(width: 6),
                            Text('${_post!['likes_count'] ?? 0}', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Icon(AppIcons.messageCircle, size: 20, color: AppColors.textMuted),
                      const SizedBox(width: 6),
                      Text('${_comments.length}', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                    ],
                  ),
                  const Divider(height: 32),
                  // Comments
                  ..._comments.map((c) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: AppColors.playerBorder,
                          child: Text((c['user_name'] ?? 'U')[0].toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c['user_name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                              const SizedBox(height: 2),
                              Text(c['content'] ?? '', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )),
                ],
              ),
            ),
          ),
          // Comment input
          Container(
            padding: EdgeInsets.only(left: 20, right: 8, top: 8, bottom: MediaQuery.of(context).padding.bottom + 8),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.surfaceDim)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _commentCtrl,
                    decoration: InputDecoration(
                      hintText: tr('Add a comment...'),
                      filled: true,
                      fillColor: AppColors.surfaceDim,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Send comment'),onPressed: _comment, icon: const Icon(Icons.send_rounded, color: AppColors.playerPrimary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
