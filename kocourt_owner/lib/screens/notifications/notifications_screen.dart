import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../owner/alert_fields.dart';
import 'package:go_router/go_router.dart';
import '../../core/push.dart';
import '../owner/owner_copy.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map<String, dynamic>> _notifications = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    loadOwnerLanguage();
    _load();
  }

  Future<void> _load() async {
    try {
      await Api().post('/alerts/refresh');
    } catch (_) {}
    String? error;
    try {
      final res = await Api().get('/notifications/list');
      _notifications = notificationRows(res.data);
    } catch (caught) {
      // A failed load is not "all caught up".
      error = Api.failureMessage(caught, fallback: 'Could not load notifications.');
    }
    if (mounted) {
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _markRead(int id) async {
    try {
      await Api().put('/notifications/$id/read');
      final idx = _notifications.indexWhere((n) => n['id'] == id);
      if (idx >= 0) {
        _notifications[idx]['read_at'] = DateTime.now().toIso8601String();
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  bool _isRead(Map<String, dynamic> n) {
    return n['read_at'] != null || n['is_read'] == 1 || n['is_read'] == true;
  }

  IconData _getIcon(String? type) {
    switch (type) {
      case 'booking': return AppIcons.calendarDays;
      case 'venue_alert': return AppIcons.calendarDays;
      case 'subscription': return AppIcons.award;
      case 'venue': return AppIcons.mapPin;
      case 'invite': return AppIcons.users;
      case 'help': return Icons.support_agent_outlined;
      default: return AppIcons.bell;
    }
  }

  String _timeAgo(String? dateStr) {
    return dateStr == null ? '' : timeAgo(dateStr);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Where push stands on this phone (AppPush.status), so a phone that gets no pushes says why.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          child: ValueListenableBuilder<String>(
            valueListenable: AppPush.status,
            builder: (context, status, _) => Text(
              status,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Colors.black45),
            ),
          ),
        ),
      ),
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: ValueListenableBuilder<String>(
          valueListenable: ownerLanguage,
          builder: (context, language, _) => Text(ownerPhrase(language, 'notifications'), style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ),
      body: _loading
          ? const AppLoader()
          : _error != null && _notifications.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: () {
                          setState(() => _loading = true);
                          _load();
                        },
                        child: const Text('Try again'),
                      ),
                    ]),
                  ),
                )
          : _notifications.isEmpty
              ? ValueListenableBuilder<String>(
                  valueListenable: ownerLanguage,
                  builder: (context, language, _) => Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(AppIcons.bell, size: 48, color: AppColors.textDisabled),
                        const SizedBox(height: 16),
                        Text(ownerPhrase(language, 'no_notifications'), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                        const SizedBox(height: 6),
                        Text(ownerPhrase(language, 'caught_up'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () async {
                    setState(() => _loading = true);
                    await _load();
                  },
                  color: AppColors.primary,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: _notifications.length,
                    itemBuilder: (_, i) {
                      final n = _notifications[i];
                      final isRead = _isRead(n);
                      return Semantics(
                        button: !isRead,
                        label: ownerNoticeLabel(
                          ownerLanguage.value,
                          (n['title'] ?? '').toString(),
                          (n['body'] ?? '').toString(),
                          unread: !isRead,
                        ),
                        child: GestureDetector(
                        onTap: () {
                          if (!isRead) {
                            HapticFeedback.lightImpact();
                            _markRead(n['id']);
                          }
                          // The same place its push opens: the booking's calendar, the chat, the business.
                          final route = ownerNoticeRoute(n);
                          if (route != null && route != '/notifications') context.push(route);
                        },
                        child: ExcludeSemantics(
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isRead ? AppColors.surface : AppColors.primary.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(12),
                            border: isRead ? null : Border.all(color: AppColors.primary.withValues(alpha: 0.1)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 36, height: 36,
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(_getIcon(n['type']), size: 18, color: AppColors.primary),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      n['title'] ?? '',
                                      style: TextStyle(fontWeight: isRead ? FontWeight.w600 : FontWeight.w800, fontSize: 14),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      plainText(n['body']),
                                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                                    ),
                                    if (n['court_name'] != null) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        n['court_name'],
                                        style: TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                    const SizedBox(height: 4),
                                    Text(
                                      _timeAgo(n['created_at']),
                                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isRead)
                                Container(
                                  width: 8, height: 8, margin: const EdgeInsets.only(top: 4),
                                  decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                                ),
                            ],
                          ),
                        ),
                        ),
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
