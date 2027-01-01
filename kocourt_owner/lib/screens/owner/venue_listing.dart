/// Owner-only venue actions and the listing labels the customer app already uses.
///
/// Public search shows a venue when it is live (`publication_state`), `claim_status` is null or
/// `approved`, it is not suspended, and the owner has not paused bookings.
/// `is_verified` is a KoCourt badge. Owners cannot set it.
int? asVenueId(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse('$raw');
}

/// False when the owner switched the venue to Unavailable. Missing means available.
bool venueTakingBookings(Map<String, dynamic> court) => '${court['accepting_bookings'] ?? 1}' != '0';

bool venueOwnedBy(Map<String, dynamic> court, int? userId) {
  if (userId == null) return false;
  return asVenueId(court['owner_id']) == userId;
}

bool venueIsVerified(dynamic value) {
  return value == true || value == 1 || value == '1';
}

/// What the player app does with this venue. Not a control the owner can flip.
/// A venue that is not live yet (draft, under review, approved) is private whatever its claim says.
String venueListingLabel(dynamic claimStatus, {dynamic publicationState}) {
  if (publicationState != null && publicationState != 'live') {
    return publicationState == 'suspended' ? 'Not listed for customers. KoCourt suspended it.' : 'Not listed for customers yet. It is private until you start taking bookings.';
  }
  switch (claimStatus) {
    case 'pending':
      return 'Not listed for customers. This claim is waiting for review.';
    case 'rejected':
      return 'Not listed for customers. This claim was rejected.';
    case 'approved':
    case null:
      return 'Listed for customers.';
    default:
      return 'Not listed for customers.';
  }
}

/// Players can see the venue: its claim is approved, or it never needed one.
bool venueIsListed(dynamic claimStatus) => claimStatus == null || claimStatus == 'approved';

String venueVerificationLabel(dynamic isVerified) {
  if (venueIsVerified(isVerified)) return 'Verified by KoCourt.';
  return 'Not verified. Only KoCourt can verify a venue.';
}

Map<String, dynamic> courtPhotoBody({
  required int courtId,
  required String url,
  required int sortOrder,
}) {
  final trimmed = url.trim();
  if (courtId <= 0 || trimmed.isEmpty) {
    throw ArgumentError('court id and photo url are required');
  }
  return {
    'court_id': courtId,
    'url': trimmed,
    'sort_order': sortOrder < 0 ? 0 : sortOrder,
  };
}
