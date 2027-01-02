import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../core/api.dart';
import '../core/ask_in_turn.dart';
import '../providers/auth_provider.dart';

// Firebase settings come in at build time (--dart-define). Without them push stays off and
// the app works as before, so dev builds need no Firebase project. Each app is built with
// its own Firebase app id (the two apps are two Android apps in one Firebase project).
const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _appId = String.fromEnvironment('FIREBASE_APP_ID');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

bool get pushConfigured => _apiKey.isNotEmpty && _appId.isNotEmpty && _senderId.isNotEmpty && _projectId.isNotEmpty;

/// What a push carries, for a banner while the app is open.
class PushNote {
  const PushNote(this.title, this.body, this.route);
  final String title;
  final String body;
  final String? route; // where tapping it goes, or null
}

/// Push for both apps: sends this phone's token to the server while signed in (with which app
/// it is, so a business notice reaches the business app and a customer notice the customer app),
/// forgets it on sign-out, opens what a tapped push is about, and hands a push that arrives while
/// the app is open to [onOpenApp] (a phone shows no notification then).
class AppPush {
  static bool _started = false;

  /// Where push stands on this phone, shown under the notifications list, so a phone that gets
  /// no pushes says why (not built with Firebase, Firebase failed, no permission, not signed up yet).
  static final status = ValueNotifier<String>('Push not started');
  static String? _sentFor; // "userId|token" last sent, so auth changes don't resend it

  static String? get token => AuthProvider.pushToken;
  static set token(String? value) => AuthProvider.pushToken = value;

  static Future<void> start({
    required void Function(String route) openRoute,
    required AuthProvider auth,
    required String app, // 'customer' or 'business'
    required String? Function(Map<String, dynamic> data) routeFor,
    void Function(PushNote note)? onOpenApp,
  }) async {
    if (!pushConfigured) status.value = 'Push off: this build has no Firebase settings';
    if (_started || !pushConfigured || kIsWeb) return;
    _started = true;
    status.value = 'Starting push…';
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(apiKey: _apiKey, appId: _appId, messagingSenderId: _senderId, projectId: _projectId),
      );
      final messaging = FirebaseMessaging.instance;

      void open(RemoteMessage message) {
        final route = routeFor(message.data);
        if (route != null) openRoute(route);
      }

      FirebaseMessaging.onMessageOpenedApp.listen(open);
      final first = await messaging.getInitialMessage();
      if (first != null) open(first);

      FirebaseMessaging.onMessage.listen((message) {
        final n = message.notification;
        if (onOpenApp == null || n == null) return;
        onOpenApp(PushNote(n.title ?? '', n.body ?? '', routeFor(message.data)));
      });

      Future<void> send() async {
        final key = '${auth.userId}|$token';
        if (!auth.isLoggedIn || token == null || key == _sentFor) return;
        await Api().post('/auth/fcm-token', data: {
          'token': token,
          'app': app,
          'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
        });
        _sentFor = key;
        status.value = 'Push on: this phone is signed up';
      }

      void quietly(Future<void> Function() step) => step().catchError((Object e) {
            debugPrint('Push sync failed: $e');
            status.value = 'Push failed: $e';
          });
      // The token arrives on onRegistered (after register(), and again whenever it changes).
      messaging.onRegistered.listen((value) {
        token = value;
        quietly(send);
      });

      var registered = false;
      Future<void> sync() async {
        if (auth.isLoggedIn && !registered) {
          registered = true;
          // In turn with the location box: Android shows one permission box at a time (askInTurn).
          final settings = await askInTurn(messaging.requestPermission);
          if (settings.authorizationStatus == AuthorizationStatus.denied) {
            status.value = 'Push off: notifications are not allowed for this app in phone settings';
          } else {
            status.value = 'Signing this phone up for push…';
          }
          await messaging.register();
        } else if (!auth.isLoggedIn && registered) {
          // The next person on this phone gets a fresh token. The server was told at sign-out.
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
      status.value = 'Push failed to start: $e';
    }
  }
}
