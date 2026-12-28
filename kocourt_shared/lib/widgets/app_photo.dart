import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'app_loader.dart';

/// A photo from the internet. While it loads, a soft lavender wash with a passing shine
/// holds its place; then the photo fades in instead of popping. Photos are cached, so a
/// photo seen on a card shows at once on the next page.
class AppPhoto extends StatelessWidget {
  const AppPhoto(this.url, {super.key, this.fit = BoxFit.cover, this.width, this.height, this.tint, this.error});

  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;

  /// The colour of the wash while loading, for example the section's tint.
  final Color? tint;

  /// Shown when the photo cannot load; the wash by default.
  final Widget? error;

  @override
  Widget build(BuildContext context) {
    final wash = _Wash(tint: tint, width: width, height: height);
    if (url.isEmpty) return error ?? wash;
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      width: width,
      height: height,
      fadeInDuration: const Duration(milliseconds: 280),
      fadeOutDuration: const Duration(milliseconds: 120),
      fadeInCurve: Curves.easeOut,
      placeholder: (_, _) => AppShimmer(child: wash),
      errorWidget: (_, _, _) => error ?? wash,
    );
  }
}

class _Wash extends StatelessWidget {
  const _Wash({this.tint, this.width, this.height});

  final Color? tint;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final c = tint ?? const Color(0xFFF3EBDB);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c, Color.lerp(c, Colors.white, 0.55)!],
        ),
      ),
    );
  }
}
