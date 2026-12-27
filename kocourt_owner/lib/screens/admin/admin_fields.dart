/// Checks and words for the app's admin screen. The web dashboard (kocourt.com/admin) does
/// the rest; the server checks every call again.
library;

/// The full admin dashboard on the web.
const adminDashboardUrl = 'https://www.kocourt.com/admin';

/// What the signed-in person may do, from GET /admin/me `permissions`.
bool adminMay(List<String> permissions, String permission) => permissions.contains(permission);

/// A list of strings from a JSON value, or an empty list.
List<String> adminPermissions(Object? raw) => raw is List ? raw.map((e) => '$e').toList() : const [];

/// A reason for the log, 5 to 300 letters. Null when fine.
String? adminReasonError(String text) {
  final t = text.trim();
  if (t.length < 5) return 'Say why (at least 5 letters)';
  if (t.length > 300) return 'Keep it under 300 letters';
  return null;
}

/// Words for a claim's state.
String claimStateWords(Object? state) => switch ('$state') {
      'pending' => 'To check',
      'approved' => 'Approved',
      'rejected' => 'Rejected',
      _ => '$state',
    };

/// One line for an account in the users list: role, then blocked when it is.
String accountWords(Map<String, dynamic> user) {
  final role = '${user['role_words'] ?? user['role'] ?? ''}';
  return user['blocked'] == true ? '$role · Blocked' : role;
}
