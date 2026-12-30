import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Sections with their own drawing in `assets/sections/<key>.svg`.
const sectionArtKeys = {
  'sports', 'venues', 'events', 'beauty', 'home', 'health',
  'learning', 'vehicles', 'repairs', 'pets', 'everyday',
};

/// The soft lavender behind every section drawing.
const sectionTileColor = Color(0xFFEFE7D7);

/// A section's drawing on a soft lavender rounded square, the same for every
/// section so the grid reads as one set. A section with no drawing shows its icon.
class SectionArt extends StatelessWidget {
  const SectionArt({super.key, required this.sectionKey, required this.fallbackIcon, this.radius = 18, this.padding = 8, this.box = true});

  final String sectionKey;
  final IconData fallbackIcon;
  final double radius;
  final double padding;
  /// false: the drawing alone, with no square behind it (the Home section row).
  final bool box;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(color: box ? sectionTileColor : null, borderRadius: BorderRadius.circular(radius)),
        child: Padding(
          padding: EdgeInsets.all(padding),
          child: sectionArtKeys.contains(sectionKey)
              ? SvgPicture.asset('assets/sections/$sectionKey.svg', fit: BoxFit.contain)
              : Icon(fallbackIcon, size: 30, color: const Color(0xFF16284C)),
        ),
      ),
    );
  }
}
