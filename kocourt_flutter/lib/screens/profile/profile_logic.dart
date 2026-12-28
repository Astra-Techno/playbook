import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

/// The profile card's numbers from GET /players/stats, for every kind of booking (a hall,
/// a haircut, a home visit, a court): bookings this year, the places they were at, and
/// reviews written. Empty before the first booking, so a new customer sees just their name.
List<KoStat> profileCardStats(Map<String, dynamic>? stats) {
  if (stats == null) return const [];
  final bookings = (stats['bookings'] as num?)?.toInt() ?? 0;
  if (bookings == 0) return const [];
  final places = (stats['places'] as num?)?.toInt() ?? 0;
  final reviews = (stats['reviews'] as num?)?.toInt() ?? 0;
  return [
    KoStat('$bookings', bookings == 1 ? tr('booking this year') : tr('bookings this year')),
    KoStat('$places', places == 1 ? tr('place') : tr('places')),
    KoStat('$reviews', reviews == 1 ? tr('review') : tr('reviews')),
  ];
}
