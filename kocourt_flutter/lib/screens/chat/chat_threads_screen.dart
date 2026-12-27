import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'chat_screen.dart';
import '../../core/lang.dart';

class ChatThreadsScreen extends StatefulWidget {
  const ChatThreadsScreen({super.key, this.embedded = false});

  /// Shown as a tab inside Messages, which has its own title bar.
  final bool embedded;

  @override
  State<ChatThreadsScreen> createState() => _ChatThreadsScreenState();
}

class _ChatThreadsScreenState extends State<ChatThreadsScreen> {
  List<Map<String, dynamic>> _threads = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadThreads();
  }

  Future<void> _loadThreads() async {
    try {
      final res = await Api().get('/messages/threads');
      _threads = List<Map<String, dynamic>>.from(
        (res.data['threads'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      _error = null;
    } catch (error) {
      _error = Api.failureMessage(error, fallback: tr('Could not load. Check your connection.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  String _timeAgo(String? dateStr) => timeAgo(dateStr);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(tr('Chats with venues'), style: TextStyle(fontWeight: FontWeight.w800)),
              centerTitle: false,
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
      body: _loading
          ? const AppLoader()
          : _error != null && _threads.isEmpty
              ? LoadError(message: _error!, onRetry: () {
                  setState(() => _loading = true);
                  _loadThreads();
                })
              : _threads.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(AppIcons.messageCircle, size: 48, color: AppColors.textDisabled),
                      const SizedBox(height: 16),
                      Text(
                        tr('No conversations yet'),
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tr('Messages from bookings will appear here'),
                        style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () async {
                    setState(() => _loading = true);
                    await _loadThreads();
                  },
                  color: AppColors.playerPrimary,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _threads.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: AppColors.surfaceDim, indent: 76),
                    itemBuilder: (_, i) => _buildThread(_threads[i]),
                  ),
                ),
    );
  }

  Widget _buildThread(Map<String, dynamic> thread) {
    final unread = int.tryParse('${thread['unread_count'] ?? 0}') ?? 0;
    final hasUnread = unread > 0;
    final otherName = thread['other_user_name'] ?? tr('Player');
    final otherAvatar = thread['other_user_avatar'];
    final courtName = thread['court_name'] ?? '';
    final lastMessage = plainText(thread['last_message']);
    final lastAt = thread['last_at'];

    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChatScreen(
              bookingId: thread['booking_id'],
              courtName: courtName,
              otherUserName: otherName,
              receiverId: thread['other_user_id'],
            ),
          ),
        ).then((_) => _loadThreads());
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            // Avatar
            CircleAvatar(
              radius: 26,
              backgroundColor: AppColors.playerBorder,
              backgroundImage: otherAvatar != null ? NetworkImage(otherAvatar) : null,
              child: otherAvatar == null
                  ? Text(
                      otherName[0].toUpperCase(),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.playerPrimary),
                    )
                  : null,
            ),
            const SizedBox(width: 14),
            // Content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          otherName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: hasUnread ? FontWeight.w800 : FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        _timeAgo(lastAt),
                        style: TextStyle(
                          fontSize: 12,
                          color: hasUnread ? AppColors.playerPrimary : AppColors.textMuted,
                          fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    courtName,
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w500),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          lastMessage,
                          style: TextStyle(
                            fontSize: 13,
                            color: hasUnread ? AppColors.playerInk : AppColors.textSecondary,
                            fontWeight: hasUnread ? FontWeight.w600 : FontWeight.w400,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (hasUnread) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: const BoxDecoration(
                            color: AppColors.playerPrimary,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            unread > 9 ? '9+' : '$unread',
                            style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
