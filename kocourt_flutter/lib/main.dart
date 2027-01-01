import 'package:flutter/material.dart';
import 'screens/opening.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'core/lang.dart';
import 'core/push.dart';
import 'core/router.dart';
import 'screens/onboarding/onboarding_screen.dart' show onboardingSeenKey;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  await Api().init();
  await loadPlayerLanguage();
  // The shared review-before-paying sheet speaks the chosen language.
  PaymentService.translate = tr;
  PaymentService.inTamil = () => inTamil;

  final authProvider = AuthProvider();
  // Resolve persisted identity before the router evaluates role-protected
  // routes, avoiding a guest-route flash on cold start.
  await authProvider.init();
  Api().onUnauthorized = () async {
    if (authProvider.isLoggedIn) await authProvider.logout(revoke: false);
  };

  final showOnboarding = !((await SharedPreferences.getInstance()).getBool(onboardingSeenKey) ?? false);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authProvider),
        ChangeNotifierProvider(create: (_) => VenueProvider()),
        ChangeNotifierProvider(create: (_) => ToastProvider()),
        ChangeNotifierProvider(create: (_) => NotificationsProvider()),
      ],
      child: KoCourtApp(authProvider: authProvider, showOnboarding: showOnboarding),
    ),
  );
}

class KoCourtApp extends StatefulWidget {
  final AuthProvider authProvider;
  final bool showOnboarding;
  const KoCourtApp({super.key, required this.authProvider, this.showOnboarding = false});

  @override
  State<KoCourtApp> createState() => _KoCourtAppState();
}

class _KoCourtAppState extends State<KoCourtApp> {
  late final _router = createRouter(widget.authProvider, showOnboarding: widget.showOnboarding);

  @override
  void initState() {
    super.initState();
    PlayerPush.start(_router, widget.authProvider, toast: context.read<ToastProvider>(), bell: context.read<NotificationsProvider>());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'KoCourt',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.player,
      routerConfig: _router,
      builder: (context, child) {
        return Opening(child: ToastOverlay(child: child ?? const SizedBox.shrink()));
      },
    );
  }
}
