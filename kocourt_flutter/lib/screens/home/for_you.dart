// The "For you" home: purple header with search, a swiping banner, the next booking,
// a grid of sections, things free right now, picture cards by need and popular places.
// Matches the approved home design (Home page redesign canvas, "A and B colours with
// the image banner").

import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'home_sections.dart';
import 'section_art.dart';
import 'home_rows.dart' show HomeBannerCard;
import 'sections_logic.dart';
import '../../core/lang.dart';

/// The key Home uses for the "For you" page (the sections use theirs: 'sports', 'venues'…).
const forYouKey = 'foryou';

/// Icon tint per section: a soft square behind a deeper icon, as in the design.
({Color bg, Color fg}) sectionTint(String key) => switch (key) {
  'sports' => (bg: const Color(0xFFE6F4EA), fg: const Color(0xFF15803D)),
  'venues' => (bg: const Color(0xFFECEEF1), fg: const Color(0xFF16284C)),
  'events' => (bg: const Color(0xFFFDECF3), fg: const Color(0xFFBE185D)),
  'home' => (bg: const Color(0xFFFEF3E2), fg: const Color(0xFFB45309)),
  'beauty' => (bg: const Color(0xFFFCE8EF), fg: const Color(0xFF9D174D)),
  'health' => (bg: const Color(0xFFE6F7F5), fg: const Color(0xFF0F766E)),
  'learning' => (bg: const Color(0xFFEEF0FF), fg: const Color(0xFF4338CA)),
  'vehicles' => (bg: const Color(0xFFE8F0FE), fg: const Color(0xFF1D4ED8)),
  'repairs' => (bg: const Color(0xFFF1F1F4), fg: const Color(0xFF3F3B4A)),
  'everyday' => (bg: const Color(0xFFFEF9C3), fg: const Color(0xFF854D0E)),
  'pets' => (bg: const Color(0xFFECFCCB), fg: const Color(0xFF3F6212)),
  _ => (bg: const Color(0xFFECEEF1), fg: const Color(0xFF0E1A33)),
};

/// One section in the top row: its drawing and name together on the section's own soft
/// colour, so each reads as one card and the row stays tight. The chosen one gets a navy ring.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.sectionKey, required this.label, required this.onTap, this.selected = false});
  final String sectionKey;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  // Tamil words are longer: a wider card keeps each word whole.
  static double get width => inTamil ? 96 : 74;
  static double get height => inTamil ? 90 : 86;
  static const gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final key = sectionKey;
    final brand = context.brand;
    final t = switch (key) {
      'foryou' => (bg: const Color(0xFFFFF3DC), fg: brand.primary),
      'all' => (bg: const Color(0xFFECEEF1), fg: brand.ink),
      _ => sectionTint(key),
    };
    final art = key == 'all'
        ? Icon(Icons.grid_view_rounded, size: 26, color: t.fg)
        : sectionArtKeys.contains(key)
            ? SvgPicture.asset('assets/sections/$key.svg', fit: BoxFit.contain)
            : Icon(sectionIcon(key), size: 26, color: t.fg);
    return Semantics(
      button: true,
      selected: selected,
      identifier: 'section_$key',
      label: label,
      excludeSemantics: true,
      child: Material(
        color: t.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? brand.primary : Colors.transparent, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: width,
            height: height,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 8, 5, 6),
              child: Column(
                children: [
                  SizedBox(width: 40, height: 40, child: Center(child: art)),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Center(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        // A big phone text size still fits the card.
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.1),
                        style: TextStyle(
                          fontSize: inTamil ? 10 : 11,
                          height: 1.12,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                          color: brand.ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Good morning", "Good afternoon" or "Good evening", with the first name when signed in.
String greetingFor(DateTime now, String firstName) {
  final name = firstName.trim();
  if (now.hour < 12) return name.isEmpty ? tr('Good morning') : trf('Good morning, {0}', [name]);
  if (now.hour < 17) return name.isEmpty ? tr('Good afternoon') : trf('Good afternoon, {0}', [name]);
  return name.isEmpty ? tr('Good evening') : trf('Good evening, {0}', [name]);
}

/// The slim, light top of the For you page: the greeting, the area (tap to change),
/// the bell and the avatar. Search lives in the bottom bar.
class ForYouHeader extends StatelessWidget {
  const ForYouHeader({
    super.key,
    required this.place,
    required this.firstName,
    this.fullName = '',
    required this.signedIn,
    this.avatarUrl,
    required this.unread,
    required this.onPlace,
    required this.onBell,
    required this.onAvatar,
  });

  final String place;
  final String firstName;
  /// The whole name, for the avatar's initials.
  final String fullName;
  final bool signedIn;
  final String? avatarUrl;
  final int unread;
  final VoidCallback onPlace;
  final VoidCallback onBell;
  final VoidCallback onAvatar;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    final top = MediaQuery.paddingOf(context).top;
    // White, like the page under it: colour is kept for the icons and highlights.
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(20, top + 10, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  greetingFor(DateTime.now(), firstName),
                  maxLines: inTamil ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: inTamil ? 19 : 22, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: brand.ink),
                ),
                Semantics(
                  button: true,
                  label: trf('Location: {0}. Change', [place]),
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: onPlace,
                    borderRadius: BorderRadius.circular(10),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 32),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(AppIcons.mapPin, size: 15, color: Color(0xFFB45309)),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(place,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFFB45309)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: tr('Open notifications'),
            excludeSemantics: true,
            child: InkWell(
              onTap: onBell,
              customBorder: const CircleBorder(),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: brand.ink.withValues(alpha: 0.10), blurRadius: 6, offset: const Offset(0, 1))],
                    ),
                    child: Icon(AppIcons.bell, size: 20, color: brand.ink),
                  ),
                  if (unread > 0)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                        decoration: const BoxDecoration(color: AppColors.error, shape: BoxShape.circle),
                        child: Text(unread > 9 ? '9+' : '$unread',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (!signedIn)
            SizedBox(
              height: 44,
              child: FilledButton(
                onPressed: onAvatar,
                style: FilledButton.styleFrom(
                  backgroundColor: brand.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                ),
                child: Text(tr('Sign in'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            )
          else
            Semantics(
              label: trf('Signed in as {0}', [firstName]),
              child: AppAvatar(name: fullName.isEmpty ? firstName : fullName, url: avatarUrl, size: 44),
            ),
        ],
      ),
    );
  }
}

/// The coloured section row under the top: each section's drawing on its own soft
/// tint, scrolling sideways, then a tile for all of them.
class SectionRail extends StatelessWidget {
  const SectionRail({super.key, required this.sections, required this.onOpen});
  final List<Map<String, dynamic>> sections;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final keys = [for (final s in sections) '${s['key']}'];
    final items = [...keys, if (keys.length > 4) 'all'];
    // White, the same as the header above it and the page under it.
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: SizedBox(
        height: SectionCard.height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: SectionCard.gap),
          itemBuilder: (context, i) {
            final key = items[i];
            final all = key == 'all';
            return SectionCard(
              sectionKey: key,
              label: all ? tr('All') : sectionTab(key),
              onTap: () {
                HapticFeedback.selectionClick();
                all ? SectionGrid.showAll(context, sections, onOpen) : onOpen(key);
              },
            );
          },
        ),
      ),
    );
  }
}

/// One slide of the banner.
class _Slide {
  const _Slide(this.badge, this.title, this.line, this.cta, this.section, this.icon, this.colors);
  final String badge, title, line, cta, section;
  final IconData icon;
  final List<Color> colors;
}

/// The swiping banner: one slide per kind of thing worth booking now, for the sections
/// the customer has near them (sports always).
class HeroBanner extends StatefulWidget {
  const HeroBanner({super.key, required this.sections, required this.onOpen, this.banners = const []});
  final List<Map<String, dynamic>> sections;
  final ValueChanged<String> onOpen;
  /// Banners an admin set (GET /explore/home). When there are none, the built-in slides show.
  final List<Map<String, dynamic>> banners;

  @override
  State<HeroBanner> createState() => _HeroBannerState();
}

class _HeroBannerState extends State<HeroBanner> {
  final _pages = PageController();
  int _page = 0;
  Timer? _timer;

  List<_Slide> get _slides {
    final have = {for (final s in widget.sections) '${s['key']}'};
    final all = [
      _Slide(tr('WEDDING SEASON'), tr('Book your hall for the big day'), tr('See free dates and send one enquiry'), tr('See halls'),
          'venues', Icons.celebration_outlined, const [Color(0xFF8FA3C7), Color(0xFF22396B), Color(0xFF0E1A33)]),
      _Slide(tr('PLAY TONIGHT'), tr('Courts free near you'), tr('Badminton, turf and cricket nets by the hour'), tr('See courts'),
          'sports', Icons.sports_tennis_rounded, const [Color(0xFF2A4479), Color(0xFF16284C), Color(0xFF0B1529)]),
      _Slide(tr('AT YOUR DOOR'), tr('AC service, plumber, electrician'), tr('They come to you; pay after the work'), tr('Book a visit'),
          'home', Icons.home_repair_service_outlined, const [Color(0xFF8FA3C7), Color(0xFF2A4479), Color(0xFF0E1A33)]),
      _Slide(tr('NEW TERM'), tr('Classes for every age'), tr('Dance, music, tuition and more, by the month'), tr('See classes'),
          'learning', Icons.school_outlined, const [Color(0xFFA5B4FC), Color(0xFF4F46E5), Color(0xFF1E1B4B)]),
    ];
    final shown = all.where((s) => have.contains(s.section)).toList();
    return shown.isEmpty ? [all[1]] : shown;
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !_pages.hasClients) return;
      if (MediaQuery.disableAnimationsOf(context)) return;
      final n = widget.banners.isNotEmpty ? widget.banners.length : _slides.length;
      if (n < 2) return;
      _pages.animateToPage((_page + 1) % n, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banners = widget.banners;
    final slides = banners.isNotEmpty ? const <_Slide>[] : _slides;
    final count = banners.isNotEmpty ? banners.length : slides.length;
    if (_page >= count) _page = 0;
    return Column(
      children: [
        SizedBox(
          height: 200,
          child: PageView.builder(
            controller: _pages,
            itemCount: count,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: banners.isNotEmpty
                  ? HomeBannerCard(card: banners[i], onOpen: () => widget.onOpen('${banners[i]['section'] ?? 'sports'}'))
                  : _SlideCard(slide: slides[i], onOpen: () => widget.onOpen(slides[i].section)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _page ? context.brand.ink : const Color(0xFFD4D1DC),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SlideCard extends StatelessWidget {
  const _SlideCard({required this.slide, required this.onOpen});
  final _Slide slide;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${slide.title}. ${slide.line}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onOpen,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(colors: slide.colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Stack(
            children: [
              Positioned(right: -20, top: -10, child: Icon(slide.icon, size: 170, color: Colors.white.withValues(alpha: 0.16))),
              Positioned(left: 30, bottom: 70, child: Container(width: 46, height: 46, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), shape: BoxShape.circle))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(6)),
                      child: Text(slide.badge,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: context.brand.primary)),
                    ),
                    const Spacer(),
                    Text(slide.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 24, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: Colors.white)),
                    const SizedBox(height: 6),
                    Text(slide.line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: Colors.white.withValues(alpha: 0.88))),
                    const SizedBox(height: 12),
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(99)),
                      child: Text(slide.cta, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: context.brand.primary)),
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

/// A section heading with an optional link on the right.
class ForYouHeading extends StatelessWidget {
  const ForYouHeading(this.title, {super.key, this.sub, this.link, this.onLink});
  final String title;
  final String? sub;
  final String? link;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w800, color: context.brand.ink)),
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  ),
              ],
            ),
          ),
          if (link != null)
            InkWell(
              onTap: onLink,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(link!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: context.brand.primary)),
                    Icon(Icons.chevron_right_rounded, size: 18, color: context.brand.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Browse by section: up to seven sections and a tile for all of them.
class SectionGrid extends StatelessWidget {
  const SectionGrid({super.key, required this.sections, required this.onOpen});
  final List<Map<String, dynamic>> sections;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final shown = sections.take(sections.length > 8 ? 7 : 8).toList();
    final more = sections.length > shown.length;
    final tiles = <Widget>[
      for (final s in shown) _tile(context, '${s['key']}', sectionTab('${s['key']}'), sectionIcon('${s['key']}'), () => onOpen('${s['key']}')),
      if (more) _tile(context, 'all', trf('All {0} sections', [sections.length]), Icons.grid_view_rounded, () => showAll(context, sections, onOpen)),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(builder: (context, box) {
        // Four tiles a row: the drawing on a lavender square, then the name.
        final w = (box.maxWidth - 30) / 4;
        final labelH = inTamil ? 30.0 : 32.0;
        return GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 10,
          childAspectRatio: w / (w + 6 + labelH),
          children: tiles,
        );
      }),
    );
  }

  Widget _tile(BuildContext context, String key, String label, IconData icon, VoidCallback onTap) {
    return Semantics(
      button: true,
      identifier: 'section_$key',
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            SectionArt(sectionKey: key, fallbackIcon: icon),
            const SizedBox(height: 6),
            Flexible(
              child: Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: inTamil ? 10.5 : 12, height: 1.2, fontWeight: FontWeight.w600, color: context.brand.ink)),
            ),
          ],
        ),
      ),
    );
  }

  /// Every section in a sheet.
  static void showAll(BuildContext context, List<Map<String, dynamic>> sections, ValueChanged<String> onOpen) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('All sections'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: context.brand.ink)),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final s in sections)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: sectionTint('${s['key']}').bg, borderRadius: BorderRadius.circular(12)),
                          child: Icon(sectionIcon('${s['key']}'), size: 22, color: sectionTint('${s['key']}').fg),
                        ),
                        title: Text(sectionTab('${s['key']}')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.pop(ctx);
                          onOpen('${s['key']}');
                        },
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

/// "What are you planning?": tall picture cards, one per need, each opening a section.
class PlanningRow extends StatelessWidget {
  const PlanningRow({super.key, required this.onOpen});
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final cards = [
      (tr('A wedding or function'), tr('Hall, food, decor, photos'), 'venues', Icons.favorite_border_rounded, const [Color(0xFFF472B6), Color(0xFF9D174D)]),
      (tr('Fix something at home'), tr('AC, plumber, electrician'), 'home', Icons.build_outlined, const [Color(0xFFFBBF24), Color(0xFFC2410C)]),
      (tr('Look after yourself'), tr('Salon, doctor, gym'), 'beauty', Icons.spa_outlined, const [Color(0xFF2A4479), Color(0xFF0E1A33)]),
      (tr('Play and learn'), tr('Courts and classes'), 'sports', Icons.sports_tennis_rounded, const [Color(0xFF34D399), Color(0xFF047857)]),
    ];
    return SizedBox(
      height: 200,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: cards.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final (title, line, section, icon, colors) = cards[i];
          return Semantics(
            button: true,
            label: '$title. $line',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: () => onOpen(section),
              child: Container(
                width: 150,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
                ),
                child: Stack(
                  children: [
                    Positioned(left: 0, right: 0, top: 22, child: Icon(icon, size: 64, color: Colors.white.withValues(alpha: 0.92))),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 110,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Colors.black.withValues(alpha: 0.35), Colors.transparent],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              maxLines: 2,
                              style: const TextStyle(fontSize: 16, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white)),
                          const SizedBox(height: 4),
                          Text(line,
                              maxLines: 2,
                              style: TextStyle(fontSize: 12, height: 1.25, color: Colors.white.withValues(alpha: 0.92))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A row in Popular near you: photo (or a tinted icon), kind, name and a line.
class PopularRow extends StatelessWidget {
  const PopularRow({super.key, required this.kind, required this.name, required this.line, this.photo, required this.section, required this.onTap});
  final String kind, name, line, section;
  final String? photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = sectionTint(section);
    final fallback = Container(
      color: t.fg,
      alignment: Alignment.center,
      child: Icon(sectionIcon(section), size: 32, color: Colors.white),
    );
    return Semantics(
      button: true,
      label: '$name, $line',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: photo == null || photo!.isEmpty
                      ? fallback
                      : CachedNetworkImage(imageUrl: photo!, fit: BoxFit.cover, placeholder: (_, _) => fallback, errorWidget: (_, _, _) => fallback),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(kind.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: t.fg)),
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: context.brand.ink)),
                    const SizedBox(height: 2),
                    Text(line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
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

/// A compact card in Free right now: the section's colour and drawing, the name, what it is
/// and its price, and a green "Free 1 PM" pill.
class FreeNowCard extends StatelessWidget {
  const FreeNowCard({super.key, required this.when, required this.kind, required this.name, required this.line, required this.onTap, this.section = 'sports'});
  final String when, kind, name, line, section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tint = sectionTint(section);
    return Semantics(
      button: true,
      label: '$when, $name, $line',
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            width: 264,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: tint.bg, borderRadius: BorderRadius.circular(14)),
                  child: sectionArtKeys.contains(section)
                      ? SvgPicture.asset('assets/sections/$section.svg', fit: BoxFit.contain)
                      : Icon(Icons.storefront_outlined, color: tint.fg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.brand.ink)),
                      const SizedBox(height: 1),
                      Text([kind, line].where((t) => t.isNotEmpty).join(' · '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(20)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle)),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(when,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
                            ),
                          ],
                        ),
                      ),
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

/// A tall photo card in Popular near you: the photo with its rating over it, an offer
/// ribbon on the corner, then the name and a line (distance and price).
class PopularCard extends StatelessWidget {
  const PopularCard({super.key, required this.name, required this.line, this.photo, required this.section, this.rating, this.reviews = 0, this.ribbon, required this.onTap});
  final String name, line, section;
  final String? photo;
  final num? rating;
  final int reviews;
  /// The offer's badge ("20% OFF"), when the place runs one.
  final String? ribbon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = sectionTint(section);
    final fallback = Container(
      color: t.bg,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: sectionArtKeys.contains(section)
          ? SvgPicture.asset('assets/sections/$section.svg', fit: BoxFit.contain)
          : Icon(sectionIcon(section), size: 40, color: t.fg),
    );
    final rated = rating != null && rating! > 0;
    return Semantics(
      button: true,
      label: [name, line, if (rated) trf('rated {0}', [rating]), ?ribbon].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 148,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: 190,
                  width: 148,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      photo == null || photo!.isEmpty
                          ? fallback
                          : CachedNetworkImage(imageUrl: photo!, fit: BoxFit.cover, placeholder: (_, _) => fallback, errorWidget: (_, _, _) => fallback),
                      if (rated)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000E1A33), Color(0xD90E1A33)]),
                            ),
                            child: Text(reviews > 0 ? '★ $rating · $reviews' : '★ $rating',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                      if (ribbon != null && ribbon!.isNotEmpty)
                        Positioned(
                          top: 0,
                          right: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: const BoxDecoration(
                              color: AppColors.amber,
                              borderRadius: BorderRadius.only(bottomLeft: Radius.circular(10)),
                            ),
                            child: Text(ribbon!, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primary)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w700, color: context.brand.ink)),
              Text(line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
