import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

class FaqScreen extends StatelessWidget {
  const FaqScreen({super.key});

  static List<Map<String, String>> get _faqs => [
    {'q': tr('How do I book a court?'), 'a': tr('Browse venues on the home screen, select a court, pick your date and time slot, then confirm your booking.')},
    {'q': tr('Can I cancel a booking?'), 'a': tr('Yes, go to My Bookings, tap the booking you want to cancel, and hit Cancel. How much comes back depends on the venue\'s cancellation terms, which you see before you pay and again before you confirm the cancellation. If the venue cancels, you get a full refund.')},
    {'q': tr('How do memberships work?'), 'a': tr('Venues can sell membership plans from their page. Some venues keep peak hours for members; the venue page tells you which hours, and your plan says whether it covers morning, evening or all day. Members also get a door pass under Profile → Memberships.')},
    {'q': tr('How do I list my venue?'), 'a': tr('Switch to owner mode from your profile, then tap "Add Venue" to list your sports facility on KoCourt.')},
    {'q': tr('What payment methods are accepted?'), 'a': tr('We support UPI, credit/debit cards, and net banking through our payment partner.')},
    {'q': tr('How do I contact support?'), 'a': tr('Reach us at support@kocourt.com or through the in-app feedback option in your profile.')},
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(tr('FAQ'), style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: _faqs.length,
        itemBuilder: (_, i) {
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: AppColors.playerSurface, borderRadius: BorderRadius.circular(12)),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
              title: Text(_faqs[i]['q']!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              children: [Text(_faqs[i]['a']!, style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.5))],
            ),
          );
        },
      ),
    );
  }
}
