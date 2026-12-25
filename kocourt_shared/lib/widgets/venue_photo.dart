import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/fonts.dart';
import '../core/player_copy.dart';
import 'sport_icon.dart';
import 'sport_tags.dart';

/// The venue's own photo. Without one, a plain tile in the sport's colour says
/// "Photo coming" instead of showing a picture of some other place.
class VenuePhoto extends StatelessWidget {
  const VenuePhoto({super.key, required this.url, this.type, this.iconSize = 56, this.label});

  final Object? url;
  final Object? type;
  final double iconSize;

  /// Replaces "Photo coming" (the owner app passes its own words); empty shows the icon alone.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final src = '${url ?? ''}'.trim();
    if (src.isEmpty) return _tile();
    return CachedNetworkImage(
      imageUrl: src,
      fit: BoxFit.cover,
      placeholder: (_, _) => ColoredBox(color: sportTint(type).bg),
      errorWidget: (_, _, _) => _tile(),
    );
  }

  Widget _tile() {
    final tint = sportTint(type);
    final text = label ?? tr('Photo coming');
    return ColoredBox(
      color: tint.bg,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SportIcon(type, size: iconSize, tint: Colors.white, fallback: Icons.stadium_outlined),
              if (text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(text, 
                    // No underline while the photo flies between pages, outside any Material.
                    style: AppFonts.body(fontSize: 12, fontWeight: FontWeight.w700, color: tint.fg).copyWith(decoration: TextDecoration.none),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
