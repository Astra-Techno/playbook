import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Sections with their own drawing in `assets/sections/<key>.svg`.
const sectionArtKeys = {
  'sports', 'venues', 'events', 'beauty', 'home', 'health',
  'learning', 'vehicles', 'repairs', 'pets', 'everyday',
};

/// Width over height of every section drawing.
const sectionArtAspect = 340 / 256;

/// The drawing for a section, cut to that section's own shape: a ticket for
/// sports, a mandapam arch for halls, gopuram steps for weddings and events,
/// and so on. A section with no drawing gets a purple panel with its icon.
class SectionArt extends StatelessWidget {
  const SectionArt({super.key, required this.sectionKey, required this.fallbackIcon});

  final String sectionKey;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final art = sectionArtKeys.contains(sectionKey)
        ? SvgPicture.asset('assets/sections/$sectionKey.svg', fit: BoxFit.cover)
        : DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF8B5CF6), Color(0xFF3B0F8C)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Center(child: Icon(fallbackIcon, size: 40, color: Colors.white)),
          );
    return AspectRatio(
      aspectRatio: sectionArtAspect,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipPath(clipper: SectionShapeClipper(sectionKey), child: art),
          if (sectionKey == 'learning') const CustomPaint(painter: _PageFoldPainter()),
        ],
      ),
    );
  }
}

/// Each section's cut-out shape, worked out from the tile's size.
class SectionShapeClipper extends CustomClipper<Path> {
  const SectionShapeClipper(this.sectionKey);

  final String sectionKey;

  @override
  Path getClip(Size size) => sectionShape(sectionKey, size);

  @override
  bool shouldReclip(SectionShapeClipper oldClipper) => oldClipper.sectionKey != sectionKey;
}

Path _poly(Size s, List<(double, double)> pts) =>
    Path()..addPolygon([for (final (x, y) in pts) Offset(x * s.width, y * s.height)], true);

Path _rrect(Size s, {Radius tl = _r, Radius tr = _r, Radius bl = _r, Radius br = _r}) =>
    Path()..addRRect(RRect.fromRectAndCorners(Offset.zero & s, topLeft: tl, topRight: tr, bottomLeft: bl, bottomRight: br));

const _r = Radius.circular(14);

Path _both(Path a, Path b) => Path.combine(PathOperation.intersect, a, b);

/// The shape for [key] at [size]. Shared with tests.
Path sectionShape(String key, Size size) {
  final w = size.width, h = size.height;
  switch (key) {
    case 'sports': // a ticket with a notch on each side
      return _both(_rrect(size), _poly(size, [(0, 0), (1, 0), (1, .38), (.93, .5), (1, .62), (1, 1), (0, 1), (0, .62), (.07, .5), (0, .38)]));
    case 'venues': // a mandapam arch
      final top = Radius.elliptical(w / 2, h * .44);
      return _rrect(size, tl: top, tr: top);
    case 'events': // gopuram steps
      return _both(_rrect(size, tl: Radius.zero, tr: Radius.zero),
          _poly(size, [(0, 1), (0, .34), (.14, .34), (.14, .22), (.28, .22), (.28, .11), (.4, .11), (.4, 0), (.6, 0), (.6, .11), (.72, .11), (.72, .22), (.86, .22), (.86, .34), (1, .34), (1, 1)]));
    case 'beauty': // a petal
      final big = Radius.circular(math.min(64, h / 2));
      return _rrect(size, tl: big, br: big);
    case 'home': // a hex nut
      return _poly(size, [(.18, 0), (.82, 0), (1, .5), (.82, 1), (.18, 1), (0, .5)]);
    case 'health': // a capsule
      return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h / 2)));
    case 'learning': // a page with a folded corner
      return _both(_rrect(size, tr: Radius.zero), _poly(size, [(0, 0), (.8, 0), (1, .28), (1, 1), (0, 1)]));
    case 'vehicles': // a speed slant
      return _both(_rrect(size), _poly(size, [(.11, 0), (1, 0), (.89, 1), (0, 1)]));
    case 'repairs': // a bolt head
      return _both(_rrect(size), _poly(size, [(.12, 0), (.88, 0), (1, .16), (1, .84), (.88, 1), (.12, 1), (0, .84), (0, .16)]));
    case 'pets': // a pebble
      return _rrect(size,
          tl: Radius.elliptical(w * .5, h * .5), tr: Radius.elliptical(w * .5, h * .5),
          bl: Radius.elliptical(w * .3, h * .3), br: Radius.elliptical(w * .3, h * .3));
    case 'everyday': // a tag
      return _both(_rrect(size), _poly(size, [(.1, 0), (1, 0), (1, 1), (.1, 1), (0, .5)]));
    default:
      return _rrect(size);
  }
}

/// The turned-down corner on the Learning page.
class _PageFoldPainter extends CustomPainter {
  const _PageFoldPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final fold = Path()
      ..moveTo(size.width * .8, 0)
      ..lineTo(size.width * .8, size.height * .28)
      ..lineTo(size.width, size.height * .28)
      ..close();
    canvas.drawPath(fold, Paint()..color = const Color(0xFFDDD6FE));
  }

  @override
  bool shouldRepaint(_PageFoldPainter oldDelegate) => false;
}
