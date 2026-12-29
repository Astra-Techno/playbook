// The search screen's rules, apart from its widgets so tests can check them (docs/discovery/DISCOVERY.md).
// Server: GET /search, /search/suggest and /search/trending.
import 'package:kocourt_shared/core/format.dart';

import '../../core/lang.dart';

/// Where the customer's last searches are kept, on this phone only.
const recentSearchesKey = 'recent_searches';
const recentSearchesMax = 6;

/// [recent] with [q] put first: same words in any case appear once, and at most six are kept.
List<String> addRecentSearch(List<String> recent, String q) {
  final text = q.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (text.length < 2) return recent;
  return [text, ...recent.where((r) => r.toLowerCase() != text.toLowerCase())].take(recentSearchesMax).toList();
}

/// The filters a search can have. Empty means none: the server's own default (nearest first).
class SearchFilters {
  const SearchFilters({
    this.openNow = false,
    this.offers = false,
    this.minPrice,
    this.maxPrice,
    this.minRating,
    this.km,
    this.features = const {},
    this.sort = 'near',
  });

  final bool openNow, offers;
  final int? minPrice, maxPrice, km;
  final double? minRating;
  final Set<String> features;
  final String sort;

  static const sorts = ['near', 'cheap', 'rating', 'soon'];
  /// Extras a sports place can have (from its amenities on the server).
  static const sportFeatures = ['indoor', 'parking', 'floodlights', 'coaching'];
  static const distances = [2, 5, 10];
  /// Price bands an hour (or a starting price): (min, max).
  static const prices = [(null, 300), (300, 700), (700, null)];

  SearchFilters copyWith({
    bool? openNow,
    bool? offers,
    (int?, int?)? price,
    double? Function()? minRating,
    int? Function()? km,
    Set<String>? features,
    String? sort,
  }) =>
      SearchFilters(
        openNow: openNow ?? this.openNow,
        offers: offers ?? this.offers,
        minPrice: price == null ? minPrice : price.$1,
        maxPrice: price == null ? maxPrice : price.$2,
        minRating: minRating == null ? this.minRating : minRating(),
        km: km == null ? this.km : km(),
        features: features ?? this.features,
        sort: sort ?? this.sort,
      );

  (int?, int?) get price => (minPrice, maxPrice);

  /// How many filters are on, for "Filters · 2". The sort is not a filter.
  int get count =>
      (openNow ? 1 : 0) +
      (offers ? 1 : 0) +
      (minPrice != null || maxPrice != null ? 1 : 0) +
      (minRating != null ? 1 : 0) +
      (km != null ? 1 : 0) +
      features.length;

  /// The query the server reads.
  Map<String, dynamic> params() => {
        if (openNow) 'open_now': 1,
        if (offers) 'offers': 1,
        'min_price': ?minPrice,
        'max_price': ?maxPrice,
        'min_rating': ?minRating,
        'km': ?km,
        if (features.isNotEmpty) 'features': (features.toList()..sort()).join(','),
        if (sort != 'near') 'sort': sort,
      };

  @override
  bool operator ==(Object other) =>
      other is SearchFilters &&
      other.openNow == openNow &&
      other.offers == offers &&
      other.minPrice == minPrice &&
      other.maxPrice == maxPrice &&
      other.minRating == minRating &&
      other.km == km &&
      other.sort == sort &&
      other.features.length == features.length &&
      other.features.containsAll(features);

  @override
  int get hashCode => Object.hash(openNow, offers, minPrice, maxPrice, minRating, km, sort, Object.hashAllUnordered(features));
}

/// The quick chips above the results: each turns one filter on or off.
const quickUnder = 500;

bool quickOn(SearchFilters f, String chip) => switch (chip) {
      'open' => f.openNow,
      'offers' => f.offers,
      'under' => f.maxPrice == quickUnder && f.minPrice == null,
      'rating' => f.minRating == 4,
      _ => false,
    };

SearchFilters quickToggle(SearchFilters f, String chip) {
  final on = quickOn(f, chip);
  return switch (chip) {
    'open' => f.copyWith(openNow: !on),
    'offers' => f.copyWith(offers: !on),
    'under' => f.copyWith(price: on ? (null, null) : (null, quickUnder)),
    'rating' => f.copyWith(minRating: () => on ? null : 4),
    _ => f,
  };
}

String quickLabel(String chip) => switch (chip) {
      'open' => tr('Open now'),
      'offers' => tr('Offers'),
      'under' => trf('Under {0}', [rupees(quickUnder)]),
      'rating' => tr('4+ ★'),
      _ => chip,
    };

String sortLabel(String sort) => switch (sort) {
      'cheap' => tr('Cheapest'),
      'rating' => tr('Top rated'),
      'soon' => tr('Free soonest'),
      _ => tr('Nearest'),
    };

String featureLabel(String feature) => switch (feature) {
      'indoor' => tr('Indoor'),
      'parking' => tr('Parking'),
      'floodlights' => tr('Floodlights'),
      'coaching' => tr('Coaching'),
      _ => feature,
    };

String priceBandLabel((int?, int?) band) => switch (band) {
      (null, final int max) => trf('Under {0}', [rupees(max)]),
      (final int min, null) => trf('{0}+', [rupees(min)]),
      (final int min, final int max) => '${rupees(min)} – ${rupees(max)}',
      _ => tr('Any'),
    };

/// "₹400/hr" for an hourly place, "From ₹250" for the rest, nothing without a price.
String resultPrice(Map item) {
  final price = item['from_price'];
  if (price is! num || price <= 0) return '';
  return item['unit'] == 'hour' ? trf('{0}/hr', [rupees(price)]) : trf('From {0}', [rupees(price)]);
}

/// "1.2 km · ★ 4.6 (212)": distance and rating, whichever the place has.
String resultLine(Map item) {
  final rating = item['rating'];
  final reviews = item['reviews'] is num ? (item['reviews'] as num).toInt() : 0;
  return [
    if (item['distance_km'] != null) '${item['distance_km']} km',
    if (rating is num && rating > 0) reviews > 0 ? '★ $rating ($reviews)' : '★ $rating',
    if (item['distance_km'] == null && '${item['location'] ?? ''}'.isNotEmpty) '${item['location']}',
  ].join(' · ');
}

/// The hour to open a sports place's page on: its free hour today, if it said one.
int? resultHour(Map item) {
  final free = item['free'];
  if (free is! Map || '${free['day']}' != '0') return null;
  return int.tryParse('${free['at'] ?? ''}'.split(':').first);
}

/// [text] cut where it matches [typed] (case ignored), for bold typed letters in a suggestion:
/// ("Badm", true), ("inton", false).
List<(String, bool)> matchParts(String text, String typed) {
  final q = typed.trim().toLowerCase();
  if (q.isEmpty) return [(text, false)];
  final at = text.toLowerCase().indexOf(q);
  if (at < 0) return [(text, false)];
  return [
    if (at > 0) (text.substring(0, at), false),
    (text.substring(at, at + q.length), true),
    if (at + q.length < text.length) (text.substring(at + q.length), false),
  ];
}
