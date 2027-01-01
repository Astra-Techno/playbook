import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import '../../core/lang.dart';
import 'ghost_places.dart';
import 'widgets/ghost_card.dart';

/// The page of a place found on Google Maps that isn't on Reservd yet: what we know
/// about it (photo, kind, rating, address, phone, website), how to reach it, and a
/// way to ask it to join so it can be booked here.
class GhostPlaceScreen extends StatelessWidget {
  const GhostPlaceScreen({super.key, required this.place});

  final Map<String, dynamic> place;

  @override
  Widget build(BuildContext context) {
    final venues = context.watch<VenueProvider>();
    final name = tidyPlaceName(place['name']);
    final distance = distanceLabel(placeDistanceKm(place, venues.userLat, venues.userLng));
    final image = placeImageUrl(place, Api.baseUrl);
    final call = placeCallUri(place['phone']);
    final directions = ghostDirections(place);
    final address = '${place['address'] ?? ''}'.trim();
    final phone = indianDigits(place['phone']);
    final website = Uri.tryParse('${place['website'] ?? ''}'.trim());
    final hasSite = website != null && website.hasScheme && website.host.isNotEmpty;
    final rating = double.tryParse('${place['rating'] ?? ''}');
    final mine = place['user_requested'] == true;
    final asked = askedCount(place);
    final kind = '${place['kind_label'] ?? ''}';

    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 200,
              child: image == null
                  ? GhostPlaceholder(place: place, size: 56)
                  : ColorFiltered(
                      colorFilter: const ColorFilter.matrix(ghostSoftGrey),
                      child: CachedNetworkImage(
                        imageUrl: image,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => GhostPlaceholder(place: place, size: 56),
                        errorWidget: (_, _, _) => GhostPlaceholder(place: place, size: 56),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          Text(name, style: AppFonts.display(fontSize: 22, height: 1.2)),
          const SizedBox(height: 6),
          Text(
            [if (kind.isNotEmpty) kind, if (distance.isNotEmpty) distance].join(' · '),
            style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (rating != null && rating > 0) ...[
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.star_rounded, size: 18, color: Color(0xFFF59E0B)),
              const SizedBox(width: 4),
              Text(rating.toStringAsFixed(1), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              Text(tr('on Google'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ]),
          ],
          const SizedBox(height: 16),
          // Plain about what this page is: not bookable, and how that changes.
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F5F7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, size: 20, color: Color(0xFFB7791F)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Not on Reservd yet'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        tr("You can't book here yet. Call them, or ask them to join and we'll tell you when they do."),
                        style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary),
                      ),
                      if (asked > 0 || mine) ...[
                        const SizedBox(height: 6),
                        Text(askedLabel(place), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: mine ? AppColors.secondary : AppColors.textSecondary)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.playerBorder),
            ),
            child: Column(
              children: [
                if (address.isNotEmpty)
                  _InfoRow(icon: Icons.place_outlined, text: address, onTap: directions == null ? null : () => openExternal(context, directions)),
                if (phone != null && call != null)
                  _InfoRow(icon: Icons.call_outlined, text: '+91 ${phone.substring(0, 5)} ${phone.substring(5)}', onTap: () => openExternal(context, call)),
                if (hasSite)
                  _InfoRow(icon: Icons.language, text: website.host.replaceFirst('www.', ''), onTap: () => openExternal(context, website)),
                if (address.isEmpty && phone == null && !hasSite)
                  _InfoRow(icon: Icons.info_outline, text: tr('No address or phone on Google Maps.')),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (call != null) ...[
                Expanded(child: GhostActionButton(icon: Icons.call_outlined, label: tr('Call'), onTap: () => openExternal(context, call))),
                const SizedBox(width: 8),
              ],
              if (directions != null)
                Expanded(child: GhostActionButton(icon: Icons.directions_outlined, label: tr('Directions'), onTap: () => openExternal(context, directions))),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: GhostActionButton(
              icon: Icons.campaign_outlined,
              label: mine ? tr('Ask again') : tr('Ask to join'),
              filled: true,
              onTap: () => askToJoin(context, place),
            ),
          ),
          const SizedBox(height: 14),
          Text(tr('Details from Google Maps.'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text, this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: AppColors.textSecondary),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.35))),
              if (onTap != null) const Icon(Icons.chevron_right, size: 20, color: AppColors.textSecondary),
            ],
          ),
        ),
      );
}
