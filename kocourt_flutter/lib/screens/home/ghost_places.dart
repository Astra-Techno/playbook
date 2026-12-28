import 'package:flutter/material.dart';
import 'dart:math' as math;
import '../../core/lang.dart';

/// Helpers for places that are near the player but not on KoCourt yet
/// (Google Places results the server keeps in the `places` table).

/// Types left out of the list: gyms are not courts players book by the hour.
const _hiddenTypes = {'gym'};

/// Google sometimes stores names in capitals ("SIVAKASI, TAWKER SPORTS CLUB").
/// Words of four or more capital letters become "Sivakasi", "Club";
/// short ones such as "MJ" or "HAP" stay as they are.
String tidyPlaceName(Object? raw) {
  final name = '${raw ?? ''}'.trim();
  if (name.isEmpty) return tr('Nearby place');
  return name.replaceAllMapped(RegExp(r"\b[A-Z][A-Z']{3,}\b"), (m) {
    final w = m[0]!;
    return w[0] + w.substring(1).toLowerCase();
  });
}

/// Straight-line distance in km, or null when either point is missing.
double? placeDistanceKm(Map<String, dynamic> place, double? lat, double? lng) {
  final pLat = double.tryParse('${place['lat'] ?? ''}');
  final pLng = double.tryParse('${place['lng'] ?? ''}');
  if (pLat == null || pLng == null || lat == null || lng == null) return null;
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(pLat - lat);
  final dLng = rad(pLng - lng);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat)) * math.cos(rad(pLat)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

String distanceLabel(double? km) {
  if (km == null) return '';
  if (km < 1) return '${(km * 1000).round().clamp(50, 999)} m';
  return km < 10 ? '${km.toStringAsFixed(1)} km' : '${km.round()} km';
}

int askedCount(Map<String, dynamic> place) => int.tryParse('${place['request_count'] ?? 0}') ?? 0;

/// "4 players asked for it", or "You and 3 others asked for it".
String askedLabel(Map<String, dynamic> place) {
  final n = askedCount(place);
  final mine = place['user_requested'] == true;
  if (mine) {
    final others = n - 1;
    if (others <= 0) return tr('You asked them to join');
    return trf('You and {0} {1} asked', [others, others == 1 ? 'other' : 'others']);
  }
  if (n == 0) return tr('No one has asked yet');
  // Places from the other sections of Home (caterers, salons…) are asked for by customers, not players.
  final people = place['kind_label'] != null;
  return trf('{0} {1} asked for it', [n, n == 1 ? (people ? 'person' : 'player') : (people ? 'people' : 'players')]);
}

/// Places worth showing: no gyms, the most asked-for first, then the nearest.
List<Map<String, dynamic>> placesToShow(List<Map<String, dynamic>> places, double? lat, double? lng) {
  final list = places.where((p) => !_hiddenTypes.contains('${p['type'] ?? ''}')).toList();
  int byDistance(Map<String, dynamic> a, Map<String, dynamic> b) {
    final da = placeDistanceKm(a, lat, lng) ?? double.infinity;
    final db = placeDistanceKm(b, lat, lng) ?? double.infinity;
    return da.compareTo(db);
  }

  list.sort((a, b) {
    final byAsked = askedCount(b).compareTo(askedCount(a));
    return byAsked != 0 ? byAsked : byDistance(a, b);
  });
  return list;
}

/// The server gives its own photo proxy as a path ("/api/place-photo?ref=…").
/// [apiBase] is the API root, e.g. "https://www.kocourt.com/api".
String? placeImageUrl(Map<String, dynamic> place, String apiBase) {
  final url = '${place['image_url'] ?? ''}';
  if (url.isEmpty) return null;
  if (url.startsWith('http')) return url;
  if (!url.startsWith('/')) return null;
  final origin = Uri.tryParse(apiBase);
  if (origin == null || !origin.hasScheme) return null;
  return '${origin.scheme}://${origin.authority}$url';
}

/// Ten-digit Indian number from "+91 95788 52900", "095788 52900" or "9578852900".
String? indianDigits(Object? phone) {
  var d = '${phone ?? ''}'.replaceAll(RegExp(r'\D'), '');
  if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
  if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
  return d.length == 10 ? d : null;
}

Uri? placeCallUri(Object? phone) {
  final d = indianDigits(phone);
  return d == null ? null : Uri.parse('tel:+91$d');
}

const ownerSignUpLink = 'https://www.kocourt.com/download';

/// [business]: a caterer, salon or other business rather than a sports venue.
String inviteMessage(String placeName, {bool business = false}) => business
    ? 'Hi, people nearby want to book $placeName on KoCourt. '
          'Put your business on KoCourt Partner and take bookings and payments on your phone: $ownerSignUpLink'
    : 'Hi, players nearby want to book $placeName on KoCourt. '
          'Put your courts on KoCourt and take bookings and payments on your phone: $ownerSignUpLink';

/// WhatsApp to the venue when its number is a mobile (starts with 6–9);
/// otherwise WhatsApp's own "choose a chat" so the player can send it to
/// someone who knows the owner.
Uri inviteUri(Object? phone, String placeName, {bool business = false}) {
  final d = indianDigits(phone);
  final text = Uri.encodeComponent(inviteMessage(placeName, business: business));
  final mobile = d != null && RegExp(r'^[6-9]').hasMatch(d);
  return Uri.parse(mobile ? 'https://wa.me/91$d?text=$text' : 'https://wa.me/?text=$text');
}

/// An icon for a business kind found on Google Maps, from its key ("dentist",
/// "beauty_parlour", "plumber"...), for when it has no photo.
IconData ghostKindIcon(String kind) {
  final k = kind.toLowerCase();
  bool any(List<String> words) => words.any(k.contains);
  if (any(['dent'])) return Icons.medical_services_outlined;
  if (any(['doctor', 'clinic', 'hospital', 'lab', 'physio', 'pharm', 'scan', 'siddha', 'ayur', 'eye', 'health'])) return Icons.local_hospital_outlined;
  if (any(['salon', 'beauty', 'parlour', 'spa', 'makeup', 'mehendi', 'barber', 'tailor'])) return Icons.content_cut;
  if (any(['plumb', 'electric', 'carpent', 'paint', 'repair', 'mason', 'weld', 'ac_', 'appliance', 'pest', 'clean', 'water'])) return Icons.handyman_outlined;
  if (any(['car', 'bike', 'mechanic', 'garage', 'vehicle', 'tyre', 'driving'])) return Icons.two_wheeler_outlined;
  if (any(['tuition', 'class', 'school', 'coach', 'music', 'dance', 'yoga', 'language', 'computer'])) return Icons.school_outlined;
  if (any(['pet', 'vet', 'groom'])) return Icons.pets_outlined;
  if (any(['hall', 'mahal', 'farm', 'studio'])) return Icons.apartment_outlined;
  if (any(['cater', 'food', 'sweet', 'cake'])) return Icons.restaurant_outlined;
  if (any(['photo', 'video'])) return Icons.photo_camera_outlined;
  if (any(['flower', 'decor', 'stage', 'pandal', 'sound', 'light'])) return Icons.celebration_outlined;
  return Icons.storefront_outlined;
}
