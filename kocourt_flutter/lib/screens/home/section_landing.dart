import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'for_you.dart' show ForYouHeading, PopularRow, sectionTint;
import 'section_art.dart' show sectionArtKeys;
import 'widgets/free_now_stack.dart';
import 'sections_logic.dart';
import '../../core/lang.dart';

/// The top of a section's landing, laid out like Sports: what is free today, tomorrow or this
/// weekend, then the best liked near the customer (GET /explore/near?section=…&day=…).
class SectionHighlights extends StatefulWidget {
  const SectionHighlights({super.key, required this.section, required this.label});
  final String section;
  final String label;

  @override
  State<SectionHighlights> createState() => _SectionHighlightsState();
}

class _SectionHighlightsState extends State<SectionHighlights> {
  String _day = 'today';
  List<Map<String, dynamic>> _free = const [];
  List<Map<String, dynamic>> _popular = const [];
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final venues = context.read<VenueProvider>();
    setState(() => _loading = true);
    try {
      final res = await Api().get('/explore/near', params: {
        'section': widget.section,
        'day': _day,
        if (venues.userLat != null && venues.userLng != null) ...{'lat': venues.userLat, 'lng': venues.userLng},
      });
      if (!mounted || request != _request) return;
      final rows = nearRows(res.data);
      setState(() {
        _free = rows.freeNow;
        _popular = rows.popular;
        _loading = false;
      });
    } catch (_) {
      // The list below still shows; these rows just stay empty.
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  void _open(Map<String, dynamic> item) => context.push('/places/${item['id']}');

  /// Sports' big card, in this section's colours: the kind of business, rating, distance and price.
  FreeCardLook _look() {
    final t = sectionTint(widget.section);
    final section = widget.section;
    return FreeCardLook(
      tint: (_) => SportTint(t.bg, t.fg),
      tag: (p) => nearKind(p).toUpperCase(),
      pill: freeWhenLine,
      meta: (p) => [
        if (ratingLine(p).isNotEmpty) ratingLine(p),
        if (nearPriceLine(p).isNotEmpty) nearPriceLine(p),
        if (p['distance_km'] != null) '${p['distance_km']} km' else if ('${p['location'] ?? ''}'.isNotEmpty) '${p['location']}',
      ].join(' · '),
      photo: (p) => photoLink(p['image_url']),
      button: (_) => tr('View'),
      art: sectionArtKeys.contains(section) ? SvgPicture.asset('assets/sections/$section.svg', fit: BoxFit.contain) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sectionHasFreeRow(widget.section)) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Text(sectionFreeTitle(_day), style: AppFonts.display(fontSize: 20)),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Row(
              children: [
                for (final day in sectionFreeDays)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Semantics(
                      identifier: 'section_day_$day',
                      // The same chips as Sports' "Now · Tonight · Tomorrow 7 AM".
                      child: ChoiceChip(
                        label: Text(sectionDayChip(day)),
                        selected: _day == day,
                        selectedColor: brand.primary,
                        backgroundColor: Colors.white,
                        side: BorderSide(color: _day == day ? brand.primary : AppColors.playerBorder),
                        shape: const StadiumBorder(),
                        labelStyle: AppFonts.body(fontSize: 14, fontWeight: FontWeight.w700, color: _day == day ? Colors.white : AppColors.playerInk),
                        showCheckmark: false,
                        onSelected: (_) {
                          if (_day == day) return;
                          HapticFeedback.selectionClick();
                          setState(() => _day = day);
                          _load();
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (_free.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Text(
                _loading ? tr('Checking who is free…') : tr('Nothing free nearby on that day. Try another day.'),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: FreeNowStack(key: ValueKey('free_${widget.section}_$_day'), venues: _free.take(5).toList(), look: _look(), onOpen: _open),
            ),
        ],
        const SectionEntryTile(),
        if (_popular.isNotEmpty) ...[
          ForYouHeading(trf('Popular in {0}', [widget.label])),
          for (final p in _popular.take(4))
            PopularRow(
              kind: nearKind(p),
              name: '${p['name'] ?? ''}',
              line: [
                if (ratingLine(p).isNotEmpty) ratingLine(p),
                if (p['distance_km'] != null) trf('{0} km away', [p['distance_km']]),
                if (nearPriceLine(p).isNotEmpty) nearPriceLine(p),
              ].join(' · '),
              photo: photoLink(p['image_url']),
              section: widget.section,
              onTap: () => _open(p),
            ),
        ],
      ],
    );
  }
}

/// Like Sports' "Games, events and classes": the customer's own bookings and enquiries, a tap
/// from every section. Hidden for a guest.
class SectionEntryTile extends StatelessWidget {
  const SectionEntryTile({super.key});

  @override
  Widget build(BuildContext context) {
    if (!context.watch<AuthProvider>().isLoggedIn) return const SizedBox.shrink();
    final brand = context.brand;
    Widget tile(String id, IconData icon, String title, String line, String route) => Expanded(
      child: Semantics(
        button: true,
        identifier: id,
        label: title,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => context.push(route),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.playerBorder)),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(11)),
                  child: Icon(icon, size: 19, color: brand.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                      Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(
        children: [
          Row(children: [tile('section_bookings', AppIcons.calendarDays, tr('Your bookings'), tr('Times and payments'), '/bookings')]),
          const SizedBox(height: 8),
          Row(children: [tile('section_enquiries', Icons.forum_outlined, tr('Your enquiries'), tr('Prices and replies'), '/enquiries')]),
        ],
      ),
    );
  }
}
