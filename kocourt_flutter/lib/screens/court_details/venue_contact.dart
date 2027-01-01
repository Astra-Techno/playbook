import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/lang.dart';

/// tel: link for a venue's 10-digit phone, or null when there is none.
Uri? venueCallUri(Object? phone) {
  final digits = '${phone ?? ''}'.replaceAll(RegExp(r'\D'), '');
  return digits.length == 10 ? Uri.parse('tel:+91$digits') : null;
}

/// WhatsApp chat with the venue, with a ready first line.
Uri? venueWhatsAppUri(Object? phone, String venueName) {
  final digits = '${phone ?? ''}'.replaceAll(RegExp(r'\D'), '');
  if (digits.length != 10) return null;
  final text = Uri.encodeComponent(trf('Hi, I found {0} on Reservd.', [venueName]));
  return Uri.parse('https://wa.me/91$digits?text=$text');
}

/// Maps directions to the venue's pin, or a search for its address when it has no pin.
Uri? venueDirectionsUri(Object? lat, Object? lng, String address) {
  final la = double.tryParse('${lat ?? ''}');
  final ln = double.tryParse('${lng ?? ''}');
  if (la != null && ln != null && (la != 0 || ln != 0)) {
    return Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$la,$ln');
  }
  if (address.trim().isEmpty) return null;
  return Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address.trim())}');
}

/// Landmark line plus Call / WhatsApp / Directions. Buttons the venue has no data for are left out.
class VenueContact extends StatelessWidget {
  const VenueContact({super.key, required this.court});
  final Map<String, dynamic> court;

  @override
  Widget build(BuildContext context) {
    final name = '${court['name'] ?? ''}';
    final landmark = '${court['landmark'] ?? ''}'.trim();
    final call = venueCallUri(court['contact_phone']);
    final chat = venueWhatsAppUri(court['contact_phone'], name);
    final route = venueDirectionsUri(court['lat'], court['lng'], '${court['location'] ?? ''}');
    final buttons = [
      if (call != null) (Icons.call_rounded, tr('Call'), call, AppColors.secondary),
      if (chat != null) (Icons.chat_rounded, 'WhatsApp', chat, const Color(0xFF047857)),
      if (route != null) (Icons.directions_rounded, tr('Directions'), route, const Color(0xFF1D4ED8)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (landmark.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(12)),
            child: Text(landmark, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF5C2E05))),
          ),
        ],
        if (buttons.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(children: [
            for (final (icon, label, uri, color) in buttons)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(uri, mode: LaunchMode.externalApplication),
                    icon: Icon(icon, size: 18, color: color),
                    // One line each: three buttons share a phone's width, so a long word shrinks a little instead of breaking.
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, maxLines: 1, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      side: BorderSide(color: color.withValues(alpha: 0.35)),
                    ),
                  ),
                ),
              ),
          ]),
        ],
      ],
    );
  }
}
