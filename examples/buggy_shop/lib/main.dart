import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kestrel_probe/kestrel_probe.dart';

import 'screens/catalog_screen.dart';
import 'screens/checkout_screen.dart';
import 'screens/confirmation_screen.dart';
import 'screens/product_screen.dart';
import 'state/shop_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  KestrelProbe.install();
  runApp(BuggyShopApp());
}

/// Root widget for the `buggy_shop` Kestrel demo application.
class BuggyShopApp extends StatelessWidget {
  /// Creates a [BuggyShopApp].
  BuggyShopApp({ShopState? shopState, super.key})
    : _shopState = shopState ?? ShopState();

  final ShopState _shopState;

  late final GoRouter _router = GoRouter(
    observers: <NavigatorObserver>[KestrelProbe.navigatorObserver],
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (BuildContext context, GoRouterState state) =>
            CatalogScreen(shopState: _shopState),
      ),
      GoRoute(
        path: '/product/:id',
        builder: (BuildContext context, GoRouterState state) => ProductScreen(
          productId: state.pathParameters['id']!,
          shopState: _shopState,
        ),
      ),
      GoRoute(
        path: '/checkout',
        builder: (BuildContext context, GoRouterState state) =>
            CheckoutScreen(shopState: _shopState),
      ),
      GoRoute(
        path: '/confirmation',
        builder: (BuildContext context, GoRouterState state) =>
            ConfirmationScreen(shopState: _shopState),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Buggy Shop',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        useMaterial3: true,
      ),
      routerConfig: _router,
    );
  }
}
