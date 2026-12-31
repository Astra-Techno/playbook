import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'core/new_orders.dart';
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
  await authProvider.init();
  Api().onUnauthorized = () async {
    if (authProvider.isLoggedIn) await authProvider.logout(revoke: false);
  };

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authProvider),
        ChangeNotifierProvider(create: (_) => VenueProvider()),
        ChangeNotifierProvider(create: (_) => ToastProvider()),
        ChangeNotifierProvider(create: (_) => NotificationsProvider()),
      ],
      child: KoCourtOwnerApp(authProvider: authProvider),
    ),
  );
}

class KoCourtOwnerApp extends StatefulWidget {
  final AuthProvider authProvider;
  const KoCourtOwnerApp({super.key, required this.authProvider});

  @override
  State<KoCourtOwnerApp> createState() => _KoCourtOwnerAppState();
}

class _KoCourtOwnerAppState extends State<KoCourtOwnerApp> {
  late final _router = createOwnerRouter(widget.authProvider);
  late final _orders = NewOrders(
    auth: widget.authProvider,
    openRoute: (route) => _router.push(route),
    bell: context.read<NotificationsProvider>(),
  );

  @override
  void initState() {
    super.initState();
    OwnerPush.start(_router, widget.authProvider, toast: context.read<ToastProvider>(), bell: context.read<NotificationsProvider>(), orders: _orders);
    _orders.start();
  }

  @override
  void dispose() {
    _orders.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'KoCourt Partner',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.owner,
      routerConfig: _router,
      builder: (context, child) {
        return ToastOverlay(child: NewOrderBanner(orders: _orders, child: child ?? const SizedBox.shrink()));
      },
    );
  }
}
