import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'group_chat_screen.dart';
import 'new_chat_screen.dart';
import '../../core/lang.dart';

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key, this.embedded = false});

  /// Shown as a tab inside Messages, which has its own title bar.
  final bool embedded;

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/chat/groups');
      _groups = List<Map<String, dynamic>>.from(
        (res.data['groups'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      _error = null;
    } catch (error) {
      _error = Api.failureMessage(error, fallback: tr('Could not load. Check your connection.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  void _openNewChat() async {
    final result = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const NewChatScreen()),
    );
    if (result != null && mounted) {
      _load();
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => GroupChatScreen(groupId: result)),
      );
    }
  }

  String _timeAgo(String? dateStr) => timeAgo(dateStr);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(tr('Chats')),
              centerTitle: false,
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openNewChat,
        backgroundColor: AppColors.playerPrimary,
        child: const Icon(Icons.edit_rounded, color: Colors.white),
      ),
      body: _loading
          ? const AppLoader()
          : _error != null && _groups.isEmpty
              ? LoadError(message: _error!, onRetry: () {
                  setState(() => _loading = true);
                  _load();
                })
              : _groups.isEmpty
              ? _buildEmpty()
              : RefreshIndicator(
                  onRefresh: _load,
                  color: AppColors.playerPrimary,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _groups.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: AppColors.surfaceDim, indent: 76),
                    itemBuilder: (_, i) => _buildGroupTile(_groups[i]),
                  ),
                ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.chat_bubble_outline_rounded, size: 48, color: AppColors.textDisabled),
          const SizedBox(height: 16),
          Text(tr('No conversations yet'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          Text(tr('Message players you have played or posted with'), style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _openNewChat, icon: const Icon(Icons.edit_rounded, size: 18), label: Text(tr('Start a chat'))),
        ],
      ),
    );
  }

  Widget _buildGroupTile(Map<String, dynamic> group) {
    final isDm = group['type'] == 'dm';
    final unread = int.tryParse('${group['unread_count'] ?? 0}') ?? 0;
    final hasUnread = unread > 0;
    final memberCount = int.tryParse('${group['member_count'] ?? 0}') ?? 0;

    // Display name & avatar
    String name;
    String? avatarUrl;
    if (isDm && group['dm_user'] != null) {
      name = group['dm_user']['name'] ?? tr('User');
      avatarUrl = group['dm_user']['avatar_url'];
    } else {
      name = group['name'] ?? tr('Group');
      avatarUrl = group['icon_url'];
    }

    final lastMsg = plainText(group['last_message']);
    final lastAt = group['last_message_at'];
    final lastSender = group['last_message_sender'] ?? '';
    final lastImage = group['last_message_image'];

    String subtitle;
    if (lastMsg.toString().isNotEmpty) {
      subtitle = isDm ? lastMsg : '$lastSender: $lastMsg';
    } else if (lastImage != null && lastImage.toString().isNotEmpty) {
      subtitle = isDm ? tr('📷 Photo') : trf('{0}: 📷 Photo', [lastSender]);
    } else {
      subtitle = isDm ? tr('Start chatting') : tr('No messages yet');
    }

    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => GroupChatScreen(groupId: group['id'])),
        ).then((_) => _load());
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            // Avatar
            CircleAvatar(
              radius: 26,
              backgroundColor: isDm ? AppColors.playerBorder : AppColors.playerPrimary.withValues(alpha: 0.12),
              backgroundImage: avatarUrl != null ? NetworkImage(avatarUrl) : null,
              child: avatarUrl == null
                  ? isDm
                      ? Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.playerPrimary),
                        )
                      : const Icon(Icons.group_rounded, color: AppColors.playerPrimary, size: 24)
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
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                style: TextStyle(fontSize: 15, fontWeight: hasUnread ? FontWeight.w800 : FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (!isDm) ...[
                              const SizedBox(width: 6),
                              StatusTag(trf('Squad {0}', [memberCount]), tone: TagTone.muted),
                            ],
                          ],
                        ),
                      ),
                      if (lastAt != null)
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
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (group['muted'] == 1) ...[
                        Icon(Icons.notifications_off_rounded, size: 14, color: AppColors.textMuted),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          subtitle,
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
                          constraints: const BoxConstraints(minWidth: 22),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(color: AppColors.playerPrimary, borderRadius: BorderRadius.circular(11)),
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            textAlign: TextAlign.center,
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
