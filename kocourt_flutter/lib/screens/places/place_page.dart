import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/lang.dart';
import '../court_details/venue_contact.dart';
import 'place_photos.dart';
import 'places_logic.dart' show dayState;

// The parts every business page shares, laid out like an event page: a big photo with the
// name on it, a strip of numbers, one-tap actions, reviews, and a bar at the bottom that
// always says the price and what to do next.

/// "4.8" from the page's summary, or null when nobody has reviewed it yet.
String? summaryRating(Map? summary) {
  final r = num.tryParse('${summary?['rating'] ?? ''}');
  final n = int.tryParse('${summary?['reviews'] ?? ''}') ?? 0;
  return r == null || n == 0 ? null : r.toStringAsFixed(1);
}

/// "1 review" or "31 reviews".
String reviewsWord(int n) => n == 1 ? tr('1 review') : trf('{0} reviews', [n]);

/// The numbers under the photo: rating, the kind's own number (seats, a price) and how
/// often it was booked this month. A number the place does not have is left out.
List<PlaceStat> placeStats(Map? summary, {PlaceStat? middle}) {
  final rating = summaryRating(summary);
  final reviews = int.tryParse('${summary?['reviews'] ?? ''}') ?? 0;
  final booked = int.tryParse('${summary?['booked_month'] ?? ''}') ?? 0;
  return [
    if (rating != null) PlaceStat(rating, reviewsWord(reviews), star: true),
    ?middle,
    if (booked > 0) PlaceStat('$booked', booked == 1 ? tr('booking this month') : tr('booked this month'), green: true),
  ];
}

/// One number in the strip.
class PlaceStat {
  const PlaceStat(this.value, this.label, {this.star = false, this.green = false});
  final String value;
  final String label;
  final bool star;
  final bool green;
}

/// The coming dates for a hall's strip: free or partly free first days from today, then
/// full ones so the customer sees demand. At most [max]; past and closed days are left out.
List<({String date, String state, String word})> comingDates(Map<String, Map<String, dynamic>> days, DateTime today, {int max = 8}) {
  final from = DateTime(today.year, today.month, today.day);
  final out = <({String date, String state, String word})>[];
  final keys = days.keys.toList()..sort();
  for (final key in keys) {
    final d = DateTime.tryParse(key);
    if (d == null || d.isBefore(from)) continue;
    final state = dayState(days[key]);
    if (state != 'free' && state != 'some' && state != 'full') continue;
    String word = switch (state) { 'free' => tr('Free'), 'full' => tr('Full'), _ => tr('Some free') };
    if (state == 'some') {
      final open = (days[key]!['sessions'] as List? ?? const []).whereType<Map>().where((s) => s['status'] == 'free').toList();
      if (open.length == 1 && '${open.first['name'] ?? ''}'.trim().isNotEmpty) word = '${open.first['name']}';
    }
    out.add((date: key, state: state, word: word));
    if (out.length >= max) break;
  }
  return out;
}

/// The link a customer shares for a business page.
String placeShareText(String name, String path) => trf('{0} on KoCourt: {1}', [name, 'https://www.kocourt.com$path']);

Future<void> sharePlace(String name, String path) => SharePlus.instance.share(ShareParams(text: placeShareText(name, path)));

/// The big photo with the kind, the name and the area written on it. When the page scrolls
/// up it becomes a plain bar with the name.
class PlaceHeroBar extends StatelessWidget {
  const PlaceHeroBar({
    super.key,
    required this.photos,
    required this.kind,
    required this.name,
    this.place = '',
    this.verified = false,
    this.heroTag,
    this.onShare,
    this.saveId,
    this.fallbackIcon = Icons.storefront_outlined,
    this.stats = const [],
    this.contact,
    this.showDirections = true,
  });

  /// The place's phone and map spot: Call, Chat, Directions and Share sit in the numbers box.
  final Map? contact;
  final bool showDirections;

  final List<String> photos;
  final String kind;
  final String name;

  /// The area, and the distance when known.
  final String place;
  final bool verified;
  final Object? heroTag;
  final VoidCallback? onShare;
  /// The place's id, for the heart that keeps it in Saved.
  final int? saveId;
  final IconData fallbackIcon;

  /// The numbers strip, drawn over the bottom edge of the photo as in the design.
  final List<PlaceStat> stats;

  static const double height = 250;

  /// How far the numbers box hangs over the photo.
  static const double _overlap = 32;

  List<PlaceAction> _actions() => contact == null ? const [] : placeActions(contact!, onShare: onShare, showDirections: showDirections);

  /// Room under the photo for the box's lower part: the numbers (about 76) and the buttons row (about 60).
  /// Room for "Verified by KoCourt · Why trust this place" under the place's name.
  double _trustRow() => verified && _placeId != null ? 34 : 0;
  int? get _placeId => int.tryParse('${contact?['id'] ?? ''}');

  double _under() {
    final h = (stats.isEmpty ? 0.0 : 76.0) + (_actions().isEmpty ? 0.0 : (stats.isEmpty ? 64.0 : 60.0));
    return h == 0 ? 0 : (h - _overlap).clamp(0.0, 400.0);
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return SliverAppBar(
      pinned: true,
      expandedHeight: height + _under() + _trustRow(),
      backgroundColor: AppColors.playerSurface,
      surfaceTintColor: Colors.transparent,
      automaticallyImplyLeading: false,
      leading: _Round(icon: Icons.arrow_back_ios_new_rounded, label: tr('Back'), onTap: () => Navigator.maybePop(context)),
      actions: [
        if (saveId != null && saveId! > 0) SaveHeart(placeId: saveId!),
        if (onShare != null) _Round(icon: Icons.ios_share_rounded, label: tr('Share'), onTap: onShare!),
        const SizedBox(width: 8),
      ],
      flexibleSpace: LayoutBuilder(builder: (context, c) {
        final top = MediaQuery.paddingOf(context).top;
        final under = _under();
        final actions = _actions();
        final open = ((c.maxHeight - kToolbarHeight - top - under) / (height - kToolbarHeight)).clamp(0.0, 1.0);
        Widget picture = photos.isEmpty
            ? DecoratedBox(
                decoration: BoxDecoration(gradient: brand.gradient),
                child: Center(child: Icon(fallbackIcon, size: 64, color: Colors.white.withValues(alpha: 0.35))),
              )
            : PlacePhotos(photos: photos, counterOnTop: true);
        if (heroTag != null) picture = Hero(tag: heroTag!, child: picture);
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: open,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(bottom: under, child: picture),
                  Positioned.fill(
                    bottom: under,
                    child: const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, 0.3, 0.45, 1],
                          colors: [Color(0x590E1A33), Color(0x000E1A33), Color(0x000E1A33), Color(0xEB0E1A33)],
                        ),
                      ),
                    ),
                  ),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: under == 0 ? 30 : under + 52,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IgnorePointer(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (kind.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(6)),
                              child: Text(kind.toUpperCase(),
                                  style: TextStyle(fontSize: 11, letterSpacing: 0.8, fontWeight: FontWeight.w800, color: brand.primary)),
                            ),
                          const SizedBox(height: 8),
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: name),
                              if (verified)
                                const WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.verified_rounded, size: 22, color: AppColors.amber)),
                                ),
                            ]),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.display(fontSize: 28, color: Colors.white, height: 1.15),
                          ),
                          if (place.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Row(children: [
                              const Icon(AppIcons.mapPin, size: 15, color: AppColors.amber),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(place,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14, color: Colors.white.withValues(alpha: 0.92))),
                              ),
                            ]),
                          ],
                        ],
                          ),
                        ),
                        if (_trustRow() > 0) ...[
                          const SizedBox(height: 8),
                          _TrustPill(placeId: _placeId!),
                        ],
                      ],
                    ),
                  ),
                  if (under > 0) Positioned(left: 0, right: 0, bottom: 0, child: PlaceStatsStrip(stats: stats, actions: actions, overPhoto: true)),
                ],
              ),
            ),
            if (open < 0.3)
              Positioned(
                left: 64,
                right: 64,
                bottom: 0,
                height: kToolbarHeight,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.display(fontSize: 18, color: brand.ink)),
                ),
              ),
          ],
        );
      }),
    );
  }
}

/// Whose saved places have been asked for: a place page opened from a link (not from Home) asks once.
int? _favoritesAskedFor;

/// The heart on a place's page: keeps it in Saved. A guest is sent to sign in first.
class SaveHeart extends StatelessWidget {
  const SaveHeart({super.key, required this.placeId});
  final int placeId;

  @override
  Widget build(BuildContext context) {
    final userId = context.select<AuthProvider, int?>((a) => a.isLoggedIn ? a.userId : null);
    if (userId != null && _favoritesAskedFor != userId) {
      _favoritesAskedFor = userId;
      final venues = context.read<VenueProvider>();
      WidgetsBinding.instance.addPostFrameCallback((_) => venues.fetchFavorites(userId));
    }
    final saved = context.select<VenueProvider, bool>((v) => v.favorites.contains(placeId));
    return _Round(
      icon: saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      color: saved ? const Color(0xFFE11D48) : null,
      label: saved ? tr('Saved. Tap to remove.') : tr('Save'),
      onTap: () {
        final auth = context.read<AuthProvider>();
        if (!auth.isLoggedIn || auth.userId == null) {
          context.push('/login?return=1&reason=save');
          return;
        }
        HapticFeedback.selectionClick();
        context.read<VenueProvider>().toggleFavorite(placeId, auth.userId!);
      },
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onTap, this.color});
  final IconData icon;
  final Color? color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Semantics(
        label: label,
        button: true,
        child: Material(
          color: Colors.white.withValues(alpha: 0.94),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 19, color: color ?? context.brand.primary)),
          ),
        ),
      ),
    );
  }
}

/// The white strip of numbers that sits over the bottom of the photo.
class PlaceStatsStrip extends StatelessWidget {
  const PlaceStatsStrip({super.key, required this.stats, this.actions = const [], this.overPhoto = false});
  final List<PlaceStat> stats;

  /// Call, Chat, Directions and Share, as a row under the numbers.
  final List<PlaceAction> actions;

  /// Inside the photo's bar: no space around it, the bar places it.
  final bool overPhoto;

  @override
  Widget build(BuildContext context) {
    if (stats.isEmpty && actions.isEmpty) return const SizedBox(height: 16);
    final brand = context.brand;
    return Padding(
      padding: overPhoto ? EdgeInsets.zero : const EdgeInsets.only(top: 14, bottom: 16),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: EdgeInsets.fromLTRB(4, stats.isEmpty ? 4 : 12, 4, actions.isEmpty ? 12 : 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.playerBorder),
          boxShadow: const [BoxShadow(color: Color(0x1A16284C), blurRadius: 22, offset: Offset(0, 8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (stats.isNotEmpty) IntrinsicHeight(
          child: Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) const VerticalDivider(width: 1, thickness: 1, color: AppColors.playerBorder),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        if (stats[i].star) ...[const Icon(Icons.star_rounded, size: 18, color: AppColors.amber), const SizedBox(width: 3)],
                        Flexible(
                          child: Text(stats[i].value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                color: stats[i].green ? AppColors.secondary : brand.ink,
                              )),
                        ),
                      ]),
                      const SizedBox(height: 2),
                      Text(stats[i].label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
              ],
            ],
          ),
          ),
          if (actions.isNotEmpty) ...[
            if (stats.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 10), child: Divider(height: 1, thickness: 1, color: AppColors.playerBorder, indent: 12, endIndent: 12)),
            Row(children: [
              for (final a in actions)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: a.onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(a.icon, size: 20, color: brand.primary),
                        const SizedBox(height: 3),
                        Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: brand.ink)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// One button in the numbers box: Call, Chat, Directions or Share.
typedef PlaceAction = ({IconData icon, String label, VoidCallback onTap});

/// The buttons a place has data for: no phone, no Call or Chat; a home service has no Directions.
List<PlaceAction> placeActions(Map place, {VoidCallback? onShare, bool showDirections = true}) {
  final name = '${place['name'] ?? ''}';
  final call = venueCallUri(place['contact_phone']);
  final chat = venueWhatsAppUri(place['contact_phone'], name);
  final route = showDirections ? venueDirectionsUri(place['lat'], place['lng'], '${place['location'] ?? ''}') : null;
  VoidCallback open(Uri uri) => () => launchUrl(uri, mode: LaunchMode.externalApplication);
  return [
    if (call != null) (icon: Icons.call_outlined, label: tr('Call'), onTap: open(call)),
    if (chat != null) (icon: Icons.chat_bubble_outline_rounded, label: tr('Chat'), onTap: open(chat)),
    if (route != null) (icon: Icons.near_me_outlined, label: tr('Directions'), onTap: open(route)),
    if (onShare != null) (icon: Icons.ios_share_rounded, label: tr('Share'), onTap: onShare),
  ];
}

/// A heading for the page's parts, with an optional link on the right.
class PlaceHeading extends StatelessWidget {
  const PlaceHeading(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: Text(text, style: AppFonts.display(fontSize: 19, color: brand.ink))),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(minimumSize: const Size(44, 36), padding: const EdgeInsets.symmetric(horizontal: 4)),
            child: Text(action!, style: TextStyle(fontWeight: FontWeight.w700, color: brand.primary)),
          ),
      ],
    );
  }
}

/// What the place has, as small white tags.
class PlaceHighlights extends StatelessWidget {
  const PlaceHighlights({super.key, required this.items});
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlaceHeading(tr('Highlights')),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in items)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.playerBorder),
                ),
                child: Text(d, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      ],
    );
  }
}

/// About, cut to four lines with Read more.
class PlaceAbout extends StatefulWidget {
  const PlaceAbout({super.key, required this.text});
  final String text;

  @override
  State<PlaceAbout> createState() => _PlaceAboutState();
}

class _PlaceAboutState extends State<PlaceAbout> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.text.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final style = const TextStyle(fontSize: 14, height: 1.5, color: AppColors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlaceHeading(tr('About')),
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, c) {
          final painter = TextPainter(text: TextSpan(text: text, style: style), maxLines: 4, textDirection: Directionality.of(context))
            ..layout(maxWidth: c.maxWidth);
          final long = painter.didExceedMaxLines;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: style, maxLines: _all ? null : 4, overflow: _all ? null : TextOverflow.ellipsis),
              if (long)
                TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(44, 36)),
                  child: Text(_all ? tr('Show less') : tr('Read more'), style: TextStyle(fontWeight: FontWeight.w800, color: context.brand.primary)),
                ),
            ],
          );
        }),
      ],
    );
  }
}

/// The average with its star bars and the newest written review.
class PlaceReviews extends StatelessWidget {
  const PlaceReviews({super.key, required this.summary, this.onSeeAll});
  final Map? summary;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final rating = summaryRating(summary);
    if (rating == null) return const SizedBox.shrink();
    final brand = context.brand;
    final count = int.tryParse('${summary!['reviews']}') ?? 0;
    final stars = (summary!['stars'] as List? ?? const []).map((e) => int.tryParse('$e') ?? 0).toList();
    final most = stars.fold<int>(0, (a, b) => b > a ? b : a);
    final latest = summary!['latest'] is Map ? summary!['latest'] as Map : null;
    final box = BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder));
    Widget starRow(int filled, double size) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 5; i++) Icon(Icons.star_rounded, size: size, color: i < filled ? AppColors.amber : AppColors.creamDeep),
        ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlaceHeading(tr('Reviews'), action: onSeeAll == null ? null : trf('See all {0}', [count]), onAction: onSeeAll),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: box,
          child: Row(children: [
            SizedBox(
              width: 86,
              child: Column(children: [
                Text(rating, style: TextStyle(fontSize: 36, height: 1, fontWeight: FontWeight.w800, color: brand.ink)),
                const SizedBox(height: 4),
                starRow((double.tryParse(rating) ?? 0).round(), 13),
                const SizedBox(height: 3),
                Text(reviewsWord(count), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Semantics(
                label: [for (var i = 0; i < stars.length && i < 5; i++) trf('{0} stars: {1}', [5 - i, stars[i]])].join(', '),
                child: ExcludeSemantics(
                  child: Column(children: [
                    for (var i = 0; i < stars.length && i < 5; i++)
                      SizedBox(
                        height: 17,
                        child: Row(children: [
                          SizedBox(width: 12, child: Text('${5 - i}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: most == 0 ? 0 : stars[i] / most,
                                minHeight: 6,
                                backgroundColor: AppColors.creamDeep,
                                valueColor: const AlwaysStoppedAnimation(AppColors.amber),
                              ),
                            ),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        if (latest != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: box,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: AppColors.amber,
                    child: Text(_initials('${latest['name'] ?? ''}'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: brand.primary)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${latest['name'] ?? ''}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: brand.ink)),
                      if (monthYear('${latest['date'] ?? ''}').isNotEmpty)
                        Text(monthYear('${latest['date']}'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ]),
                  ),
                  Semantics(label: trf('{0} stars', [latest['rating']]), child: ExcludeSemantics(child: starRow(int.tryParse('${latest['rating']}') ?? 0, 13))),
                ]),
                const SizedBox(height: 8),
                Text('${latest['comment'] ?? ''}', style: TextStyle(fontSize: 13.5, height: 1.45, color: brand.ink)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String _initials(String name) {
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final a = parts.first.characters.first;
    final b = parts.length > 1 ? parts.last.characters.first : '';
    return (a + b).toUpperCase();
  }
}

/// "January 2027" from 2027-01-15, in the chosen language.
String monthYear(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return '';
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return '${tr(months[d.month - 1])} ${d.year}';
}

/// Short rows of facts with an icon each: the advance, the cancellation rule, the hours.
class PlaceThingsToKnow extends StatelessWidget {
  const PlaceThingsToKnow({super.key, required this.rows});
  final List<(IconData, String, String)> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final brand = context.brand;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlaceHeading(tr('Things to know')),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
          child: Column(children: [
            for (var i = 0; i < rows.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: Color(0xFFF0EADF)))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: AppColors.creamDeep, borderRadius: BorderRadius.circular(10)),
                    child: Icon(rows[i].$1, size: 17, color: brand.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(rows[i].$2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: brand.ink)),
                      if (rows[i].$3.isNotEmpty) Text(rows[i].$3, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
      ],
    );
  }
}

/// Where it is: the address, the landmark and a Directions button.
class PlaceWhere extends StatelessWidget {
  const PlaceWhere({super.key, required this.place});
  final Map place;

  @override
  Widget build(BuildContext context) {
    final address = '${place['location'] ?? ''}'.trim();
    final landmark = '${place['landmark'] ?? ''}'.trim();
    final route = venueDirectionsUri(place['lat'], place['lng'], address);
    if (address.isEmpty && route == null) return const SizedBox.shrink();
    final brand = context.brand;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlaceHeading(tr('Where it is')),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: brand.primary, borderRadius: BorderRadius.circular(14)),
              child: const Icon(AppIcons.mapPin, color: AppColors.amber, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (address.isNotEmpty) Text(address, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: brand.ink)),
                if (landmark.isNotEmpty) Text(landmark, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
              ]),
            ),
            if (route != null)
              TextButton(
                onPressed: () => launchUrl(route, mode: LaunchMode.externalApplication),
                child: Text(tr('Directions'), style: TextStyle(fontWeight: FontWeight.w800, color: brand.primary)),
              ),
          ]),
        ),
      ],
    );
  }
}

/// The bar at the bottom of a business page: the price, a short note and the next step.
class PlaceBookBar extends StatelessWidget {
  const PlaceBookBar({super.key, required this.label, required this.onTap, this.price, this.unit, this.note});

  /// "₹25,000"; left out when the place shows no price.
  final String? price;

  /// "a day", "/hr".
  final String? unit;
  final String? note;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.playerBorder)),
        boxShadow: [BoxShadow(color: Color(0x1416284C), blurRadius: 24, offset: Offset(0, -8))],
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
      child: Row(children: [
        Expanded(
          child: price == null
              ? (note == null
                  ? const SizedBox.shrink()
                  : Text(note!, maxLines: 2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.secondary)))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tr('from'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    // Shrinks rather than cuts when the unit is a long word (Tamil).
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: price, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: brand.ink)),
                          if (unit != null) TextSpan(text: ' $unit', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                        ]),
                        maxLines: 1,
                      ),
                    ),
                    if (note != null)
                      Text(note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                  ],
                ),
        ),
        const SizedBox(width: 12),
        FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.amber,
            foregroundColor: brand.primary,
            minimumSize: const Size(0, 52),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          child: Text(label),
        ),
      ]),
    );
  }
}

/// A hall's coming dates as cards: tap one to open it in the calendar.
class PlaceDateStrip extends StatelessWidget {
  const PlaceDateStrip({super.key, required this.dates, required this.onPick});
  final List<({String date, String state, String word})> dates;
  final void Function(String date) onPick;

  @override
  Widget build(BuildContext context) {
    if (dates.isEmpty) return const SizedBox.shrink();
    final brand = context.brand;
    const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: dates.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final d = dates[i];
          final when = DateTime.parse(d.date);
          final full = d.state == 'full';
          final free = d.state == 'free';
          final tone = full ? AppColors.textMuted : (free ? AppColors.secondary : const Color(0xFFB45309));
          return Material(
            color: full ? const Color(0xFFECEEF1) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: free ? AppColors.secondary : (full ? const Color(0xFFECEEF1) : AppColors.playerBorder), width: 1.5),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: full ? null : () => onPick(d.date),
              child: SizedBox(
                width: 76,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(tr(days[when.weekday - 1]), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                  Text('${when.day}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: full ? AppColors.textMuted : brand.ink)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(d.word, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: tone)),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The middle number for places counted by people: "1,200" over "seats".
PlaceStat? capacityStat(Object? capacity, Object? label) {
  final n = int.tryParse('${capacity ?? ''}') ?? 0;
  if (n <= 0) return null;
  final word = switch ('${label ?? ''}') {
    'Seating' => tr('seats'),
    'Guests' => tr('guests'),
    'Guests served' => tr('guests'),
    'People' => tr('people'),
    _ => tr('people'),
  };
  return PlaceStat(groupedNumber(n), word);
}

/// 1200 → "1,200" (Indian grouping: 1,00,000).
String groupedNumber(int n) {
  final s = '$n';
  if (s.length <= 3) return s;
  final last = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last';
}

/// "Verified by KoCourt · Why trust this place": opens the reasons.
class _TrustPill extends StatelessWidget {
  const _TrustPill({required this.placeId});

  final int placeId;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.16),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => showTrustSheet(context, placeId, onHelp: () => context.push('/help')),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.shield_outlined, size: 15, color: AppColors.amber),
            const SizedBox(width: 6),
            Flexible(
              child: Text(tr('Verified by KoCourt · Why trust this place'),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
            const Icon(Icons.chevron_right_rounded, size: 18, color: Colors.white),
          ]),
        ),
      ),
    );
  }
}
