import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'new_chat_screen.dart';
import '../../core/lang.dart';

class GroupInfoScreen extends StatefulWidget {
  final int groupId;
  const GroupInfoScreen({super.key, required this.groupId});

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  Map<String, dynamic>? _group;
  List<Map<String, dynamic>> _members = [];
  bool _loading = true;
  String? _error;
  bool _isMuted = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/chat/groups/${widget.groupId}');
      final group = Map<String, dynamic>.from(res.data['group'] ?? {});
      final members = List<Map<String, dynamic>>.from(
        (group['members'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      if (mounted) {
        setState(() {
          _group = group;
          _members = members;
          _loading = false;
          // Find current user's mute status
          final auth = context.read<AuthProvider>();
          final me = members.where((m) => m['id'] == auth.userId).firstOrNull;
          _isMuted = me?['muted'] == 1 || me?['muted'] == true;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = Api.failureMessage(error, fallback: tr('Chat info could not be loaded.'));
        });
      }
    }
  }

  /// The other player in a DM.
  Map<String, dynamic>? get _partner {
    final me = context.read<AuthProvider>().userId;
    return _members.where((m) => '${m['id']}' != '$me').firstOrNull;
  }

  bool get _blockedByMe => _group?['blocked_by_me'] == true;

  Future<void> _toggleBlock() async {
    final partner = _partner;
    final id = int.tryParse('${partner?['id']}');
    if (id == null) return;
    final name = '${partner?['name'] ?? 'this player'}';
    if (!_blockedByMe) {
      final ok = await AppConfirmDialog.show(
        context,
        title: trf('Block {0}?', [name]),
        body: trf('Neither of you can send messages in this chat, and {0} will not find you in chat search. You can unblock them here later.', [name]),
        confirmLabel: tr('Block'),
        cancelLabel: tr('Keep chatting'),
        destructive: true,
        icon: Icons.block_rounded,
      );
      if (ok != true || !mounted) return;
    }
    try {
      final res = _blockedByMe
          ? await Api().delete('/chat/blocks/$id')
          : await Api().post('/chat/blocks', data: {'user_id': id});
      if (!mounted) return;
      context.toastSuccess('${res.data['message'] ?? 'Saved.'}');
      _load();
    } catch (_) {
      // The API layer shows the error.
    }
  }

  Future<void> _report() async {
    final partner = _partner;
    final id = int.tryParse('${partner?['id']}');
    if (id == null) return;
    final reasons = {
      'spam': tr('Spam or ads'),
      'abuse': tr('Abusive language'),
      'harassment': tr('Harassment or threats'),
      'fake': tr('Fake profile'),
      'other': tr('Something else'),
    };
    var reason = 'spam';
    var alsoBlock = true;
    var sending = false;
    final details = TextEditingController();
    final sent = await showAppSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(trf('Report {0}', [partner?['name'] ?? 'player']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(tr('The Reservd team reads every report. The player is not told who reported them.'),
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.35)),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: reason,
              onChanged: (v) => setSheet(() => reason = v ?? reason),
              child: Column(
                children: [
                  for (final e in reasons.entries)
                    RadioListTile<String>(value: e.key, title: Text(e.value), dense: true, contentPadding: EdgeInsets.zero),
                ],
              ),
            ),
            TextField(
              controller: details,
              maxLength: 500,
              maxLines: 3,
              decoration: InputDecoration(labelText: tr('What happened? (optional)')),
            ),
            CheckboxListTile(
              value: alsoBlock,
              onChanged: (v) => setSheet(() => alsoBlock = v ?? alsoBlock),
              title: Text(tr('Also block this player')),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      setSheet(() => sending = true);
                      try {
                        final res = await Api().post('/chat/reports', data: {
                          'user_id': id,
                          'reason': reason,
                          'details': details.text.trim(),
                          'group_id': widget.groupId,
                          'block': alsoBlock,
                        });
                        if (!ctx.mounted) return;
                        ctx.toastSuccess('${res.data['message'] ?? 'Reported.'}');
                        Navigator.pop(ctx, true);
                      } catch (_) {
                        if (ctx.mounted) setSheet(() => sending = false);
                      }
                    },
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              child: Text(sending ? tr('Sending...') : tr('Send report')),
            ),
          ],
        ),
      ),
    );
    details.dispose();
    if (sent == true && mounted) _load();
  }

  bool _isAdmin() {
    final auth = context.read<AuthProvider>();
    return _members.any((m) => m['id'] == auth.userId && m['role'] == 'admin');
  }

  Future<void> _editGroup() async {
    final nameCtrl = TextEditingController(text: _group?['name'] ?? '');
    final descCtrl = TextEditingController(text: _group?['description'] ?? '');

    final result = await showAppSheet<Map<String, String>>(
      context: context,
      builder: (ctx) => FormGap(
        children: [
          Text(tr('Edit group'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink)),
          AppTextField(controller: nameCtrl, label: tr('Group name')),
          AppTextField(controller: descCtrl, label: tr('Description'), maxLines: 3),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, {
                    'name': nameCtrl.text.trim(),
                    'description': descCtrl.text.trim(),
                  }),
                  child: Text(tr('Save')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();

    if (result != null && result['name']!.isNotEmpty) {
      try {
        await Api().put('/chat/groups/${widget.groupId}', data: result);
        _load();
      } catch (error) {
        if (mounted) context.toastError(Api.failureMessage(error));
      }
    }
  }

  Future<void> _addMembers() async {
    final result = await Navigator.push<List<int>>(
      context,
      MaterialPageRoute(builder: (_) => NewChatScreen(pickOnly: true, excludeIds: _members.map((m) => m['id'] as int).toList())),
    );
    if (result != null && result.isNotEmpty) {
      try {
        await Api().post('/chat/groups/${widget.groupId}/members', data: {'user_ids': result});
        _load();
      } catch (error) {
        if (mounted) context.toastError(Api.failureMessage(error));
      }
    }
  }

  Future<void> _removeMember(int userId, String name) async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: tr('Remove member'),
      body: trf('Remove {0} from this group?', [name]),
      confirmLabel: tr('Remove'),
      destructive: true,
      icon: Icons.person_remove_rounded,
    );
    if (confirm == true) {
      try {
        await Api().delete('/chat/groups/${widget.groupId}/members/$userId');
        _load();
      } catch (error) {
        if (mounted) context.toastError(Api.failureMessage(error));
      }
    }
  }

  Future<void> _leaveGroup() async {
    final userId = context.read<AuthProvider>().userId;
    final confirm = await AppConfirmDialog.show(
      context,
      title: tr('Leave group'),
      body: tr('Are you sure you want to leave this group?'),
      confirmLabel: tr('Leave'),
      destructive: true,
      icon: Icons.logout_rounded,
    );
    if (confirm == true) {
      try {
        await Api().delete('/chat/groups/${widget.groupId}/members/$userId');
        if (mounted) {
          Navigator.pop(context);
          Navigator.pop(context);
        }
      } catch (error) {
        if (mounted) context.toastError(Api.failureMessage(error));
      }
    }
  }

  Future<void> _toggleMute() async {
    try {
      await Api().put('/chat/groups/${widget.groupId}/mute', data: {'muted': !_isMuted});
      if (mounted) setState(() => _isMuted = !_isMuted);
      HapticFeedback.selectionClick();
    } catch (error) {
        if (mounted) context.toastError(Api.failureMessage(error));
      }
  }

  Future<void> _deleteGroup() async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: tr('Delete group'),
      body: tr('This will permanently delete the group and all messages.'),
      confirmLabel: tr('Delete'),
      destructive: true,
      icon: Icons.delete_forever_rounded,
    );
    if (confirm == true) {
      try {
        await Api().delete('/chat/groups/${widget.groupId}');
        if (mounted) {
          Navigator.pop(context);
          Navigator.pop(context);
        }
      } catch (error) {
        if (mounted) context.toastError(Api.failureMessage(error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isDm = _group?['type'] == 'dm';
    final isAdmin = _isAdmin();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(isDm ? tr('Chat Info') : tr('Group Info'), style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (isAdmin && !isDm)
            IconButton(
              tooltip: tr('Edit group'),icon: const Icon(Icons.edit_rounded, size: 20), onPressed: _editGroup),
        ],
      ),
      body: _loading
          ? const AppLoader()
          : _group == null
              ? LoadError(message: _error ?? tr('Chat info could not be loaded.'), onRetry: () {
                  setState(() => _loading = true);
                  _load();
                })
          : ListView(
              children: [
                // Group header
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 40,
                        backgroundColor: AppColors.playerPrimary.withValues(alpha: 0.12),
                        backgroundImage: _group?['icon_url'] != null ? NetworkImage(_group!['icon_url']) : null,
                        child: _group?['icon_url'] == null
                            ? Icon(isDm ? Icons.person_rounded : Icons.group_rounded, size: 36, color: AppColors.playerPrimary)
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _group?['name'] ?? (isDm ? (_members.where((m) => m['id'] != auth.userId).firstOrNull?['name'] ?? tr('Chat')) : tr('Group')),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                        textAlign: TextAlign.center,
                      ),
                      if (_group?['description'] != null && _group!['description'].toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(_group!['description'], style: TextStyle(color: AppColors.textSecondary, fontSize: 14), textAlign: TextAlign.center),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        isDm ? tr('Only the two of you see this chat') : '${_members.length} members',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                      ),
                    ],
                  ),
                ),

                // Actions
                Divider(color: AppColors.surfaceDim, height: 1),
                ListTile(
                  leading: Icon(_isMuted ? Icons.notifications_off_rounded : Icons.notifications_rounded, color: AppColors.textSecondary),
                  title: Text(_isMuted ? tr('Unmute notifications') : tr('Mute notifications')),
                  onTap: _toggleMute,
                ),
                if (!isDm) ...[
                  Divider(color: AppColors.surfaceDim, height: 1),

                  // Members header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: Row(
                      children: [
                        Text(tr('Members'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                        const Spacer(),
                        if (isAdmin)
                          GestureDetector(
                            onTap: _addMembers,
                            child: Row(
                              children: [
                                const Icon(Icons.person_add_rounded, size: 16, color: AppColors.playerPrimary),
                                const SizedBox(width: 4),
                                Text(tr('Add'), style: TextStyle(color: AppColors.playerPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Members list
                  ...(_members.map((m) {
                    final isMe = m['id'] == auth.userId;
                    final memberIsAdmin = m['role'] == 'admin';
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppColors.playerBorder,
                        backgroundImage: m['avatar_url'] != null ? NetworkImage(m['avatar_url']) : null,
                        child: m['avatar_url'] == null
                            ? Text(
                                (m['name'] ?? '?')[0].toUpperCase(),
                                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.playerPrimary),
                              )
                            : null,
                      ),
                      title: Row(
                        children: [
                          Flexible(child: Text(isMe ? tr('You') : (m['name'] ?? tr('User')), style: const TextStyle(fontWeight: FontWeight.w600))),
                          if (memberIsAdmin) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: AppColors.playerPrimary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
                              child: Text(tr('Admin'), style: TextStyle(fontSize: 12, color: AppColors.playerPrimary, fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ],
                      ),
                      trailing: isAdmin && !isMe
                          ? IconButton(
                            tooltip: tr('Remove member'),
                              icon: Icon(Icons.remove_circle_outline_rounded, color: AppColors.error, size: 20),
                              onPressed: () => _removeMember(m['id'], m['name'] ?? tr('User')),
                            )
                          : null,
                    );
                  })),
                ],

                // Leave / Delete
                const SizedBox(height: 24),
                Divider(color: AppColors.surfaceDim, height: 1),
                if (!isDm)
                  ListTile(
                    leading: const Icon(Icons.exit_to_app_rounded, color: AppColors.error),
                    title: Text(tr('Leave group'), style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
                    onTap: _leaveGroup,
                  ),
                if (isDm) ...[
                  ListTile(
                    leading: Icon(_blockedByMe ? Icons.check_circle_outline_rounded : Icons.block_rounded, color: AppColors.error),
                    title: Text(_blockedByMe ? tr('Unblock this player') : tr('Block this player'),
                        style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
                    subtitle: Text(_blockedByMe ? tr('You blocked them. Neither of you can message here.') : tr('Stop messages both ways')),
                    onTap: _toggleBlock,
                  ),
                  ListTile(
                    leading: const Icon(Icons.flag_outlined, color: AppColors.error),
                    title: Text(tr('Report this player'), style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
                    subtitle: Text(tr('Sent to the Reservd team')),
                    onTap: _report,
                  ),
                ],
                if (isAdmin && !isDm)
                  ListTile(
                    leading: const Icon(Icons.delete_rounded, color: AppColors.error),
                    title: Text(tr('Delete group'), style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
                    onTap: _deleteGroup,
                  ),
                const SizedBox(height: 32),
              ],
            ),
    );
  }
}
