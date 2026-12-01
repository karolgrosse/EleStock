import 'package:elestock/main.dart';
import 'package:elestock/routing/router.dart';
import 'package:elestock/routing/routes.dart';
import 'package:elestock/ui/auth/login_screen.dart';
import 'package:elestock/ui/history/history_screen.dart';
import 'package:elestock/ui/inventory/inventory_screen.dart';
import 'package:elestock/ui/item_details/item_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/auth.dart';

String? redirect(bool signedIn, String location) =>
    authRedirect(signedIn: signedIn, location: Uri.parse(location));

void main() {
  group('authRedirect', () {
    test('sends a signed-out member to the login screen', () {
      expect(redirect(false, '/items'), Routes.login);
      expect(redirect(false, '/login'), isNull);
    });

    test('remembers the page a signed-out member asked for', () {
      final to = Uri.parse(redirect(false, '/items/tps')!);
      expect(to.path, Routes.login);
      expect(to.queryParameters['from'], '/items/tps');
    });

    test('after login goes to the remembered page, or the inventory', () {
      expect(redirect(true, '/login?from=%2Fitems%2Ftps'), '/items/tps');
      expect(redirect(true, '/login'), Routes.inventory);
    });

    test('never follows a remembered page outside the app', () {
      expect(redirect(true, '/login?from=https://evil.test'), Routes.inventory);
      expect(redirect(true, '/login?from=//evil.test'), Routes.inventory);
    });

    test('lets a signed-in member through', () {
      expect(redirect(true, '/history'), isNull);
    });
  });

  group('navigation', () {
    testWidgets('a link to an item asks to log in first, then opens it', (
      tester,
    ) async {
      setScreenSize(tester, const Size(390, 844));
      await tester.pumpWidget(
        withApp(const EleStockApp(initialLocation: '/items/tps')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      await logIn(tester, testPassword);

      expect(find.byType(ItemDetailsScreen), findsOneWidget);
      expect(find.text('Shelf B / Box 3'), findsOneWidget);
    });

    testWidgets('back from a linked item goes to the inventory', (
      tester,
    ) async {
      setScreenSize(tester, const Size(390, 844));
      await tester.pumpWidget(signedInApp(location: Routes.item('tps')));
      await tester.pumpAndSettle();
      expect(find.byType(ItemDetailsScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(ItemDetailsScreen), findsNothing);
      expect(find.byType(InventoryScreen), findsOneWidget);
    });

    testWidgets('an item opened from History returns to History', (
      tester,
    ) async {
      setScreenSize(tester, const Size(390, 844));
      await tester.pumpWidget(signedInApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Throttle position sensor').first);
      await tester.pumpAndSettle();
      expect(find.byType(ItemDetailsScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(HistoryScreen), findsOneWidget);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, 2);
    });

    testWidgets('each tab keeps its state when switching tabs', (tester) async {
      setScreenSize(tester, const Size(390, 844));
      await tester.pumpWidget(signedInApp());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(SearchBar), 'crimp');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inventory'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(SearchBar),
          matching: find.text('crimp'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('an unknown address shows "not found"', (tester) async {
      setScreenSize(tester, const Size(390, 844));
      await tester.pumpWidget(signedInApp(location: '/nowhere'));
      await tester.pumpAndSettle();

      expect(find.text('This page does not exist.'), findsOneWidget);

      await tester.tap(find.text('Go to inventory'));
      await tester.pumpAndSettle();
      expect(find.byType(InventoryScreen), findsOneWidget);
    });
  });
}
