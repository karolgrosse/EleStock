# Lab 3 report: EleStock

Tag: lab-3 · Date: 1.12.2026

We are a section of 4, so this lab follows the "section of 3–4" column of the requirements.

## Done
- **Navigation:** one go_router config in `lib/routing/` for every screen: `/login`, `/items`, `/items/new`, `/items/:id`, `/items/:id/edit`, `/scan`, `/history`, `/shopping`, `/profile`. Item screens take the id from the path, so a deep link or a browser reload opens the right item. No `Navigator.push` is left; `Navigator.pop` is used only for dialogs.
- **Tabs:** a `StatefulShellRoute`. Every tab keeps its own page stack, and tapping the current tab returns to its first page.
- **Adaptive layout:** a `NavigationBar` on phones and a `NavigationRail` from 600 px. From 840 px Inventory shows the list and the item details side by side.
- **Login:** Supabase Auth. Signed-out members are redirected to `/login` and land on the page they asked for after logging in. The Supabase SDK is used only in `lib/data/services/`.
- **Local database:** drift (SQLite; in the browser's storage on the web) is the source every screen reads. Items, transactions and orders live on the device, so the app works without a network.
- **Remote data with create, update and delete:** Supabase Postgres with row-level security (`supabase/schema.sql`). Every local change is queued in an outbox table, and the sync engine sends it when there is a network, then pulls what other phones changed.
- **Offline:** everything stays readable offline, and changes made offline are sent later. Stock follows the transaction history, so two phones that took parts offline end up with the same stock.
- **Service layer:** `data/services/` talks to Supabase and returns raw data. Repositories combine it with drift, and `ui/` never calls HTTP or an SDK.
- **No secrets in Git:** the Supabase URL and key come from `--dart-define-from-file=supabase.json`, which is gitignored. Without keys the app runs locally with fake accounts. `--dart-define=FAKE_DATA=true` runs on in-memory demo data.
- **Also done:** QR scanning with the camera and a printable QR label per item (planned for Lab 4), location suggestions in the item form, and the real error logged behind every "could not load" message.

## Who did what
| Member | Work | Pull requests |
| --- | --- | --- |
| Grosse | go_router with tabs, deep links and the login redirect; bringing the drift PRs to `main`; auth service layer; theme and language saved on the device; Supabase schema hardening | [#21](https://github.com/karolgrosse/EleStock/pull/21), [#24](https://github.com/karolgrosse/EleStock/pull/24), [#26](https://github.com/karolgrosse/EleStock/pull/26), [#27](https://github.com/karolgrosse/EleStock/pull/27), [#32](https://github.com/karolgrosse/EleStock/pull/32) |
| Weindich | drift database and `DriftInventoryRepository`, the app and the web build switched to drift, error logging, location suggestions in the item form; this report | [#15](https://github.com/karolgrosse/EleStock/pull/15), [#16](https://github.com/karolgrosse/EleStock/pull/16), [#18](https://github.com/karolgrosse/EleStock/pull/18), [#23](https://github.com/karolgrosse/EleStock/pull/23), [#28](https://github.com/karolgrosse/EleStock/pull/28) |
| Koczorowska | Stock computed from transactions and a stock count; QR scanning with the camera and QR labels | [#19](https://github.com/karolgrosse/EleStock/pull/19), [#20](https://github.com/karolgrosse/EleStock/pull/20) |
| Szulik | JSON for the domain models, Supabase schema and sync service, sync engine and scheduler, README data section | [#17](https://github.com/karolgrosse/EleStock/pull/17), [#22](https://github.com/karolgrosse/EleStock/pull/22), [#25](https://github.com/karolgrosse/EleStock/pull/25), [#30](https://github.com/karolgrosse/EleStock/pull/30) |

Every member has at least one merged PR reviewed by someone else this milestone.

## Screenshots

Start screen signed out and signed in, at phone width. Opening `/items` while signed out redirects to `/login`. After logging in, the app goes to `/items`, the page that was asked for. Taken on the web with the demo account and `FAKE_DATA=true`.

| Signed out | Signed in |
| --- | --- |
| ![Signed out](../screenshots/lab-3/start-signed-out.jpg) | ![Signed in](../screenshots/lab-3/start-signed-in.jpg) |

The same screen online and offline: Inventory with the item details open, in Safari on macOS, signed in with a real team account and synced with Supabase. Offline (Wi-Fi off, see the menu bar) the app shows the same items, stock and history, because every screen reads the local drift database. There is no offline banner: for a section of 3–4 the requirement is that everything stays readable offline, and changes made offline are queued and sent when the network is back.

| Online | Offline |
| --- | --- |
| ![Online](../screenshots/lab-3/inventory-online.jpg) | ![Offline](../screenshots/lab-3/inventory-offline.jpg) |

## Tests

`flutter test`:

```
00:07 +210: All tests passed!
```

About 165 unit tests and 45 widget tests (the lab asks for 12 and 5). The data layer has its own tests against an in-memory database and a fake HTTP server: the drift repository, the sync service, the sync engine and the scheduler. `test/routing/router_test.dart` navigates through the real router.

## Problems and solutions
- **Stacked pull requests merged into the wrong branch.** #16 and #18 were stacked on #15 and were merged into their base branches instead of `main`. #21 brought them to `main`. Next time we will merge stacked PRs from the bottom up and delete each branch after merging, so GitHub moves the next PR to `main` by itself.
- **A merge-conflict resolution broke `main`.** Merging `main` into the sync branch kept an import of `AuthGate`, which the router PR had deleted, so CI went red after #25. #26 removed the import while resolving its own conflicts, and #29 (the same one-line fix) was closed. A branch's CI only proves that branch; we now re-run `flutter analyze` after resolving conflicts, before pushing.
- **GitHub reported a conflict that git did not** on #20, because merges went in both directions between branches. Merging `main` into the branch again fixed it.
- **drift on the web** needs `sqlite3.wasm` and `drift_worker.js` in `web/`, which must match the package versions in `pubspec.lock`. The README explains how to update them.
- **Clock differences between phones:** a phone that was offline for a day pushed rows with an old `updated_at`, and other phones skipped them. The server now sets a `synced_at` timestamp with its own clock, and the pull follows that.
- **Errors were hidden behind generic messages,** so a failing database looked the same as a failing network. View models now log the real error.
- **The milestones and issues were created late,** at the end of the lab, so during the lab the work was tracked through pull requests only. The [Lab 3 milestone](https://github.com/karolgrosse/EleStock/milestone/1) now has the 8 backlog issues: 7 are closed with links to the PRs that did them, and "Sync status in profile" ([#40](https://github.com/karolgrosse/EleStock/issues/40)) moved to Lab 4.

## Changes to the scope
- **QR scanning arrived in Lab 3** instead of Lab 4, together with printable QR labels.
- **The navigation rail starts at 600 px** instead of 840 px, as the lab requires. Inventory's two-pane layout still starts at 840 px.
- **Location** stays free text with suggestions from existing items. Managed locations (a list to pick from and edit) are an idea for Lab 4.

## Plan for the next lab
Device features: **local notifications** when an item runs low or an order arrives (`flutter_local_notifications`), and **QR scanning** finished with an integration test of the main flow. Bonus: item photos from the camera.

- **Grosse:** Polish translation (ARB files), release build in CI, release `v1.0.0`, sync status in profile ([#40](https://github.com/karolgrosse/EleStock/issues/40))
- **Weindich:** accessibility pass on all screens; managed locations if the team agrees
- **Koczorowska:** integration test of the main flow (scan → take → shopping list); item photos (bonus)
- **Szulik:** low-stock and order-arrived notifications
- **All:** create the Lab 4 issues in the [Lab 4 milestone](https://github.com/karolgrosse/EleStock/milestone/2) at the start of the lab
