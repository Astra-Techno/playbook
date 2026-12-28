import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

/// Every photo of a place, cover first, as links the app can load, without repeats.
List<String> placePhotos(Map place) {
  final out = <String>[];
  for (final p in [place['image_url'], ...(place['photos'] is List ? place['photos'] as List : const [])]) {
    final link = photoLink(p is Map ? p['url'] : p);
    if (link.isNotEmpty && !out.contains(link)) out.add(link);
  }
  return out;
}

/// The photos at the top of a place's page: swipe through them, with dots when there are several.
class PlacePhotos extends StatefulWidget {
  const PlacePhotos({super.key, required this.photos, this.counterOnTop = false});
  final List<String> photos;

  /// Under the back button instead of the bottom corner, where the name is written on the photo.
  final bool counterOnTop;

  @override
  State<PlacePhotos> createState() => _PlacePhotosState();
}

class _PlacePhotosState extends State<PlacePhotos> {
  int _at = 0;

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          itemCount: photos.length,
          onPageChanged: (i) => setState(() => _at = i),
          itemBuilder: (_, i) => AppPhoto(photos[i]),
        ),
        if (photos.length > 1)
          Positioned(
            right: 12,
            top: widget.counterOnTop ? MediaQuery.paddingOf(context).top + 64 : null,
            bottom: widget.counterOnTop ? null : 12,
            child: Semantics(
              label: trf('Photo {0} of {1}', ['${_at + 1}', '${photos.length}']),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)),
                child: Text('${_at + 1} / ${photos.length}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
      ],
    );
  }
}
