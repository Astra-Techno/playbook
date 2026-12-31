// The colour and icon of each category (sector), the same as the customer app's Home
// sections, so the business picks from the look its customers will see.
import 'package:flutter/material.dart';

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

IconData sectionIcon(String key) => switch (key) {
  'sports' => Icons.sports_tennis_rounded,
  'venues' => Icons.celebration_outlined,
  'events' => Icons.room_service_outlined,
  'vehicles' => Icons.two_wheeler_rounded,
  'home' => Icons.home_repair_service_outlined,
  'beauty' => Icons.face_retouching_natural_outlined,
  'health' => Icons.local_hospital_outlined,
  'learning' => Icons.school_outlined,
  'repairs' => Icons.handyman_outlined,
  'pets' => Icons.pets_rounded,
  'everyday' => Icons.shopping_basket_outlined,
  _ => Icons.storefront_outlined,
};

/// A kind's icon from the server's icon name; its category's icon for an unknown one.
IconData kindIcon(Object? name, String section) => switch ('$name') {
  'music' => Icons.music_note_outlined,
  'sparkles' => Icons.auto_awesome_outlined,
  'scissors' => Icons.content_cut,
  'flame' => Icons.local_fire_department_outlined,
  'wrench' => Icons.build_outlined,
  'truck' => Icons.local_shipping_outlined,
  'swords' => Icons.sports_martial_arts,
  'sofa' => Icons.weekend_outlined,
  'snowflake' => Icons.ac_unit,
  'flower' => Icons.local_florist_outlined,
  'droplets' => Icons.water_drop_outlined,
  'car' => Icons.directions_car_outlined,
  'camera' => Icons.photo_camera_outlined,
  'calculator' => Icons.calculate_outlined,
  'cake' => Icons.cake_outlined,
  'bug' => Icons.bug_report_outlined,
  'zap' => Icons.bolt_outlined,
  'washing-machine' => Icons.local_laundry_service_outlined,
  'utensils' => Icons.restaurant_outlined,
  'umbrella' => Icons.beach_access_outlined,
  'tv' => Icons.tv_outlined,
  'trophy' => Icons.emoji_events_outlined,
  'trees' => Icons.park_outlined,
  'tent' => Icons.festival_outlined,
  'sun' => Icons.wb_sunny_outlined,
  'stethoscope' => Icons.medical_services_outlined,
  'star' => Icons.star_outline,
  'speaker' => Icons.speaker_outlined,
  'smile' => Icons.sentiment_satisfied_alt_outlined,
  'smartphone' => Icons.smartphone_outlined,
  'shirt' => Icons.checkroom_outlined,
  'refrigerator' => Icons.kitchen_outlined,
  'printer' => Icons.print_outlined,
  'paw-print' => Icons.pets_rounded,
  'palette' => Icons.palette_outlined,
  'paintbrush' => Icons.format_paint_outlined,
  'monitor' => Icons.desktop_windows_outlined,
  'mic' => Icons.mic_none_outlined,
  'leaf' => Icons.eco_outlined,
  'laptop' => Icons.laptop_outlined,
  'languages' => Icons.translate,
  'landmark' => Icons.account_balance_outlined,
  'key' => Icons.key_outlined,
  'hand' => Icons.pan_tool_outlined,
  'hammer' => Icons.handyman_outlined,
  'guitar' => Icons.music_note_outlined,
  'graduation-cap' => Icons.school_outlined,
  'gift' => Icons.card_giftcard_outlined,
  'gauge' => Icons.speed_outlined,
  'flower-2' => Icons.local_florist_outlined,
  'flask' => Icons.science_outlined,
  'file-text' => Icons.description_outlined,
  'eye' => Icons.visibility_outlined,
  'dumbbell' => Icons.fitness_center,
  'droplet' => Icons.water_drop_outlined,
  'drill' => Icons.construction_outlined,
  'dog' => Icons.pets_rounded,
  'crown' => Icons.workspace_premium_outlined,
  'container' => Icons.inventory_2_outlined,
  'clipboard-list' => Icons.assignment_outlined,
  'circle-dot' => Icons.radio_button_checked,
  'circle' => Icons.circle_outlined,
  'cctv' => Icons.videocam_outlined,
  'building-2' => Icons.apartment_outlined,
  'building' => Icons.business_outlined,
  'brick-wall' => Icons.foundation_outlined,
  'book' => Icons.menu_book_outlined,
  'bike' => Icons.two_wheeler_rounded,
  'battery-charging' => Icons.battery_charging_full,
  'battery' => Icons.battery_full,
  'activity' => Icons.monitor_heart_outlined,
  _ => sectionIcon(section),
};

/// A dropdown row: the category's coloured icon square, then the words.
class SectionOption extends StatelessWidget {
  final String section;
  final String label;
  final IconData? icon;
  const SectionOption({super.key, required this.section, required this.label, this.icon});

  @override
  Widget build(BuildContext context) {
    final tint = sectionTint(section);
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: tint.bg, borderRadius: BorderRadius.circular(9)),
          child: Icon(icon ?? sectionIcon(section), size: 18, color: tint.fg),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
      ],
    );
  }
}
