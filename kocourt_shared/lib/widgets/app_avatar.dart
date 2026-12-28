import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/fonts.dart';
import '../core/theme.dart';

/// A person's picture as everyday apps show it: a circle with a thin white ring and a soft
/// shadow. With no photo, their initials (up to two) in the brand colour on soft lavender.
class AppAvatar extends StatelessWidget {
  const AppAvatar({super.key, required this.name, this.url, this.size = 44});

  final String name;
  final String? url;
  final double size;

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    final first = words.first.characters.first;
    final last = words.length > 1 ? words.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    final hasPhoto = url != null && url!.isNotEmpty;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFEFE7D7),
        border: Border.all(color: Colors.white, width: size >= 56 ? 3 : 2),
        boxShadow: [BoxShadow(color: brand.withValues(alpha: 0.18), blurRadius: size / 5, offset: Offset(0, size / 16))],
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: hasPhoto
          ? CachedNetworkImage(
              imageUrl: url!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => _initials(brand),
            )
          : _initials(brand),
    );
  }

  Widget _initials(Color brand) => Text(
        initialsOf(name),
        style: AppFonts.display(fontSize: size * 0.36, fontWeight: FontWeight.w800, color: brand),
      );
}
