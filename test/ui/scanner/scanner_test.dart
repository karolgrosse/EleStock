import 'package:elestock/routing/routes.dart';
import 'package:elestock/ui/item_details/item_details_screen.dart';
import 'package:elestock/ui/scanner/scanner_screen.dart';
import 'package:elestock/ui/scanner/scanner_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/repositories.dart';

void main() {
  group('ScannerViewModel.parseCode', () {
    test('accepts a plain id', () {
      expect(ScannerViewModel.parseCode('  dt-crimp-16 '), 'dt-crimp-16');
    });

    test('reads the id from a label link', () {
      expect(ScannerViewModel.parseCode('elestock://items/tps'), 'tps');
      expect(
        ScannerViewModel.parseCode('https://elestock.app/items/m6-bolt'),
        'm6-bolt',
      );
    });

    test('rejects empty codes and foreign links', () {
      expect(ScannerViewModel.parseCode('   '), isNull);
      expect(ScannerViewModel.parseCode('https://example.com/a'), isNull);
    });
  });

  group('ScannerViewModel.lookUp', () {
    test('returns the id of a known item', () async {
      final vm = ScannerViewModel(instantRepository());

      expect(await vm.lookUp('tps'), 'tps');
      expect(vm.state, isA<ScannerIdle>());
    });

    test('says "not found" for an unknown code', () async {
      final vm = ScannerViewModel(instantRepository());

      expect(await vm.lookUp('flux-capacitor'), isNull);
      expect(vm.state, isA<ScannerNotFound>());
    });

    test('shows an error when the repository fails', () async {
      final vm = ScannerViewModel(instantRepository(failureRate: 1));

      expect(await vm.lookUp('tps'), isNull);
      expect(vm.state, isA<ScannerError>());
    });
  });

  group('ScannerScreen', () {
    Future<void> pumpScanner(WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Only the two routes the scanner needs, with a fake camera: there is
      // no camera in a widget test.
      await tester.pumpWidget(
        withRepository(
          MaterialApp.router(
            routerConfig: GoRouter(
              initialLocation: Routes.scan,
              routes: [
                GoRoute(
                  path: Routes.scan,
                  builder: (_, _) =>
                      const ScannerScreen(cameraBuilder: _fakeCamera),
                ),
                GoRoute(
                  path: '/items/:id',
                  builder: (_, state) =>
                      ItemDetailsScreen(itemId: state.pathParameters['id']!),
                ),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('an unknown id shows an error', (tester) async {
      await pumpScanner(tester);

      await tester.enterText(
        find.byKey(const Key('item-id-field')),
        'flux-capacitor',
      );
      await tester.tap(find.text('Open item'));
      await tester.pumpAndSettle();

      expect(find.text('No item with the id "flux-capacitor"'), findsOneWidget);
      expect(find.byType(ItemDetailsScreen), findsNothing);
    });

    testWidgets('a known id opens the item details', (tester) async {
      await pumpScanner(tester);

      await tester.enterText(find.byKey(const Key('item-id-field')), 'tps');
      await tester.tap(find.text('Open item'));
      await tester.pumpAndSettle();

      expect(find.byType(ItemDetailsScreen), findsOneWidget);
      expect(find.text('Shelf B / Box 3'), findsOneWidget);
    });

    testWidgets('scanning a label opens the item and pauses the camera', (
      tester,
    ) async {
      await pumpScanner(tester);
      expect(find.text('camera running'), findsOneWidget);

      _FakeCamera.scan = 'elestock://items/tps';
      await tester.tap(find.text('fake scan'));
      await tester.pumpAndSettle();

      expect(find.byType(ItemDetailsScreen), findsOneWidget);
      expect(find.text('Shelf B / Box 3'), findsOneWidget);
      expect(find.text('camera paused', skipOffstage: false), findsOneWidget);

      // Back from the item: the camera runs again.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('camera running'), findsOneWidget);
    });

    testWidgets('scanning a foreign QR code shows an error', (tester) async {
      await pumpScanner(tester);

      _FakeCamera.scan = 'https://example.com/menu';
      await tester.tap(find.text('fake scan'));
      await tester.pumpAndSettle();

      expect(find.byType(ItemDetailsScreen), findsNothing);
      expect(
        find.text('No item with the id "https://example.com/menu"'),
        findsOneWidget,
      );
    });
  });
}

/// Stands in for the camera: a button that "scans" [scan], and a label that
/// shows whether the screen wants the camera running.
class _FakeCamera extends StatelessWidget {
  const _FakeCamera({required this.onCode, required this.paused});

  static String scan = '';

  final ValueChanged<String> onCode;
  final bool paused;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(paused ? 'camera paused' : 'camera running'),
      TextButton(onPressed: () => onCode(scan), child: const Text('fake scan')),
    ],
  );
}

Widget _fakeCamera(
  BuildContext context, {
  required ValueChanged<String> onCode,
  required bool paused,
}) => _FakeCamera(onCode: onCode, paused: paused);
