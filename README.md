# EleStock

EleStock is a shared workshop inventory for student racing teams. You scan a box and take parts, and every stock movement is recorded in a shared history. Items running low go on a shopping list and trigger a reminder. It works offline in basement workshops and event paddocks.

See [docs/PROJECT_CARD.md](docs/PROJECT_CARD.md) for the scope, [docs/DESIGN.md](docs/DESIGN.md) for how the app is built and why, and [docs/BACKLOG.md](docs/BACKLOG.md) for the planned issues.

## Run

```bash
flutter pub get
flutter run
```

Without Supabase keys the app uses built-in fake accounts. Log in with **`demo@elestock.dev`** / **`elestock`**.

To log in with your real team account (Supabase Auth):

1. Ask Grosse for `supabase.json` and put it in the project folder. It is gitignored: never commit it. Its shape is in [supabase.example.json](supabase.example.json).
2. Run with the keys:

   ```bash
   flutter run --dart-define-from-file=supabase.json
   ```

Accounts are created by the team lead in the Supabase dashboard. There is no sign-up in the app.

With keys, the app also syncs its data with Supabase (see [Data and offline](#data-and-offline)). The tables come from [supabase/schema.sql](supabase/schema.sql): run it once in the Supabase dashboard (SQL Editor → paste → Run), and again after it changes. It is safe to run more than once.

### Local database

Items, transactions and orders are stored in a local drift (SQLite) database on the device, so the app works without a network. A fresh install starts with an empty inventory. To run on built-in demo data with simulated delays and errors instead:

```bash
flutter run --dart-define=FAKE_DATA=true
```

On the web, drift runs from `web/sqlite3.wasm` and `web/drift_worker.js`. They are copied from the GitHub releases that match `pubspec.lock` (`sqlite3-3.5.2` and `drift-2.35.4`). After upgrading either package, download them again:

```bash
gh release download sqlite3-<version> -R simolus3/sqlite3.dart -p sqlite3.wasm -D web --clobber
gh release download drift-<version> -R simolus3/drift -p drift_worker.js -D web --clobber
```

After changing a table in `lib/data/database/app_database.dart`, regenerate the code and commit it:

```bash
dart run build_runner build
```

Before every PR, run `dart format .`, `flutter analyze` and `flutter test`. CI runs the same checks.

## Architecture

```
lib/
  main.dart                   composition root: creates the repositories, theme
  routing/                    go_router: every path (routes.dart) and the router with the login redirect
  domain/models/              Item, StockTransaction, OrderEntry, Member (immutable, copyWith, ==)
  data/
    fake_inventory.dart       fake items, transactions and orders
    database/                 drift tables (Items, StockTransactions, Orders, PendingChanges)
    repositories/             interfaces + DriftInventoryRepository, FakeInventoryRepository,
                              FakeAuthRepository, RemoteAuthRepository
    services/                 the only code that talks to Supabase: SupabaseBackend (connects),
                              SupabaseAuthService, SupabaseSyncService
    sync/                     SyncEngine (push the outbox, pull changes) and SyncScheduler (when)
  ui/
    core/                     shared widgets: ErrorView, EmptyState, StockBadge, TransactionTile
    auth/                     login form, session                     (LoginViewModel, SessionViewModel)
    shell/                    the five tabs: NavigationBar on phones, NavigationRail from 600 px
    profile/                  member, theme and language, log out     (SettingsViewModel)
    inventory/                list, search, filter, master–detail     (InventoryViewModel)
    item_details/             stock, take / put back, item history    (ItemDetailsViewModel)
    item_form/                create and edit an item, validation     (ItemFormViewModel)
    scanner/                  manual id entry until the camera arrives (ScannerViewModel)
    history/                  every stock movement, newest first      (HistoryViewModel)
    shopping_list/            low-stock items, order and receive      (ShoppingListViewModel)
docs/                         project card, design notes, backlog, lab reports, screenshots
supabase/schema.sql           server tables and row level security
```

**Data flow.** Data flows one way, repository → view model → screen, and events flow back: a tap calls a view model method, which calls the repository. Screens never import `data/`. Only `main.dart` picks the implementations (drift and Supabase, or the fakes), so the lab 3 switch from fake data did not touch the screens.

**State management: provider + ChangeNotifier.** It is the approach from the course example, it needs one small package, and it has only three concepts to learn (`ChangeNotifier`, `context.watch`, `context.read`). That is enough for eight screens sharing a few repositories. Each view model holds a sealed state (loading, loaded or error) that the screen switches over. Shared state between screens goes through `ItemRepository.itemUpdates`: after a take on item details, the inventory list, the history and the shopping list update without a reload.

**Repositories** (`lib/data/repositories/`):

| Interface | Provides |
|-----------|----------|
| `ItemRepository` | all items, one item by id, creating and editing an item, and the `itemUpdates` stream that emits every changed item |
| `TransactionRepository` | the stock history (all of it or one item's), and recording a take, put back, restock or stock count, which also changes the item's stock |
| `OrderRepository` | orders of low-stock items: list them, place one, and receive one, which records a restock |
| `AuthRepository` | the logged-in member, a stream of sign-ins and sign-outs, signing in with email and password, and signing out |

`FakeInventoryRepository` implements the first three on one in-memory store, with a `delay` and a `failureRate` (0.0 never fails, 1.0 always fails). The app runs with a 20 % failure rate, so error states show up.

`AuthRepository` has two implementations: `RemoteAuthRepository` (real accounts, used when `main.dart` gets Supabase keys) and `FakeAuthRepository` (demo accounts with the same `delay` and `failureRate`, used without keys and in tests).

**Services** (`lib/data/services/`) are the only files that import the Supabase SDK. Each one is an interface (`AuthService`, `RemoteSyncService`) with a Supabase implementation that turns every SDK or network error into the app's own exception (`AuthServiceException`, `RemoteException`), marked offline when the server could not be reached. Repositories use the interfaces, so their tests run against small fakes. `main.dart` connects with `SupabaseBackend.connect` and hands `backend.auth` to `RemoteAuthRepository`.

The team rules for this structure are in [CLAUDE.md](CLAUDE.md).

## Data and offline

**Where the data comes from.** The screens read only the local drift (SQLite) database, through the repositories. The team's shared copy lives in [Supabase](https://supabase.com) (Postgres): the `items`, `transactions`, `orders` and `members` tables in [supabase/schema.sql](supabase/schema.sql). Row level security lets any signed-in member read and change the shared inventory and shows nothing to signed-out requests. The publishable key in `supabase.json` is not a secret; the RLS policies are what protect the data.

**What is stored on the device.**

| What | Where |
|------|-------|
| Items, stock history and orders | drift database (`elestock`; IndexedDB/OPFS on the web) |
| Changes not sent to the server yet | the `PendingChanges` table in the same database (the outbox) |
| Login session | Supabase Auth keeps and refreshes it |

**How sync works.** Every write (take, put back, new item, order, …) changes the local database and adds a row to the outbox in the same database transaction, so the screen updates at once and nothing is lost if the app closes. `SyncEngine` then:

1. **Pushes** the outbox, oldest first, items before the orders and transactions that refer to them. A record changed several times offline is sent once with its current values.
2. **Pulls** what other phones changed since the last pull. It follows `synced_at`, which the server sets with its own clock, so a phone that comes back after a day offline is not skipped.

Conflicts:

- **Stock** is never copied from the server. It follows from the history (`lib/domain/stock.dart`): stock = opening stock + every transaction. Each newly pulled transaction adds its delta, so two members who took parts on two phones offline both end up with the right stock.
- **Item details** (name, location, …): the newer edit wins. A local edit that is not sent yet is never overwritten.
- **Transactions** never change, so they are only ever added.

`SyncScheduler` runs a sync when the app starts, when a member signs in, one second after local changes and every 30 seconds. It never syncs while signed out and never runs two syncs at once.

**Without a network.** Everything stays readable and usable: the screens read the local database, and new changes wait in the outbox. When the server can be reached again, the next sync (at most 30 seconds later) sends them. A change the server rejects is retried up to 5 times and then kept in the outbox, so it is not lost.

**Without Supabase keys** the app runs on fake accounts and the local database only, with no sync. With `FAKE_DATA=true` it runs on in-memory demo data instead of the database.

## Routes

Navigation uses [go_router](https://pub.dev/packages/go_router). All paths are in `lib/routing/routes.dart`, so screens write `context.push(Routes.item(id))`, never a raw string and never `Navigator.push`.

| Path | Screen | Notes |
|------|--------|-------|
| `/login` | Login | The only page for signed-out members. `?from=` keeps the page they asked for |
| `/items` | Inventory (tab 1) | Start page. Master–detail from 840 px |
| `/items/new` | Item form | Full screen above the tabs. Returns the new item |
| `/items/:id` | Item details | Full screen above the tabs, so History, Shopping and Scan can open it too. QR labels and links point here |
| `/items/:id/edit` | Item form | Edits the item |
| `/scan` | Scanner (tab 2) | |
| `/history` | History (tab 3) | |
| `/shopping` | Shopping list (tab 4) | |
| `/profile` | Profile and settings (tab 5) | |

`/` goes to `/items`, and an unknown path shows a "not found" page.

**Tabs.** The five tabs are a `StatefulShellRoute`: each tab keeps its own page stack, so the search text in the inventory survives a trip to the profile. Tapping the current tab again returns to its first page.

**Login redirect.** The router listens to `SessionViewModel` (`refreshListenable`). On every change it runs `authRedirect`: a signed-out member asking for `/items/tps` goes to `/login?from=/items/tps` and lands on that item after logging in. Logging out anywhere returns to `/login`. Only paths inside the app are followed after login.

## Team

| Member | Area |
|--------|------|
| Grosse | Login, profile and settings · auth, go_router, localization, CI and release |
| Weindich | Inventory, item form · master–detail layout, drift database |
| Koczorowska | Item details, scanner · QR scanning, stock logic |
| Szulik | History, shopping list · notifications, sync |

How we work (branches, PRs, reviews): [docs/WORKFLOW.md](docs/WORKFLOW.md).

## Status

Lab 1: the main page (inventory) and item details run with fake data.

Lab 2: layered architecture with view models and fake repositories. All 8 screens from the project card are built and reachable from the app shell: login, profile and settings, inventory, item details, item form, scanner, history and shopping list, with loading, empty and error states and tests. Login already uses Supabase Auth.
