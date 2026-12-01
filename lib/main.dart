import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'data/database/app_database.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/drift_inventory_repository.dart';
import 'data/repositories/fake_auth_repository.dart';
import 'data/repositories/fake_inventory_repository.dart';
import 'data/repositories/item_repository.dart';
import 'data/repositories/order_repository.dart';
import 'data/repositories/remote_auth_repository.dart';
import 'data/repositories/shared_preferences_settings_repository.dart';
import 'data/repositories/transaction_repository.dart';
import 'data/services/remote_sync_service.dart';
import 'data/services/supabase_backend.dart';
import 'data/sync/sync_engine.dart';
import 'data/sync/sync_scheduler.dart';
import 'routing/router.dart';
import 'routing/routes.dart';
import 'ui/auth/session_view_model.dart';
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
  final backend = await _connectSupabase();
  final auth = _createAuthRepository(backend);
  if (backend != null) _startSync(inventory.local, backend.sync, auth);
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
            EleStockApp(themeMode: settings.themeMode),
      ),
    ),
  );
}

/// The local drift database is the source the screens read. On the web it
/// runs from `web/sqlite3.wasm` and `web/drift_worker.js`.
_Inventory _createInventoryRepository() {
  if (_useFakeData) {
    final fake = FakeInventoryRepository(failureRate: 0.2);
    return (items: fake, transactions: fake, orders: fake, local: null);
  }
  final database = AppDatabase.open();
  final drift = DriftInventoryRepository(database);
  return (
    items: drift,
    transactions: drift,
    orders: drift,
    local: (database: database, repository: drift),
  );
}

/// The same object behind all three interfaces, plus the local database
/// when there is one (not with FAKE_DATA).
typedef _Inventory = ({
  ItemRepository items,
  TransactionRepository transactions,
  OrderRepository orders,
  ({AppDatabase database, DriftInventoryRepository repository})? local,
});

/// Syncs the local database with Supabase while a member is signed in.
/// Without Supabase keys or with FAKE_DATA the app stays local only.
void _startSync(
  ({AppDatabase database, DriftInventoryRepository repository})? local,
  RemoteSyncService remote,
  AuthRepository auth,
) {
  if (local == null) return;
  final engine = SyncEngine(
    local.database,
    remote,
    onItemChanged: local.repository.announceItemUpdate,
  );
  SyncScheduler(
    sync: engine.sync,
    isSignedIn: () => auth.currentMember != null,
    signInChanges: auth.memberChanges,
    localChanges: engine.localChanges,
  ).start();
}

/// Connects to Supabase, or returns null when no keys were given.
Future<SupabaseBackend?> _connectSupabase() async {
  if (_supabaseUrl.isEmpty || _supabaseKey.isEmpty) return null;
  return SupabaseBackend.connect(
    url: _supabaseUrl,
    publishableKey: _supabaseKey,
  );
}

/// Real accounts with Supabase, demo accounts without it.
AuthRepository _createAuthRepository(SupabaseBackend? backend) {
  if (backend == null) {
    debugPrint(
      'No Supabase keys given: using fake accounts '
      '($fakeDemoEmail / $fakeDemoPassword).',
    );
    return FakeAuthRepository(failureRate: 0.1);
  }
  return RemoteAuthRepository(backend.auth);
}

/// The app: theme, router and the minimum width.
///
/// Needs a [SessionViewModel] above it (see `main`): the router sends
/// signed-out members to the login screen.
class EleStockApp extends StatefulWidget {
  const EleStockApp({
    super.key,
    this.themeMode = ThemeMode.system,
    this.initialLocation = Routes.inventory,
  });

  final ThemeMode themeMode;

  /// The first page, e.g. `/items/tps`. Tests use it to start anywhere; on
  /// the web the address bar takes precedence.
  final String initialLocation;

  static const minWidth = 320.0; // Any smaller and the app shits itself - MW

  @override
  State<EleStockApp> createState() => _EleStockAppState();
}

class _EleStockAppState extends State<EleStockApp> {
  static const _seed = Color.fromARGB(255, 251, 159, 201);
  static const _minWidth = EleStockApp.minWidth;

  /// Created once: rebuilding it on every theme change would lose the
  /// current page.
  late final GoRouter _router = createRouter(
    session: context.read<SessionViewModel>(),
    initialLocation: widget.initialLocation,
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'EleStock',
      debugShowCheckedModeBanner: false,
      builder: (context, child) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= _minWidth) return child!;
          final media = MediaQuery.of(context);
          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: _minWidth,
              maxWidth: _minWidth,
              child: MediaQuery(
                data: media.copyWith(size: Size(_minWidth, media.size.height)),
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
      themeMode: widget.themeMode,
      routerConfig: _router,
    );
  }
}
