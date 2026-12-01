import 'dart:async';

import 'package:elestock/data/sync/sync_engine.dart';
import 'package:elestock/data/sync/sync_scheduler.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int runs;
  late bool signedIn;
  late StreamController<Object?> signIns;
  late StreamController<void> writes;
  late Completer<SyncResult>? blockRun;

  SyncScheduler scheduler() => SyncScheduler(
    sync: () async {
      runs++;
      final block = blockRun;
      if (block != null) return block.future;
      return const SyncResult(pushed: 1);
    },
    isSignedIn: () => signedIn,
    signInChanges: signIns.stream,
    localChanges: writes.stream,
  );

  setUp(() {
    runs = 0;
    signedIn = true;
    signIns = StreamController.broadcast();
    writes = StreamController.broadcast();
    blockRun = null;
  });

  test('syncs on start, then every interval', () {
    fakeAsync((async) {
      final s = scheduler()..start();
      async.flushMicrotasks();
      expect(runs, 1);

      async.elapse(const Duration(seconds: 61));
      expect(runs, 3);
      expect(s.lastResult.value?.pushed, 1);
      s.dispose();
    });
  });

  test('does not sync while signed out, and syncs on sign-in', () {
    fakeAsync((async) {
      signedIn = false;
      final s = scheduler()..start();
      async.elapse(const Duration(seconds: 31));
      expect(runs, 0);

      signedIn = true;
      signIns.add('member');
      async.flushMicrotasks();
      expect(runs, 1);
      s.dispose();
    });
  });

  test('a burst of local writes syncs once, after the debounce', () {
    fakeAsync((async) {
      final s = scheduler()..start();
      async.flushMicrotasks();
      runs = 0;

      writes
        ..add(null)
        ..add(null)
        ..add(null);
      async.elapse(const Duration(milliseconds: 500));
      expect(runs, 0);
      async.elapse(const Duration(seconds: 1));
      expect(runs, 1);
      s.dispose();
    });
  });

  test('a request during a run starts exactly one more run after it', () {
    fakeAsync((async) {
      blockRun = Completer();
      final s = scheduler()..start();
      async.flushMicrotasks();
      expect(runs, 1);

      s.syncNow();
      s.syncNow();
      async.flushMicrotasks();
      expect(runs, 1, reason: 'never two runs at once');

      final first = blockRun!;
      blockRun = null;
      first.complete(const SyncResult());
      async.flushMicrotasks();
      expect(runs, 2);
      s.dispose();
    });
  });

  test('an unexpected error is reported as the result', () {
    fakeAsync((async) {
      final s = SyncScheduler(
        sync: () => Future.error(StateError('bug')),
        isSignedIn: () => true,
        signInChanges: const Stream.empty(),
        localChanges: const Stream.empty(),
      )..start();
      async.flushMicrotasks();

      expect(s.lastResult.value?.succeeded, isFalse);
      expect(s.lastResult.value?.error, contains('bug'));
      s.dispose();
    });
  });
}
