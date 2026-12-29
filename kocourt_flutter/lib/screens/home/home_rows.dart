// The new Home's rows (the navy, cream and amber design): banners and collections set by
// admins, Trending (booked most this week) and Top rated. Data from GET /explore/home.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'section_art.dart';
import 'sections_logic.dart';
import '../../core/lang.dart';

/// A section drawing, or nothing for a key with none.
Widget _art(Object? key, double size) {
  final k = '$key';
  if (!sectionArtKeys.contains(k)) return SizedBox(width: size, height: size);
  return SvgPicture.asset('assets/sections/$k.svg', width: size, height: size, fit: BoxFit.contain);
}

/// The photo of a Home card: a court's photo or a place's, or its section's drawing on cream.
Widget _photo(Map<String, dynamic> p) {
  final url = p['page'] == 'court' ? getVenueImage(p) : photoLink(p['image_url']);
  final fallback = Container(
    color: sectionTileColor,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(14),
    child: _art(p['section'] ?? 'sports', 80),
  );
  if (url.isEmpty) return fallback;
  return CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, placeholder: (_, _) => fallback, errorWidget: (_, _, _) => fallback);
}

/// One banner an admin set: badge, title, line and button on the left, the section drawing on the right.
class HomeBannerCard extends StatelessWidget {
  const HomeBannerCard({super.key, required this.card, required this.onOpen});
  final Map<String, dynamic> card;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final title = cardText(card, 'title');
    final line = cardText(card, 'line');
    final badge = cardText(card, 'badge');
    final cta = cardText(card, 'cta');
    final colors = cardTone(card['tone']);
    return Semantics(
      button: true,
      label: [title, line].where((s) => s.isNotEmpty).join('. '),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onOpen,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Stack(
            children: [
              Positioned(right: 10, bottom: 12, child: _art(card['art'] ?? card['section'], 118)),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 128, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (badge.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(6)),
                        child: Text(badge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.playerPrimary)),
                      ),
                    const Spacer(),
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 22, height: 1.12, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: Colors.white)),
                    if (line.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(line,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, height: 1.25, color: Colors.white.withValues(alpha: 0.88))),
                    ],
                    const SizedBox(height: 12),
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(99)),
                      child: Text(cta.isNotEmpty ? cta : tr('See all'),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.playerPrimary)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Trending near you: the most booked this week, as photo cards that scroll sideways.
class TrendingRow extends StatelessWidget {
  const TrendingRow({super.key, required this.items, required this.onOpen});
  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>> onOpen;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 222,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) => _TrendingCard(item: items[i], onTap: () => onOpen(items[i])),
      ),
    );
  }
}

class _TrendingCard extends StatelessWidget {
  const _TrendingCard({required this.item, required this.onTap});
  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final booked = bookedLine(item['booked_week']);
    final rating = item['rating'];
    final reviews = item['reviews'] is num ? (item['reviews'] as num).toInt() : 0;
    final where = [nearKind(item), if (item['distance_km'] != null) '${item['distance_km']} km'].where((s) => s.isNotEmpty).join(' · ');
    final price = nearPriceLine(item);
    return Semantics(
      button: true,
      label: [item['name'], booked, if (rating != null) '★ $rating', where, price].where((s) => '$s'.isNotEmpty).join(', '),
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            width: 196,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 118,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _photo(item),
                      if (booked.isNotEmpty)
                        Positioned(
                          left: 8,
                          top: 8,
                          right: 8,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: AppColors.playerPrimary.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(99)),
                              child: Text(booked,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                            ),
                          ),
                        ),
                      if (rating != null)
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, size: 14, color: AppColors.amber),
                                const SizedBox(width: 2),
                                Text(reviews > 0 ? '$rating ($reviews)' : '$rating',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.playerInk)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Text('${item['name'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.brand.ink)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                  child: Text(where, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                ),
                if (price.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    child: Text(price,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.brand.ink)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Collections: small coloured cards two to a row, each opening its section.
class CollectionGrid extends StatelessWidget {
  const CollectionGrid({super.key, required this.items, required this.onOpen});
  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>> onOpen;

  @override
  Widget build(BuildContext context) {
    final shown = items.take(6).toList();
    final w = (MediaQuery.sizeOf(context).width.clamp(0.0, 600.0) - 40 - 10) / 2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final c in shown) SizedBox(width: w, child: _CollectionCard(card: c, onTap: () => onOpen(c))),
        ],
      ),
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.card, required this.onTap});
  final Map<String, dynamic> card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = cardText(card, 'title');
    final count = collectionCountLine(card['count']);
    final line = count.isNotEmpty ? count : cardText(card, 'line');
    return Semantics(
      button: true,
      label: [title, line].where((s) => s.isNotEmpty).join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 92,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(colors: cardTone(card['tone']), begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Stack(
            children: [
              Positioned(right: 4, bottom: 4, child: _art(card['art'] ?? card['section'], 58)),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 56, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14.5, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white)),
                    const Spacer(),
                    if (line.isNotEmpty)
                      Text(line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.9))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top rated near you: a numbered list with the rating on the right.
class TopRatedList extends StatelessWidget {
  const TopRatedList({super.key, required this.items, required this.onOpen});
  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.playerBorder),
            _TopRatedRow(rank: i + 1, item: items[i], onTap: () => onOpen(items[i])),
          ],
        ],
      ),
    );
  }
}

class _TopRatedRow extends StatelessWidget {
  const _TopRatedRow({required this.rank, required this.item, required this.onTap});
  final int rank;
  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reviews = item['reviews'] is num ? (item['reviews'] as num).toInt() : 0;
    final line = [
      nearKind(item),
      if (item['distance_km'] != null) '${item['distance_km']} km',
      if (reviews > 0) reviews == 1 ? tr('1 review') : trf('{0} reviews', [reviews]),
    ].where((s) => s.isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      label: '$rank. ${item['name']}, ★ ${item['rating']}, $line',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text('$rank', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.playerPrimary)),
              ),
              const SizedBox(width: 8),
              ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 44, height: 44, child: _photo(item))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${item['name'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.brand.ink)),
                    Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFE7F8F0), borderRadius: BorderRadius.circular(8)),
                child: Text('${item['rating']} ★', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.secondary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Offers for you": navy photo cards with the offer's badge, the place and the offer's line.
/// Chips pick a section when offers come from more than one.
class OffersRow extends StatefulWidget {
  const OffersRow({super.key, required this.items, required this.onOpen});
  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>> onOpen;

  @override
  State<OffersRow> createState() => _OffersRowState();
}

class _OffersRowState extends State<OffersRow> {
  String _section = '';

  @override
  Widget build(BuildContext context) {
    final sections = <String>{for (final o in widget.items) '${(o['place'] as Map?)?['section'] ?? 'sports'}'}.toList();
    final shown = _section.isEmpty ? widget.items : widget.items.where((o) => '${(o['place'] as Map?)?['section'] ?? 'sports'}' == _section).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: shown.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _OfferCard(offer: shown[i], onTap: () => widget.onOpen(shown[i])),
          ),
        ),
        if (sections.length > 1)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              children: [
                for (final key in ['', ...sections])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(key.isEmpty ? tr('All offers') : sectionTab(key)),
                      selected: _section == key,
                      onSelected: (_) => setState(() => _section = key),
                      selectedColor: AppColors.primary,
                      labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _section == key ? Colors.white : AppColors.primary),
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: AppColors.playerBorder),
                      showCheckmark: false,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.onTap});
  final Map<String, dynamic> offer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final place = Map<String, dynamic>.from((offer['place'] as Map?) ?? const {});
    final badge = PaymentService.pick(offer, 'badge');
    final title = PaymentService.pick(offer, 'title');
    final line = [place['name'], PaymentService.pick(offer, 'line')].where((s) => '${s ?? ''}'.isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      label: '$title, $line',
      excludeSemantics: true,
      child: Material(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 250,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(opacity: 0.55, child: _photo(place)),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x3316284C), Color(0xF216284C)]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(6)),
                        child: Text(badge, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.primary)),
                      ),
                      const Spacer(),
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
                      Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Color(0xDDFFFFFF))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
