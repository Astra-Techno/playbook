import '../providers/auth_provider.dart';

// Phone push (Firebase) is off for now: the Firebase packages are removed and nothing here
// talks to Firebase. The apps still get every notice in the bell, and the business app's
// new-order popup still checks the server while it runs. To bring push back, restore this
// file and the firebase_core / firebase_messaging packages from git history.

bool get pushConfigured => false;

/// What a push carries, for a banner while the app is open.
class PushNote {
  const PushNote(this.title, this.body, this.route);
  final String title;
  final String body;
  final String? route; // where tapping it goes, or null
}

/// Push for both apps. Off: [start] does nothing and no token is ever sent.
class AppPush {
  static String? get token => AuthProvider.pushToken;
  static set token(String? value) => AuthProvider.pushToken = value;

  static Future<void> start({
    required void Function(String route) openRoute,
    required AuthProvider auth,
    required String app, // 'customer' or 'business'
    required String? Function(Map<String, dynamic> data) routeFor,
    void Function(PushNote note)? onOpenApp,
  }) async {}
}
