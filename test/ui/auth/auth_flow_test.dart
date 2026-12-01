import 'package:elestock/data/repositories/fake_settings_repository.dart';
import 'package:elestock/main.dart';
import 'package:elestock/ui/auth/login_screen.dart';
import 'package:elestock/ui/profile/settings_view_model.dart';
import 'package:elestock/ui/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/auth.dart';

void main() {
  testWidgets('wrong password shows an error and stays on login', (
    tester,
  ) async {
    setScreenSize(tester, const Size(390, 844));
    await tester.pumpWidget(withApp(const EleStockApp()));
    await tester.pumpAndSettle();

    await logIn(tester, 'wrong');

    expect(find.text('Wrong email or password.'), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('logging in opens the app, logging out returns to login', (
    tester,
  ) async {
    setScreenSize(tester, const Size(390, 844));
    await tester.pumpWidget(withApp(const EleStockApp()));
    await tester.pumpAndSettle();

    await logIn(tester, testPassword);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Ola Nowak'), findsOneWidget);

    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
  });

  for (final (width, rail) in [(390.0, false), (700.0, true), (1280.0, true)]) {
    testWidgets(
      '${width.toInt()} px window uses a ${rail ? 'rail' : 'bottom bar'}',
      (tester) async {
        setScreenSize(tester, Size(width, 800));
        await tester.pumpWidget(signedInApp());
        await tester.pumpAndSettle();

        expect(
          find.byType(NavigationRail),
          rail ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(NavigationBar),
          rail ? findsNothing : findsOneWidget,
        );
      },
    );
  }

  testWidgets('choosing Dark on the profile changes the app theme', (
    tester,
  ) async {
    setScreenSize(tester, const Size(390, 844));
    final settings = SettingsViewModel(FakeSettingsRepository());
    await tester.pumpWidget(
      withApp(
        // Same wiring as main.dart: the app rebuilds when settings change.
        ListenableBuilder(
          listenable: settings,
          builder: (_, _) => EleStockApp(themeMode: settings.themeMode),
        ),
        auth: instantAuth(signedIn: true),
        settings: settings,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    // The router survived the rebuild: still on the profile.
    expect(find.text('Ola Nowak'), findsOneWidget);
  });
}
