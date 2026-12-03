import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'core/push.dart';
import 'core/router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  await Api().init();

  final authProvider = AuthProvider();
  // Resolve persisted identity before the router evaluates role-protected
  // routes, avoiding a guest-route flash on cold start.
  await authProvider.init();
  Api().onUnauthorized = () async {
    if (authProvider.isLoggedIn) await authProvider.logout();
  };

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authProvider),
        ChangeNotifierProvider(create: (_) => VenueProvider()),
        ChangeNotifierProvider(create: (_) => ToastProvider()),
        ChangeNotifierProvider(create: (_) => NotificationsProvider()),
      ],
      child: KoCourtApp(authProvider: authProvider),
    ),
  );
}

class KoCourtApp extends StatefulWidget {
  final AuthProvider authProvider;
  const KoCourtApp({super.key, required this.authProvider});

  @override
  State<KoCourtApp> createState() => _KoCourtAppState();
}

class _KoCourtAppState extends State<KoCourtApp> {
  late final _router = createRouter(widget.authProvider);

  @override
  void initState() {
    super.initState();
    PlayerPush.start(_router, widget.authProvider);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'KoCourt',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.player,
      routerConfig: _router,
      builder: (context, child) {
        return ToastOverlay(child: child ?? const SizedBox.shrink());
      },
    );
  }
}
