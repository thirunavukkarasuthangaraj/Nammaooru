import '../features/customer/screens/transport/where_is_bus_screen.dart';
import '../features/customer/screens/transport/transport_driver_screen.dart';
import '../features/customer/screens/transport/transport_owner_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../core/auth/role_guard.dart';
import '../features/auth/screens/splash_screen.dart';
import '../features/auth/screens/language_select_screen.dart';
import '../features/auth/screens/register_phone_screen.dart';
import '../features/auth/screens/otp_verification_screen.dart';
import '../features/auth/screens/forgot_password_screen.dart';
import '../features/customer/dashboard/customer_dashboard.dart';
import '../features/customer/screens/shop_listing_screen.dart';
import '../features/customer/screens/shop_details_screen.dart';
// import '../features/customer/screens/shop_details_clean.dart';
import '../features/customer/screens/profile_screen.dart';
import '../features/customer/screens/address_management_screen.dart';
import '../features/customer/screens/notifications_screen.dart';
import '../features/customer/cart/cart_screen.dart';
import '../features/customer/screens/orders_screen.dart';
import '../features/customer/screens/marketplace_screen.dart';
import '../features/customer/screens/create_post_screen.dart';
import '../features/customer/screens/farmer_products_screen.dart';
import '../features/customer/screens/create_farmer_post_screen.dart';
import '../features/customer/screens/labour_screen.dart';
import '../features/customer/screens/create_labour_screen.dart';
import '../features/customer/screens/travel_screen.dart';
import '../features/customer/screens/create_travel_screen.dart';
// import '../features/customer/screens/parcel_screen.dart';
// import '../features/customer/screens/create_parcel_screen.dart';
import '../features/customer/screens/panchayat_screen.dart';
import '../features/customer/screens/my_posts_screen.dart';
import '../features/customer/screens/womens_corner_screen.dart';
import '../features/customer/screens/create_womens_corner_screen.dart';
import '../features/customer/screens/smart_order_screen.dart';
import '../features/customer/screens/voice_assistant_screen.dart';
// import '../features/delivery_fee_test/delivery_fee_test_screen.dart'; // Temporarily disabled
import 'package:provider/provider.dart';
import '../shared/providers/feature_config_provider.dart';
import '../shared/providers/cart_provider.dart';
import '../dev/food_order_preview.dart';
import '../features/customer/screens/food_order_screen.dart';

/// Closes the keyboard whenever a screen is pushed or popped so a
/// text field's focus never carries over to the next screen
class _KeyboardDismissObserver extends NavigatorObserver {
  void _unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _unfocus();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _unfocus();
}

class AppRouter {
  // Global navigator key for navigation from services
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// Lets screens (e.g. voice assistant) react when another route
  /// covers them — used to silence TTS/mic on navigation
  static final RouteObserver<ModalRoute<void>> routeObserver =
      RouteObserver<ModalRoute<void>>();

  /// Observer for the customer ShellRoute's nested navigator. Screens that
  /// live inside the shell (Home and friends) subscribe here to learn when
  /// something is pushed on top of them - the root [routeObserver] never sees
  /// those pushes, and one observer can't serve two navigators.
  static final RouteObserver<ModalRoute<void>> shellRouteObserver =
      RouteObserver<ModalRoute<void>>();

  /// How many screens currently on show need the customer bottom bar hidden.
  /// A shop's own website has its own cart and login, so our Home / Cart /
  /// Orders / Profile bar underneath it reads as part of that site and sends
  /// people to the wrong cart. A count rather than a flag so two such screens
  /// overlapping during a transition cannot switch the bar back on early.
  static final ValueNotifier<int> bottomNavHiddenBy = ValueNotifier<int>(0);

  /// Path of the Home tab. Back from any other customer screen lands here.
  static const String customerHome = '/customer/dashboard';

  /// The one back-navigation rule for everything inside the customer shell -
  /// used by the shell's own PopScope and by the tab screens' PopScopes and
  /// app-bar back arrows, so the behaviour is the same no matter how a screen
  /// was reached (bottom nav, a menu, a push from another screen, a deep link):
  ///
  ///  1. Something is stacked on top (a screen pushed inside the shell, or a
  ///     dialog on the root navigator) -> pop it, like a normal back.
  ///  2. Nothing to pop and we are not on Home -> switch to the Home tab with
  ///     go(), the same call the bottom nav makes, so the selected tab updates.
  ///  3. Already on Home with nothing to pop -> leave the app. (Home normally
  ///     handles this itself with its double-tap-to-exit PopScope, which the
  ///     router consults before the shell; this is only the fallback.)
  static void handleCustomerBack(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
      return;
    }
    if (router.routerDelegate.currentConfiguration.uri.path != customerHome) {
      router.go(customerHome);
      return;
    }
    SystemNavigator.pop();
  }

  static final GoRouter router = GoRouter(
    navigatorKey: navigatorKey,
    initialLocation: '/',
    redirect: RoleGuard.redirectLogic,
    observers: [_KeyboardDismissObserver(), routeObserver],
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/language-select',
        builder: (context, state) => const LanguageSelectScreen(),
      ),
      GoRoute(
        // Password login is redundant now — OTP login works for every
        // account (old password-based ones included, since it never checks
        // the password), so /login and /register both go to the same
        // phone-entry screen. LoginScreen still exists as a file but is no
        // longer routed to.
        path: '/login',
        builder: (context, state) => const RegisterPhoneScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterPhoneScreen(),
      ),
      GoRoute(
        path: '/otp-verification',
        builder: (context, state) {
          final phoneNumber = state.uri.queryParameters['phoneNumber'] ?? '';
          return OtpVerificationScreen(phoneNumber: phoneNumber);
        },
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      // GoRoute(
      //   path: '/delivery-fee-test',
      //   builder: (context, state) => const DeliveryFeeTestScreen(),
      // ), // Temporarily disabled
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
      ShellRoute(
        observers: [shellRouteObserver],
        builder: (context, state, child) {
          return CustomerShell(child: child);
        },
        routes: [
          GoRoute(
            path: '/customer/dashboard',
            builder: (context, state) => const CustomerDashboard(),
          ),
          // Developer preview of the bulk food ordering screen. Present only
          // when started with --dart-define=FOOD_ORDER_PREVIEW=true.
          if (kFoodOrderPreview)
            GoRoute(
              path: '/customer/dev/food-order',
              builder: (context, state) => FoodOrderScreen(
                shopId: 0,
                shopName: 'Vadamalai Food',
                service: PreviewFoodOrderService(),
              ),
            ),
          GoRoute(
            path: '/customer/transport',
            builder: (context, state) => const WhereIsBusScreen(),
          ),
          GoRoute(
            path: '/customer/transport/driver',
            builder: (context, state) => const TransportDriverScreen(),
          ),
          GoRoute(
            path: '/customer/transport/owner',
            builder: (context, state) => const TransportOwnerScreen(),
          ),
          GoRoute(
            path: '/customer/cart',
            builder: (context, state) => const CartScreen(),
          ),
          GoRoute(
            path: '/customer/shops',
            builder: (context, state) {
              final category = state.uri.queryParameters['category'];
              final categoryTitle = state.uri.queryParameters['categoryTitle'];
              return ShopListingScreen(
                category: category,
                categoryTitle: categoryTitle,
              );
            },
          ),
          GoRoute(
            path: '/customer/shop/:shopId',
            builder: (context, state) {
              final shopIdStr = state.pathParameters['shopId']!;
              final shopId = int.parse(shopIdStr);
              final shop = state.extra as Map<String, dynamic>?;
              return ShopDetailsScreen(
                shopId: shopId,
                shop: shop,
              );
            },
          ),
          GoRoute(
            path: '/customer/categories',
            builder: (context, state) => const ShopListingScreen(
              categoryTitle: 'All Categories',
            ),
          ),
          GoRoute(
            path: '/customer/orders',
            builder: (context, state) => const OrdersScreen(),
          ),
          GoRoute(
            path: '/customer/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
          GoRoute(
            path: '/customer/addresses',
            builder: (context, state) => const AddressManagementScreen(),
          ),
          GoRoute(
            path: '/customer/marketplace',
            builder: (context, state) => const MarketplaceScreen(),
          ),
          GoRoute(
            path: '/customer/marketplace/create',
            builder: (context, state) => const CreatePostScreen(),
          ),
          GoRoute(
            path: '/customer/farmer-products',
            builder: (context, state) => const FarmerProductsScreen(),
          ),
          GoRoute(
            path: '/customer/farmer-products/create',
            builder: (context, state) => const CreateFarmerPostScreen(),
          ),
          GoRoute(
            path: '/customer/labours',
            builder: (context, state) => const LabourScreen(),
          ),
          GoRoute(
            path: '/customer/labours/create',
            builder: (context, state) => const CreateLabourScreen(),
          ),
          GoRoute(
            path: '/customer/travels',
            builder: (context, state) => const TravelScreen(),
          ),
          GoRoute(
            path: '/customer/travels/create',
            builder: (context, state) => const CreateTravelScreen(),
          ),
          GoRoute(
            path: '/customer/womens-corner',
            builder: (context, state) => const WomensCornerScreen(),
          ),
          GoRoute(
            path: '/customer/womens-corner/create',
            builder: (context, state) => const CreateWomensCornerScreen(),
          ),
          GoRoute(
            path: '/customer/smart-order',
            builder: (context, state) {
              final extra = state.extra as Map<String, dynamic>?;
              return SmartOrderScreen(
                shopId: extra?['shopId'] as int?,
                shopName: extra?['shopName'] as String?,
              );
            },
          ),
          GoRoute(
            path: '/customer/voice-assistant',
            builder: (context, state) {
              final extra = state.extra as Map<String, dynamic>?;
              return VoiceAssistantScreen(
                shopId: extra?['shopId'] as int?,
                shopName: extra?['shopName'] as String?,
              );
            },
          ),
          GoRoute(
            path: '/customer/village',
            builder: (context, state) => const PanchayatScreen(),
          ),
          GoRoute(
            path: '/customer/my-posts',
            builder: (context, state) {
              final module = state.uri.queryParameters['module'];
              return MyPostsScreen(initialModule: module);
            },
          ),
        ],
      ),
    ],
  );
}

class CustomerShell extends StatefulWidget {
  final Widget child;

  const CustomerShell({super.key, required this.child});

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  // All possible nav items in order: Home is always shown
  static const List<_NavItem> _allNavItems = [
    _NavItem(key: 'nav_home', label: 'Home', icon: Icons.home, route: '/customer/dashboard', alwaysShow: true),
    _NavItem(key: 'nav_cart', label: 'Cart', icon: Icons.shopping_cart, route: '/customer/cart'),
    _NavItem(key: 'nav_orders', label: 'Orders', icon: Icons.list_alt, route: '/customer/orders'),
    _NavItem(key: 'nav_profile', label: 'Profile', icon: Icons.person, route: '/customer/profile'),
  ];

  @override
  Widget build(BuildContext context) {
    // Deliberately NOT listening to CartProvider here. Rebuilding the whole
    // shell (Scaffold + body slot) on EVERY cart notify constantly re-laid-out
    // the active page's slot, and under heavy add/remove churn the page's own
    // provider subscription was intermittently lost - the cart screen then
    // froze (state changed, no redraw) until re-entered. Only the little cart
    // badge listens now, via the Selector below.
    return Consumer<FeatureConfigProvider>(
      builder: (context, featureConfig, _) {
        final visibleItems = _allNavItems
            .where((item) => item.alwaysShow || featureConfig.isVisible(item.key))
            .toList();

        final path = GoRouterState.of(context).uri.path;
        var selectedIndex = 0;
        for (var i = 0; i < visibleItems.length; i++) {
          final route = visibleItems[i].route;
          if (route == '/customer/dashboard') continue;
          if (path == route || path.startsWith('$route/')) {
            selectedIndex = i;
            break;
          }
        }
        if (selectedIndex >= visibleItems.length) selectedIndex = 0;

        final showBottomNav = visibleItems.length >= 2;

        // System back inside the shell. Tabs are switched with go(), which
        // REPLACES the shell navigator's single page, so there is never a
        // page underneath Cart/Profile/Orders to pop back to: when the tab
        // screen had no PopScope of its own (or Android's predictive back
        // decided Flutter wasn't handling back, see the listener below) the
        // press fell through to the OS and closed the app. This PopScope sits
        // on the ROOT navigator's route for the whole shell, so go_router
        // reaches it after the shell navigator declined to pop, and it is
        // never torn down by a tab switch.
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) AppRouter.handleCustomerBack(context);
          },
          child: Scaffold(
            // targetSdk 36 turns Android's predictive back on by default. The
            // OS then only forwards back presses to Flutter while the framework
            // reports it can handle them, and the shell's nested Navigator
            // re-reports "cannot handle" (its stack is one page deep and that
            // page may have no PopScope) after every tab switch, overriding the
            // PopScope above - the OS then finishes the activity without
            // Flutter ever seeing the press. Inside the shell back is ALWAYS
            // handled here (pop / go Home / Home's own exit), so rewrite that
            // report, exactly as Flutter's Navigator does for its own children.
            body: NotificationListener<NavigationNotification>(
              onNotification: (notification) {
                if (notification.canHandlePop) return false;
                const NavigationNotification(canHandlePop: true).dispatch(context);
                return true;
              },
              child: widget.child,
            ),
            bottomNavigationBar: showBottomNav
              ? ValueListenableBuilder<int>(
                  valueListenable: AppRouter.bottomNavHiddenBy,
                  // The bar normally keeps the page clear of the phone's own
                  // back/home buttons. With it hidden, an empty strip of that
                  // height has to stay, or the bottom of the page (a website's
                  // Check Out button) ends up underneath those buttons.
                  builder: (ctx, hiddenBy, bar) => hiddenBy > 0
                      ? Container(
                          color: Colors.white,
                          height: MediaQuery.of(ctx).padding.bottom,
                        )
                      : bar!,
                  child: BottomNavigationBar(
                  currentIndex: selectedIndex,
                  onTap: (index) {
                    context.go(visibleItems[index].route);
                  },
                  type: BottomNavigationBarType.fixed,
                  selectedItemColor: const Color(0xFF4CAF50),
                  elevation: 0,
                  selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  unselectedItemColor: Colors.black54,
                  items: visibleItems.map((item) {
                    // Only the badge itself listens to the cart - see comment
                    // at the top of build() for why the shell must not.
                    return BottomNavigationBarItem(
                      icon: item.key == 'nav_cart'
                          ? Selector<CartProvider, int>(
                              selector: (_, cart) => cart.productCount,
                              builder: (_, badge, __) => Badge(
                                isLabelVisible: badge > 0,
                                label: Text('$badge'),
                                child: Icon(item.icon),
                              ),
                            )
                          : Icon(item.icon),
                      label: item.label,
                    );
                  }).toList(),
                  ),
                )
              : null,
          ),
        );
      },
    );
  }
}

class _NavItem {
  final String key;
  final String label;
  final IconData icon;
  final String route;
  final bool alwaysShow;

  const _NavItem({
    required this.key,
    required this.label,
    required this.icon,
    required this.route,
    this.alwaysShow = false,
  });
}
