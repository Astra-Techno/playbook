import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

/// Used for:
/// 1. Creating a new DM or group (default)
/// 2. Picking members to add to an existing group (pickOnly=true)
class NewChatScreen extends StatefulWidget {
  final bool pickOnly;
  final List<int> excludeIds;

  const NewChatScreen({super.key, this.pickOnly = false, this.excludeIds = const []});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _allConnected = [];
  List<Map<String, dynamic>> _filtered = [];
  final Set<int> _selected = {};
  bool _loading = true;
  String? _error;
  bool _isGroup = false;
  bool _creating = false;
  final _nameCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadConnectedUsers();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConnectedUsers() async {
    try {
      // Load all connected users (no query = returns all connections)
      final res = await Api().get('/chat/users/search', params: {'q': ''});
      final users = List<Map<String, dynamic>>.from(
        (res.data['users'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      if (widget.excludeIds.isNotEmpty) {
        users.removeWhere((u) => widget.excludeIds.contains(u['id']));
      }
      if (mounted) {
        setState(() {
          _allConnected = users;
          _filtered = users;
          _loading = false;
          _error = null;
        });
      }
    } catch (error) {
      // A failed load must not read as "No connections yet".
      if (mounted) {
        setState(() {
          _loading = false;
          _error = Api.failureMessage(error, fallback: tr('Could not load your connections.'));
        });
      }
    }
  }

  void _onSearchChanged(String q) {
    final query = q.trim().toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filtered = _allConnected;
      } else {
        _filtered = _allConnected.where((u) {
          final name = (u['name'] ?? '').toString().toLowerCase();
          return name.contains(query);
        }).toList();
      }
    });
  }

  void _toggleUser(int userId) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selected.contains(userId)) {
        _selected.remove(userId);
      } else {
        _selected.add(userId);
      }
      if (_selected.length > 1) _isGroup = true;
    });
  }

  Future<void> _create() async {
    if (_selected.isEmpty) return;

    if (widget.pickOnly) {
      Navigator.pop(context, _selected.toList());
      return;
    }

    // DM
    if (!_isGroup && _selected.length == 1) {
      setState(() => _creating = true);
      try {
        final res = await Api().post('/chat/groups', data: {
          'type': 'dm',
          'member_ids': _selected.toList(),
        });
        final groupId = res.data['group_id'];
        if (mounted) Navigator.pop(context, groupId);
      } catch (error) {
        if (mounted) {
          setState(() => _creating = false);
          context.toastError(Api.failureMessage(error, fallback: tr('Could not start the chat.')));
        }
      }
      return;
    }

    // Group
    if (_nameCtrl.text.trim().isEmpty) {
      context.toastError(tr('Enter a group name'));
      return;
    }

    setState(() => _creating = true);
    try {
      final res = await Api().post('/chat/groups', data: {
        'type': 'group',
        'name': _nameCtrl.text.trim(),
        'member_ids': _selected.toList(),
      });
      final groupId = res.data['group_id'];
      if (mounted) Navigator.pop(context, groupId);
    } catch (error) {
      if (mounted) {
        setState(() => _creating = false);
        context.toastError(Api.failureMessage(error, fallback: tr('Could not create the group.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.pickOnly ? tr('Add Members') : (_isGroup ? tr('New Group') : tr('New Chat'));

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (_selected.isNotEmpty)
            TextButton(
              onPressed: _creating ? null : _create,
              child: _creating
                  ? const AppSpinner()
                  : Text(
                      widget.pickOnly ? trf('Add ({0})', [_selected.length]) : (_isGroup ? tr('Create') : tr('Chat')),
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.playerPrimary),
                    ),
            ),
        ],
      ),
      body: Column(
        children: [
          // Group name
          if (_isGroup && !widget.pickOnly)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: tr('Group name')),
              ),
            ),

          // Selected chips
          if (_selected.isNotEmpty)
            SizedBox(
              height: 50,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                children: _selected.map((id) {
                  final user = _allConnected.where((u) => u['id'] == id).firstOrNull;
                  final name = user?['name'] ?? tr('User');
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Chip(
                      label: Text(name, style: const TextStyle(fontSize: 12)),
                      deleteIcon: const Icon(Icons.close, size: 16),
                      onDeleted: () => _toggleUser(id),
                      backgroundColor: AppColors.playerPrimary.withValues(alpha: 0.1),
                      side: BorderSide.none,
                    ),
                  );
                }).toList(),
              ),
            ),

          // Search filter
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: tr('Search by name'),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                filled: true,
                fillColor: AppColors.playerSurface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
          ),

          // Group checkbox
          if (!widget.pickOnly && _selected.length <= 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Checkbox(
                    value: _isGroup,
                    onChanged: (v) => setState(() => _isGroup = v ?? false),
                    activeColor: AppColors.playerPrimary,
                  ),
                  Text(tr('Create group chat'), style: TextStyle(fontSize: 14)),
                ],
              ),
            ),

          // Results
          Expanded(
            child: _loading
                ? const AppLoader()
                : _error != null && _allConnected.isEmpty
                    ? LoadError(message: _error!, onRetry: () {
                        setState(() => _loading = true);
                        _loadConnectedUsers();
                      })
                    : _allConnected.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.people_outline_rounded, size: 56, color: AppColors.textDisabled),
                              const SizedBox(height: 16),
                              Text(tr('No connections yet'),
                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.textSecondary)),
                              const SizedBox(height: 8),
                              Text(
                                tr('You can chat with people you\'ve played with, share a venue membership, or interacted with on posts.'),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _filtered.isEmpty
                        ? Center(
                            child: Text(tr('No matches'), style: TextStyle(color: AppColors.textSecondary)),
                          )
                        : ListView.builder(
                            itemCount: _filtered.length,
                            itemBuilder: (_, i) {
                              final user = _filtered[i];
                              final userId = user['id'] as int;
                              final isSelected = _selected.contains(userId);
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.playerBorder,
                                  backgroundImage: user['avatar_url'] != null ? NetworkImage(user['avatar_url']) : null,
                                  child: user['avatar_url'] == null
                                      ? Text(
                                          (user['name'] ?? '?')[0].toUpperCase(),
                                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.playerPrimary),
                                        )
                                      : null,
                                ),
                                title: Text(user['name'] ?? tr('User'), style: const TextStyle(fontWeight: FontWeight.w600)),
                                trailing: isSelected
                                    ? const Icon(Icons.check_circle_rounded, color: AppColors.playerPrimary)
                                    : Icon(Icons.circle_outlined, color: AppColors.textDisabled),
                                onTap: () => _toggleUser(userId),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
