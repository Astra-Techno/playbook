import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/owner/owner_copy.dart';
import 'push.dart';

/// Group chats have their own screen and badge, so they never pop up.
const _quietTypes = {'chat'};

/// The rows worth a popup: anything new for the business but group chat lines.
List<Map<String, dynamic>> popupNotices(List<dynamic> rows) => [
      for (final r in rows)
        if (r is Map && !_quietTypes.contains('${r['type'] ?? ''}')) Map<String, dynamic>.from(r),
    ];

/// The newest id among [rows] and [known], so a row is never shown twice.
int newestId(List<dynamic> rows, int known) {
  var best = known;
  for (final r in rows) {
    final id = r is Map ? int.tryParse('${r['id'] ?? ''}') ?? 0 : 0;
    if (id > best) best = id;
  }
  return best;
}

/// One line for a phone notification that stands for several rows.
String noticesSummary(List<Map<String, dynamic>> rows) {
  if (rows.length == 1) return '${rows.first['title'] ?? ''}';
  return otf('{0} new for your business', [rows.length]);
}

/// Watches for new orders while the business app runs: every 20 seconds when it is open, every
/// minute when it is in the background, it asks the server for notices newer than the last one
/// seen. New ones pop up at the top of the screen with a sound, and also go to the phone's
/// notification tray (unless push is set up and the app is in the background, when the push
/// already shows them). Notices that came while the app was closed show when it opens.
class NewOrders extends ChangeNotifier with WidgetsBindingObserver {
  NewOrders({required this.auth, required this.openRoute, this.bell});

  final AuthProvider auth;
  final void Function(String route) openRoute;
  final NotificationsProvider? bell;

  static const _openEvery = Duration(seconds: 20);
  static const _awayEvery = Duration(seconds: 60);

  final _phone = FlutterLocalNotificationsPlugin();
  bool _phoneReady = false;
  bool _started = false;
  bool _inFront = true;
  bool _asking = false;
  Timer? _timer;
  int? _lastId; // the newest notice id this phone has shown, per signed-in user
  int? _forUser;

  /// What the popup shows now, oldest first; empty hides it.
  final List<Map<String, dynamic>> showing = [];

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    auth.addListener(_authChanged);
    _authChanged();
  }

  @override
  void dispose() {
    _timer?.cancel();
    auth.removeListener(_authChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final front = state == AppLifecycleState.resumed;
    if (front == _inFront) return;
    _inFront = front;
    _schedule();
    if (front) checkNow();
  }

  void _authChanged() {
    final userId = auth.isLoggedIn ? auth.userId : null;
    if (userId == _forUser) return;
    _forUser = userId;
    _lastId = null;
    showing.clear();
    notifyListeners();
    if (userId == null) {
      _timer?.cancel();
      return;
    }
    unawaited(_preparePhone());
    _schedule();
    checkNow();
  }

  void _schedule() {
    _timer?.cancel();
    if (_forUser == null) return;
    _timer = Timer.periodic(_inFront ? _openEvery : _awayEvery, (_) => checkNow());
  }

  String get _key => 'new_orders_last_${_forUser ?? 0}';

  /// Asks the server now (a push that arrives while the app is open calls this too).
  Future<void> checkNow() async {
    final userId = _forUser;
    if (userId == null || _asking) return;
    _asking = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _lastId ??= prefs.getInt(_key);
      final after = _lastId;
      final res = await Api().get('/notifications/list', params: after == null ? null : {'after_id': after}, quiet: true);
      if (userId != _forUser) return; // signed out or switched while asking
      final data = res.data is Map ? res.data as Map : const {};
      final rows = (data['notifications'] as List?) ?? const [];
      final latest = int.tryParse('${data['latest_id'] ?? ''}') ?? 0;
      if (after == null) {
        // First time on this phone: start from now, without popping up old notices.
        _lastId = latest;
        await prefs.setInt(_key, latest);
        return;
      }
      final fresh = popupNotices(rows.where((r) => r is Map && '${r['is_read']}' != '1' && r['read_at'] == null).toList());
      _lastId = newestId(rows, after);
      await prefs.setInt(_key, _lastId!);
      // More than one page waiting (a rush): ask again for the rest straight away.
      if (rows.length >= 20) scheduleMicrotask(checkNow);
      if (fresh.isEmpty) return;
      bell?.fetch(userId);
      if (_inFront) {
        showing.addAll(fresh);
        if (showing.length > 20) showing.removeRange(0, showing.length - 20);
        HapticFeedback.heavyImpact();
        notifyListeners();
      }
      // In the background with push set up, the push already shows each notice on the phone.
      final pushShows = !_inFront && pushConfigured && AppPush.token != null;
      if (!pushShows) await _toPhone(fresh);
    } catch (_) {
      // No signal or the server is busy: the next tick asks again.
    } finally {
      _asking = false;
    }
  }

  /// Hides the popup.
  void dismiss() {
    showing.clear();
    notifyListeners();
  }

  /// Opens what the newest notice is about, marks it read and hides the popup.
  void view(Map<String, dynamic> notice) {
    final id = int.tryParse('${notice['id'] ?? ''}');
    if (id != null) unawaited(Api().put('/notifications/$id/read').then((_) {}, onError: (_) {}));
    if (id != null && _phoneReady) unawaited(_phone.cancel(id: id).catchError((_) {}));
    dismiss();
    openRoute(ownerNoticeRoute(notice) ?? '/notifications');
  }

  Future<void> _preparePhone() async {
    if (_phoneReady) return;
    try {
      await _phone.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (r) {
          final route = r.payload;
          if (route != null && route.isNotEmpty) openRoute(route);
        },
      );
      _phoneReady = true;
      final android = _phone.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        // The channel server pushes name (Push::message, channel_id), made before the first push arrives,
        // so a push with the app closed pops up with sound instead of landing silently in the tray.
        await android.createNotificationChannel(const AndroidNotificationChannel(
          'new_orders',
          'New orders',
          description: 'New bookings, enquiries, payments and cancellations',
          importance: Importance.high,
        ));
        await askInTurn(android.requestNotificationsPermission);
      }
      final launch = await _phone.getNotificationAppLaunchDetails();
      final route = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) && route != null && route.isNotEmpty) openRoute(route);
    } catch (_) {
      // A phone without notifications still gets the popup inside the app.
    }
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'new_orders',
      'New orders',
      channelDescription: 'New bookings, enquiries, payments and cancellations',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.message,
    ),
    iOS: DarwinNotificationDetails(presentSound: true),
  );

  Future<void> _toPhone(List<Map<String, dynamic>> fresh) async {
    if (!_phoneReady) return;
    try {
      // Up to three notices each get their own line in the tray; a rush gets one summary.
      final rows = fresh.length > 3 ? [fresh.last] : fresh;
      for (final n in rows) {
        final id = int.tryParse('${n['id'] ?? ''}') ?? 0;
        final title = fresh.length > 3 ? noticesSummary(fresh) : '${n['title'] ?? ''}';
        final body = fresh.length > 3 ? '${n['title'] ?? ''}' : '${n['body'] ?? ''}';
        await _phone.show(id: id, title: title, body: body, notificationDetails: _details, payload: ownerNoticeRoute(n) ?? '/notifications');
      }
    } catch (_) {}
  }
}

/// The popup at the top of every screen of the business app.
class NewOrderBanner extends StatelessWidget {
  const NewOrderBanner({super.key, required this.orders, required this.child});

  final NewOrders orders;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        ListenableBuilder(
          listenable: orders,
          builder: (context, _) {
            final rows = orders.showing;
            return Positioned(
              left: 12,
              right: 12,
              top: MediaQuery.paddingOf(context).top + 8,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (c, a) => SlideTransition(
                  position: Tween(begin: const Offset(0, -1.2), end: Offset.zero).animate(a),
                  child: FadeTransition(opacity: a, child: c),
                ),
                child: rows.isEmpty ? const SizedBox.shrink(key: ValueKey('none')) : _card(context, rows),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _card(BuildContext context, List<Map<String, dynamic>> rows) {
    final n = rows.last;
    final more = rows.length - 1;
    final body = '${n['body'] ?? ''}';
    return Material(
      key: ValueKey('notice-${n['id']}-${rows.length}'),
      color: Colors.white,
      elevation: 10,
      shadowColor: const Color(0x3316284C),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: const ValueKey('new_order_banner'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => orders.view(n),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                child: const Icon(Icons.notifications_active_rounded, color: AppColors.amber, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${n['title'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.primary),
                    ),
                    if (body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        SizedBox(
                          height: 34,
                          child: FilledButton(
                            key: const ValueKey('new_order_view'),
                            onPressed: () => orders.view(n),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.amber,
                              foregroundColor: AppColors.primary,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                            child: Text(ot('View')),
                          ),
                        ),
                        if (more > 0) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextButton(
                              onPressed: () {
                                orders.dismiss();
                                orders.openRoute('/notifications');
                              },
                              style: TextButton.styleFrom(foregroundColor: AppColors.primary, alignment: Alignment.centerLeft),
                              child: Text(otf('+{0} more', [more]), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('new_order_close'),
                tooltip: ot('Close'),
                onPressed: orders.dismiss,
                icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
