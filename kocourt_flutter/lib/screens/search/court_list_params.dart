/// Query for `GET /courts` on the all-venues screen.
///
/// An empty search with sport All asks for the public list. A typed place
/// is sent as `location`. A sport other than All is sent as `type`.
Map<String, dynamic> courtListParams({String query = '', String type = 'All'}) {
  final params = <String, dynamic>{};
  final place = query.trim();
  if (place.isNotEmpty) params['location'] = place;
  if (type != 'All') params['type'] = type;
  return params;
}

/// Query for `GET /courts/available-at`: venues within 25 km with a court free for that hour.
Map<String, dynamic> freeAtParams(String date, int hour, double lat, double lng, {String type = 'All'}) => {
      'date': date,
      'start': '${hour.toString().padLeft(2, '0')}:00',
      'duration_minutes': 60,
      'lat': lat,
      'lng': lng,
      'radius': 25,
      if (type != 'All') 'type': type,
    };
