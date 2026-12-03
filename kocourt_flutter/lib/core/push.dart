import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../screens/notifications/notification_groups.dart';

// Firebase settings come in at build time (--dart-define). Without them push stays off
// and the app works as before, so dev builds need no Firebase project.
const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _appId = String.fromEnvironment('FIREBASE_APP_ID');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

bool get pushConfigured => _apiKey.isNotEmpty && _appId.isNotEmpty && _senderId.isNotEmpty && _projectId.isNotEmpty;

/// Push for players: sends this phone's token to the server while signed in, drops it on
/// sign-out, and opens what a tapped push is about (same routes as the notifications list).
class PlayerPush {
  static bool _started = false;
  static String? _sentFor; // "userId|token" last sent, so auth changes don't resend it

  static Future<void> start(GoRouter router, AuthProvider auth) async {
    if (_started || !pushConfigured || kIsWeb) return;
    _started = true;
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(apiKey: _apiKey, appId: _appId, messagingSenderId: _senderId, projectId: _projectId),
      );
      final messaging = FirebaseMessaging.instance;

      void open(RemoteMessage message) {
        final route = notificationRoute(message.data);
        if (route != null) router.push(route);
      }

      FirebaseMessaging.onMessageOpenedApp.listen(open);
      final first = await messaging.getInitialMessage();
      if (first != null) open(first);

      // The token arrives on onRegistered (after register(), and again whenever it changes).
      String? token;
      Future<void> send() async {
        final key = '${auth.userId}|$token';
        if (!auth.isLoggedIn || token == null || key == _sentFor) return;
        await Api().post('/auth/fcm-token', data: {'token': token});
        _sentFor = key;
      }

      void quietly(Future<void> Function() step) => step().catchError((Object e) => debugPrint('Push sync failed: $e'));
      messaging.onRegistered.listen((value) {
        token = value;
        quietly(send);
      });

      var registered = false;
      Future<void> sync() async {
        if (auth.isLoggedIn && !registered) {
          registered = true;
          await messaging.requestPermission();
          await messaging.register();
        } else if (!auth.isLoggedIn && registered) {
          // The next player on this phone gets a fresh token.
          registered = false;
          token = null;
          _sentFor = null;
          await messaging.unregister();
        } else {
          await send(); // a different account signed in without signing out
        }
      }

      auth.addListener(() => quietly(sync));
      quietly(sync);
    } catch (e) {
      debugPrint('Push is off: $e');
    }
  }
}
