import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/lang.dart';

import '../ghost_places.dart';

/// A place near the player that isn't on KoCourt yet. It reads as "not bookable"
/// (no price, no rating, grey label) but stays useful: call them, get
/// directions, or ask them to join so it can be booked here next time.
class GhostRow extends StatelessWidget {
  const GhostRow({super.key, required this.place});

  final Map<String, dynamic> place;

  @override
  Widget build(BuildContext context) {
    final venues = context.watch<VenueProvider>();
    final name = tidyPlaceName(place['name']);
    final distance = distanceLabel(placeDistanceKm(place, venues.userLat, venues.userLng));
    final image = placeImageUrl(place, Api.baseUrl);
    final call = placeCallUri(place['phone']);
    final directions = _directions();
    final mine = place['user_requested'] == true;
    final asked = askedCount(place);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.playerBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: image == null
                      ? _placeholder()
                      : ColorFiltered(
                          // Slightly washed out, so it never passes for a bookable venue.
                          colorFilter: const ColorFilter.matrix(_softGrey),
                          child: CachedNetworkImage(
                            imageUrl: image,
                            fit: BoxFit.cover,
                            placeholder: (_, _) => _placeholder(),
                            errorWidget: (_, _, _) => _placeholder(),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppFonts.display(fontSize: 16, height: 1.2)),
                    const SizedBox(height: 4),
                    Text(
                      [if (place['kind_label'] != null) '${place['kind_label']}', if (distance.isNotEmpty) distance, tr('Not bookable here yet')].join(' · '),
                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                    ),
                    if (asked > 0 || mine) ...[
                      const SizedBox(height: 2),
                      Row(children: [
                        Icon(mine ? Icons.check_circle_rounded : Icons.people_alt_outlined, size: 14, color: mine ? AppColors.secondary : AppColors.textSecondary),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            askedLabel(place),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: mine ? AppColors.secondary : AppColors.textSecondary),
                          ),
                        ),
                      ]),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (call != null) ...[
                Expanded(flex: 3, child: _ActionButton(icon: Icons.call_outlined, label: tr('Call'), onTap: () => _open(context, call))),
                const SizedBox(width: 8),
              ],
              if (directions != null) ...[
                Expanded(flex: 3, child: _ActionButton(icon: Icons.directions_outlined, label: tr('Map'), onTap: () => _open(context, directions))),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 4,
                child: _ActionButton(
                  icon: Icons.campaign_outlined,
                  label: mine ? tr('Ask again') : tr('Ask to join'),
                  filled: !mine,
                  onTap: () => askToJoin(context, place),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Uri? _directions() {
    final lat = double.tryParse('${place['lat'] ?? ''}');
    final lng = double.tryParse('${place['lng'] ?? ''}');
    if (lat != null && lng != null) return Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng');
    final address = '${place['address'] ?? ''}'.trim();
    return address.isEmpty ? null : Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address)}');
  }

  static Future<void> _open(BuildContext context, Uri uri) async {
    final toast = context.read<ToastProvider>();
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) toast.error("Couldn't open that on this phone");
  }

  Widget _placeholder() => Container(
        color: AppColors.surfaceDim,
        alignment: Alignment.center,
        child: SportIcon(place['type'], size: 26, tint: AppColors.surfaceDim, fallback: Icons.place_outlined),
      );
}

/// Counts the player's interest (once), then opens WhatsApp with an invite the
/// player can send to the venue. Guests are asked to sign in first.
Future<void> askToJoin(BuildContext context, Map<String, dynamic> place) async {
  final auth = context.read<AuthProvider>();
  final venues = context.read<VenueProvider>();
  final toast = context.read<ToastProvider>();
  final name = tidyPlaceName(place['name']);
  if (!auth.isLoggedIn) {
    context.push('/login?return=1&reason=${Uri.encodeComponent('Sign in to ask $name to join KoCourt.')}');
    return;
  }
  if (place['user_requested'] != true) await venues.sendInterest(place, auth.userId!);
  final opened = await launchUrl(inviteUri(place['phone'], name, business: place['kind_label'] != null), mode: LaunchMode.externalApplication);
  if (!opened) toast.success("Noted. We'll let you know when $name joins.");
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.onTap, this.filled = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    final child = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ]),
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const padding = EdgeInsets.symmetric(horizontal: 8);
    return SizedBox(
      height: 40,
      child: filled
          ? FilledButton(onPressed: onTap, style: FilledButton.styleFrom(backgroundColor: brand, shape: shape, padding: padding), child: child)
          : OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.playerInk, side: const BorderSide(color: AppColors.playerBorder), shape: shape, padding: padding),
              child: child,
            ),
    );
  }
}

/// 60% saturation.
const List<double> _softGrey = [
  0.6855, 0.2861, 0.0284, 0, 0,
  0.0855, 0.8861, 0.0284, 0, 0,
  0.0855, 0.2861, 0.6284, 0, 0,
  0, 0, 0, 1, 0,
];
