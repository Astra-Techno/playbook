import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(tr('Terms of Service'), style: TextStyle(fontWeight: FontWeight.w800))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Text(
          '''Terms of Service

Last updated: 16 October 2026

1. Acceptance of Terms
By using KoCourt, you agree to these Terms of Service. If you do not agree, please do not use our platform.

2. Service Description
KoCourt is a sports venue booking platform that connects players with court owners. We facilitate bookings but do not own or operate venues.

3. User Accounts
You must provide a valid phone number to create an account. You are responsible for maintaining the security of your account.

4. Bookings & Cancellations
Bookings are confirmed instantly upon payment. Refunds for cancellations follow the venue's cancellation terms shown at checkout: the earlier you cancel, the more is refunded, and late cancellations may be non-refundable. Venue or technical cancellations receive a full refund; approved refunds may take 5–7 business days to reflect.

5. Venue Owners
Venue owners are responsible for accuracy of their listings, availability of courts, and quality of facilities.

6. Payments
All payments are processed securely through our payment partners. KoCourt charges a platform fee on each transaction.

7. User Conduct
Users must not misuse the platform, make fraudulent bookings, or engage in harmful behavior.

8. Limitation of Liability
KoCourt is not liable for injuries, disputes between users and venue owners, or venue quality issues.

9. Changes
We may update these terms at any time. Continued use constitutes acceptance.

10. Contact
For questions, call +91 99944 39081 or email support@kocourt.com.''',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary, height: 1.6),
        ),
      ),
    );
  }
}
