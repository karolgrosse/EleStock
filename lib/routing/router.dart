import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../ui/auth/login_screen.dart';
import '../ui/auth/session_view_model.dart';
import '../ui/core/widgets/empty_state.dart';
import '../ui/history/history_screen.dart';
import '../ui/inventory/inventory_screen.dart';
import '../ui/item_details/item_details_screen.dart';
import '../ui/item_form/item_form_screen.dart';
import '../ui/profile/profile_screen.dart';
import '../ui/scanner/scanner_screen.dart';
import '../ui/shell/app_shell.dart';
import '../ui/shopping_list/shopping_list_screen.dart';
import 'routes.dart';

/// The app's navigation: the five tabs of the shell, the item screens on top
/// of them, and the login screen.
///
/// [session] decides who may see what: whenever it changes (sign-in,
/// sign-out, expired session) the router runs [authRedirect] again.
GoRouter createRouter({
  required SessionViewModel session,
  String initialLocation = Routes.inventory,
}) {
  // Item details and the item form cover the whole window, tabs included,
  // so they can be opened from any tab and from a link.
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    refreshListenable: session,
    redirect: (context, state) =>
        authRedirect(signedIn: session.isSignedIn, location: state.uri),
    errorBuilder: (context, state) => const _NotFoundScreen(),
    routes: [
      GoRoute(path: '/', redirect: (_, _) => Routes.inventory),
      GoRoute(path: Routes.login, builder: (_, _) => const LoginScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.inventory,
                builder: (_, _) => const InventoryScreen(),
                routes: [
                  // Before ':id', or "new" would be read as an item id.
                  GoRoute(
                    path: 'new',
                    parentNavigatorKey: rootKey,
                    builder: (_, _) => const ItemFormScreen(),
                  ),
                  GoRoute(
                    path: ':id',
                    parentNavigatorKey: rootKey,
                    builder: (_, state) =>
                        ItemDetailsScreen(itemId: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        parentNavigatorKey: rootKey,
                        builder: (_, state) =>
                            ItemFormScreen(itemId: state.pathParameters['id']),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.scan,
                builder: (_, _) => const ScannerScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.history,
                builder: (_, _) => const HistoryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.shopping,
                builder: (_, _) => const ShoppingListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.profile,
                builder: (_, _) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// Where to send someone who asked for [location].
///
/// Signed-out members go to the login screen, which remembers the page they
/// wanted (`/login?from=/items/tps`) and sends them there after login.
/// Returns `null` to let them through.
String? authRedirect({required bool signedIn, required Uri location}) {
  final atLogin = location.path == Routes.login;
  if (!signedIn) {
    if (atLogin) return null;
    final wanted = location.toString();
    if (wanted == Routes.inventory || wanted == '/') return Routes.login;
    return Uri(
      path: Routes.login,
      queryParameters: {'from': wanted},
    ).toString();
  }
  if (!atLogin) return null;
  final from = location.queryParameters['from'];
  // Only paths inside the app, never another site.
  final safe =
      from != null &&
      from.startsWith('/') &&
      !from.startsWith('//') &&
      !from.startsWith(Routes.login);
  return safe ? from : Routes.inventory;
}

class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Not found')),
      body: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const EmptyState(
            icon: Icons.link_off,
            message: 'This page does not exist.',
          ),
          FilledButton(
            onPressed: () => context.go(Routes.inventory),
            child: const Text('Go to inventory'),
          ),
        ],
      ),
    );
  }
}
