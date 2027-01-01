import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../reviews/reviews_screen.dart';
import '../subscriptions/subscriptions_screen.dart';
import '../static/faq_screen.dart';
import '../static/terms_screen.dart';
import '../static/privacy_screen.dart';
import '../payments/payment_history_screen.dart';
import 'profile_logic.dart';
import '../../core/lang.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // The card's numbers (GET /players/stats); the card shows without them.
  Map<String, dynamic>? _stats;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    if (!context.read<AuthProvider>().isLoggedIn) return;
    try {
      final res = await Api().get('/players/stats');
      if (mounted && res.data is Map) setState(() => _stats = Map<String, dynamic>.from(res.data as Map));
    } catch (_) {
      // Older server or offline: the card keeps name and phone only.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AuthProvider>(
      builder: (context, auth, _) {
        if (!auth.isLoggedIn) {
          return Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: AppColors.playerSurface,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(AppIcons.user, size: 36, color: AppColors.textDisabled),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      tr('Login to view your profile'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.playerInk,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('Track bookings, manage venues & more'),
                      style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: () => context.push('/login'),
                        child: Text(tr('Login / Sign Up')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppColors.playerSurface,
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                await auth.refreshUser();
              },
              color: AppColors.playerPrimary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                child: Column(
                  children: [
                    const SizedBox(height: 16),

                    // Profile card
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: ProfileHeader(
                        name: auth.userName,
                        phone: auth.userPhone.isEmpty ? '' : '+91 ${auth.userPhone}',
                        initial: auth.userName.isNotEmpty ? auth.userName[0].toUpperCase() : '?',
                        avatarUrl: auth.avatarUrl,
                        role: tr('Reservd member'),
                        stats: profileCardStats(_stats),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Bookings, Explore and the notification bell already have their own places,
                    // so Profile only lists what lives here.
                    _SectionLabel(tr('Language')),
                    const _LanguageChoice(),
                    _SectionLabel(tr('Your account')),
                    _MenuSection(
                      children: [
                        _MenuItem(icon: AppIcons.user, label: tr('Edit profile'), onTap: () => ProfileEditSheet.show(context)),
                        _MenuItem(icon: Icons.forum_outlined, label: tr('My enquiries'), onTap: () => context.push('/enquiries')),
                        _MenuItem(icon: Icons.card_giftcard_rounded, label: tr('Rewards and offers'), onTap: () => context.push('/rewards')),
                        _MenuItem(icon: Icons.favorite_border_rounded, label: tr('Saved'), onTap: () => context.push('/saved')),
                        _MenuItem(icon: Icons.notifications_none_rounded, label: tr('Reminders'), onTap: () => context.push('/reminders')),
                        _MenuItem(icon: AppIcons.rss, label: tr('Community feed'), onTap: () => context.push('/feed')),
                        _MenuItem(
                          icon: AppIcons.award,
                          label: tr('Memberships'),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SubscriptionsScreen())),
                        ),
                        _MenuItem(
                          icon: AppIcons.wallet,
                          label: tr('Payments and refunds'),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PaymentHistoryScreen())),
                        ),
                        _MenuItem(
                          icon: AppIcons.star,
                          label: tr('Your reviews'),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReviewsScreen())),
                        ),
                        _MenuItem(
                          icon: AppIcons.messageCircle,
                          label: tr('Messages'),
                          onTap: () => context.push('/chats'),
                        ),
                      ],
                    ),
                    _SectionLabel(tr('Help')),
                    _MenuSection(
                      children: [
                        _MenuItem(
                          icon: AppIcons.helpCircle,
                          label: tr('Help and FAQ'),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FaqScreen())),
                        ),
                        _MenuItem(icon: Icons.support_agent_rounded, label: tr('Help'), onTap: () => context.push('/help')),
                        _MenuItem(icon: AppIcons.phone, label: tr('Contact support'), onTap: () => context.push('/contact')),
                        _MenuItem(icon: AppIcons.fileText, label: tr('Terms and policies'), onTap: () => _showPolicies(context)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _MenuSection(
                      children: [
                        _MenuItem(
                          icon: AppIcons.logOut,
                          label: tr('Log out'),
                          color: AppColors.error,
                          showChevron: false,
                          onTap: () async {
                            final ok = await AppConfirmDialog.show(
                              context,
                              title: tr('Log out?'),
                              body: tr('You can sign in again with your mobile number.'),
                              cancelLabel: tr('Stay'),
                              confirmLabel: tr('Log out'),
                              destructive: true,
                              icon: AppIcons.logOut,
                            );
                            if (ok == true) await auth.logout();
                          },
                        ),
                        _MenuItem(
                          icon: Icons.delete_forever_rounded,
                          label: tr('Delete account'),
                          color: AppColors.error,
                          showChevron: false,
                          onTap: () => _deleteAccount(context, auth),
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),
                    Text(
                      'v1.0.0',
                      style: TextStyle(fontSize: 12, color: AppColors.textDisabled),
                    ),
                    const SizedBox(height: 100),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Terms, privacy and refunds in one place instead of three rows.
/// Play Store rule: customers can delete their account in the app.
Future<void> _deleteAccount(BuildContext context, AuthProvider auth) async {
  final ok = await AppConfirmDialog.show(
    context,
    title: tr('Delete your account?'),
    body: 'Your name, number, photo and profile are removed and you are signed out. '
        'Past bookings and payments stay with the venues for their records. This cannot be undone.\n\n'
        'Cancel any upcoming bookings first: an account with bookings still to come cannot be deleted.',
    cancelLabel: tr('Keep'),
    confirmLabel: tr('Delete'),
    destructive: true,
    icon: Icons.delete_forever_rounded,
  );
  if (ok != true || !context.mounted) return;
  try {
    final res = await Api().delete('/auth/account');
    if (context.mounted) context.toastSuccess('${res.data['message'] ?? 'Your account has been deleted.'}');
    await auth.logout(revoke: false);
  } catch (error) {
    if (context.mounted) context.toastError(Api.failureMessage(error, fallback: tr('Could not delete the account.')));
  }
}

void _showPolicies(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(AppIcons.fileText),
            title: Text(tr('Terms and conditions')),
            onTap: () {
              Navigator.pop(sheet);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const TermsScreen()));
            },
          ),
          ListTile(
            leading: const Icon(AppIcons.shield),
            title: Text(tr('Privacy policy')),
            onTap: () {
              Navigator.pop(sheet);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const PrivacyScreen()));
            },
          ),
          ListTile(
            leading: const Icon(AppIcons.wallet),
            title: Text(tr('Refunds and cancellations')),
            onTap: () {
              Navigator.pop(sheet);
              context.push('/refund-policy');
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// English or Tamil. Each name is written in its own script, so either reader finds theirs.
class _LanguageChoice extends StatelessWidget {
  const _LanguageChoice();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: playerLanguage,
      builder: (context, language, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            for (final (code, name) in [('en', 'English'), ('ta', 'தமிழ்')]) ...[
              Expanded(
                child: Semantics(
                  button: true,
                  selected: language == code,
                  child: OutlinedButton(
                    key: ValueKey('language_$code'),
                    onPressed: language == code ? null : () => choosePlayerLanguage(code),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: language == code ? AppColors.playerPrimary.withValues(alpha: 0.08) : Colors.white,
                      disabledForegroundColor: AppColors.playerPrimary,
                      foregroundColor: AppColors.playerInk,
                      side: BorderSide(color: language == code ? AppColors.playerPrimary : AppColors.playerBorder, width: language == code ? 1.5 : 1),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
                    ),
                    child: Text(name, style: TextStyle(fontSize: 15, fontWeight: language == code ? FontWeight.w800 : FontWeight.w600)),
                  ),
                ),
              ),
              if (code == 'en') const SizedBox(width: 12),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Align(alignment: Alignment.centerLeft, child: Text(text, style: AppFonts.display(fontSize: 15, color: AppColors.textSecondary))),
      );
}

class _MenuSection extends StatelessWidget {
  final List<Widget> children;
  const _MenuSection({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.playerBorder),
      ),
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1)
              Padding(
                padding: const EdgeInsets.only(left: 52),
                child: Divider(height: 1, color: AppColors.borderLight),
              ),
          ],
        ],
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final bool showChevron;

  const _MenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            MenuIcon(icon, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: color ?? AppColors.playerInk,
                ),
              ),
            ),
            if (showChevron)
              Icon(AppIcons.chevronRight, size: 16, color: AppColors.textDisabled),
          ],
        ),
      ),
    );
  }
}
