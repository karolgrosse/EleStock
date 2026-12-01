import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/database/app_database.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/drift_inventory_repository.dart';
import 'data/repositories/fake_auth_repository.dart';
import 'data/repositories/fake_inventory_repository.dart';
import 'data/repositories/item_repository.dart';
import 'data/repositories/order_repository.dart';
import 'data/repositories/shared_preferences_settings_repository.dart';
import 'data/repositories/supabase_auth_repository.dart';
import 'data/repositories/transaction_repository.dart';
import 'ui/auth/auth_gate.dart';
import 'ui/auth/session_view_model.dart';
import 'ui/inventory/inventory_screen.dart';
import 'ui/profile/settings_view_model.dart';

/// Supabase keys, passed with `--dart-define-from-file=supabase.json` (see
/// the README). Without them the app runs with fake accounts.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_KEY');

/// `--dart-define=FAKE_DATA=true` runs on in-memory demo data with simulated
/// delays and failures instead of the local database.
const _useFakeData = bool.fromEnvironment('FAKE_DATA');

/// Composition root: the only place that knows which repository
/// implementations the app uses. Screens ask for the interfaces.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // One instance behind all three interfaces: taking stock or receiving an
  // order changes the item and the history together.
  final inventory = _createInventoryRepository();
  final auth = await _createAuthRepository();
  final settings = await SharedPreferencesSettingsRepository.open();

  runApp(
    MultiProvider(
      providers: [
        Provider<ItemRepository>.value(value: inventory.items),
        Provider<TransactionRepository>.value(value: inventory.transactions),
        Provider<OrderRepository>.value(value: inventory.orders),
        Provider<AuthRepository>.value(value: auth),
        ChangeNotifierProvider(create: (_) => SessionViewModel(auth)),
        ChangeNotifierProvider(create: (_) => SettingsViewModel(settings)),
      ],
      child: Consumer<SettingsViewModel>(
        builder: (context, settings, _) =>
            EleStockApp(themeMode: settings.themeMode, home: const AuthGate()),
      ),
    ),
  );
}

/// The local drift database is the source the screens read. On the web it
/// runs from `web/sqlite3.wasm` and `web/drift_worker.js`.
_Inventory _createInventoryRepository() {
  if (_useFakeData) {
    final fake = FakeInventoryRepository(failureRate: 0.2);
    return (items: fake, transactions: fake, orders: fake);
  }
  final drift = DriftInventoryRepository(AppDatabase.open());
  return (items: drift, transactions: drift, orders: drift);
}

/// The same object behind all three interfaces.
typedef _Inventory = ({
  ItemRepository items,
  TransactionRepository transactions,
  OrderRepository orders,
});

Future<AuthRepository> _createAuthRepository() async {
  if (_supabaseUrl.isEmpty || _supabaseKey.isEmpty) {
    debugPrint(
      'No Supabase keys given: using fake accounts '
      '($fakeDemoEmail / $fakeDemoPassword).',
    );
    return FakeAuthRepository(failureRate: 0.1);
  }
  await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabaseKey);
  return SupabaseAuthRepository(Supabase.instance.client.auth);
}

class EleStockApp extends StatelessWidget {
  const EleStockApp({
    super.key,
    this.home = const InventoryScreen(),
    this.themeMode = ThemeMode.system,
  });

  /// The first screen. `main.dart` passes the auth gate; tests that only
  /// need the inventory keep the default.
  final Widget home;
  final ThemeMode themeMode;

  static const _seed = Color.fromARGB(255, 251, 159, 201);
  static const minWidth = 320.0; // Any smaller and the app shits itself - MW

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EleStock',
      debugShowCheckedModeBanner: false,
      builder: (context, child) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= minWidth) return child!;
          final media = MediaQuery.of(context);
          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: minWidth,
              maxWidth: minWidth,
              child: MediaQuery(
                data: media.copyWith(size: Size(minWidth, media.size.height)),
                child: child!,
              ),
            ),
          );
        },
      ),
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _seed)),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.dark,
        ),
      ),
      themeMode: themeMode,
      home: home,
    );
  }
}
