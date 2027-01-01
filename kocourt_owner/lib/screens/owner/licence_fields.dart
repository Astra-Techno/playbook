// Licence checks (docs/services/LICENCES.md): electricians, pest control and health care send
// their licence; a KoCourt admin checks it before customers can find them. Plain logic, no widgets.

/// Where the check stands, as the server says it: none, pending, approved, expiring, expired, rejected.
String licenceTitle(String? state) => switch (state) {
  'pending' => 'Waiting for KoCourt to check your licence',
  'approved' => 'Licence checked',
  'expiring' => 'Licence ends soon',
  'expired' => 'Licence ran out',
  'rejected' => 'Licence not approved',
  _ => 'Send your licence',
};

/// The line under the title, with {0} for the end date (licenceUntil).
String licenceLine(Map? licence) {
  final approved = licence?['approved'] as Map?;
  return switch (licence?['state']) {
    'pending' => 'We check it within two working days. Customers can find you once it is approved.',
    'approved' => approved?['valid_until'] == null ? 'Customers can find you. It has no end date.' : 'Customers can find you. Valid until {0}.',
    'expiring' => 'It ends on {0}. Send the renewed one now, so customers can still find you.',
    'expired' => 'Customers can\'t find you since it ended on {0}. Send the renewed one.',
    'rejected' => 'Customers can\'t find you yet. Fix what is below and send it again.',
    _ => 'Customers can find you once KoCourt has checked it. It takes up to two working days.',
  };
}

/// The approved licence's end date in words, for {0} in licenceLine ('' when none).
String licenceUntil(Map? licence) => untilWords((licence?['approved'] as Map?)?['valid_until']) ?? '';

/// Whether the business is shown to customers now, as far as the licence goes.
bool licenceCleared(Map? licence) => licence?['cleared'] == true;

/// Whether the form to send one is the main thing to show (nothing in force, nothing waiting).
bool licenceFormFirst(Map? licence) => const {'none', 'rejected', 'expired'}.contains(licence?['state']);

/// "31 Mar 2028" for "2028-03-31"; null for none.
String? untilWords(Object? ymd) {
  final d = DateTime.tryParse('${ymd ?? ''}');
  if (d == null) return null;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String ymdOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The fields for POST /places/:id/licence (the photo goes with them), or the first thing to fix.
(Map<String, String>?, String?) licenceBody({
  required String number,
  required String holderName,
  required String issuedBy,
  required DateTime? validUntil,
  required bool noEndDate,
  required bool hasPhoto,
  DateTime? today,
}) {
  final n = number.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
  if (n.isEmpty) return (null, 'Enter the licence or registration number');
  if (n.length < 3 || n.length > 40 || !RegExp(r'^[A-Z0-9][A-Z0-9 ./-]*$').hasMatch(n)) {
    return (null, 'Enter the number as it is on the certificate: letters, digits, / . or -');
  }
  final name = holderName.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name.length < 2 || name.length > 80) return (null, 'Enter the name on the certificate');
  final by = issuedBy.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (by.length < 2 || by.length > 120) return (null, 'Say who issued it');
  final now = today ?? DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  if (!noEndDate) {
    if (validUntil == null) return (null, 'Choose the date it is valid until, or "No end date"');
    if (DateTime(validUntil.year, validUntil.month, validUntil.day).isBefore(day)) {
      return (null, 'This licence has already run out. Renew it first, then send the new one.');
    }
  }
  if (!hasPhoto) return (null, 'Add a photo of the certificate');
  return ({'number': n, 'holder_name': name, 'issued_by': by, if (noEndDate) 'no_end_date': 'true' else 'valid_until': ymdOf(validUntil!)}, null);
}
