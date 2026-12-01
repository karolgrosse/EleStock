import 'package:elestock/data/repositories/auth_repository.dart';
import 'package:elestock/data/repositories/fake_auth_repository.dart';
import 'package:elestock/data/repositories/fake_inventory_repository.dart';
import 'package:elestock/data/repositories/fake_settings_repository.dart';
import 'package:elestock/domain/models/member.dart';
import 'package:elestock/main.dart';
import 'package:elestock/routing/routes.dart';
import 'package:elestock/ui/auth/session_view_model.dart';
import 'package:elestock/ui/profile/settings_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'repositories.dart';

const testMember = Member(
  id: 'ola',
  email: 'ola@team.pl',
  displayName: 'Ola Nowak',
);
const testPassword = 'secret';

/// A fake that answers at once and never fails, unless told otherwise.
FakeAuthRepository instantAuth({
  bool signedIn = false,
  double failureRate = 0,
}) => FakeAuthRepository(
  accounts: {testMember.email: (password: testPassword, member: testMember)},
  signedIn: signedIn ? testMember : null,
  delay: Duration.zero,
  failureRate: failureRate,
);

/// Provides everything `main.dart` provides: inventory, auth, session and
/// settings.
Widget withApp(
  Widget child, {
  AuthRepository? auth,
  SettingsViewModel? settings,
  FakeInventoryRepository? repository,
}) {
  final authRepo = auth ?? instantAuth();
  return withRepository(
    MultiProvider(
      providers: [
        Provider<AuthRepository>.value(value: authRepo),
        ChangeNotifierProvider(create: (_) => SessionViewModel(authRepo)),
        ChangeNotifierProvider.value(
          value: settings ?? SettingsViewModel(FakeSettingsRepository()),
        ),
      ],
      child: child,
    ),
    repository: repository,
  );
}

/// The whole app with a member already signed in, opened at [location]
/// (`/items`, `/items/tps`, `/history`, …).
Widget signedInApp({
  String location = Routes.inventory,
  FakeInventoryRepository? repository,
}) => withApp(
  EleStockApp(initialLocation: location),
  auth: instantAuth(signedIn: true),
  repository: repository,
);

/// Gives the test window a size in logical pixels.
void setScreenSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Fills in the login form as [testMember] and submits it.
Future<void> logIn(WidgetTester tester, String password) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Email'),
    testMember.email,
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Password'),
    password,
  );
  await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
  await tester.pumpAndSettle();
}
