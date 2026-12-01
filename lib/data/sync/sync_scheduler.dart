import 'dart:async';

import 'package:flutter/foundation.dart';

import 'sync_engine.dart';

/// Decides when to sync: right after sign-in, shortly after every local
/// write, and every [interval] (which also catches the network coming back).
///
/// Never syncs while signed out: row level security would reject the
/// requests, and every queued change would count a failed attempt. Never runs
/// two syncs at once: a request during a run starts one more run after it.
class SyncScheduler {
  SyncScheduler({
    required this._sync,
    required this._isSignedIn,
    required this._signInChanges,
    required this._localChanges,
    this.interval = const Duration(seconds: 30),
    this.debounce = const Duration(seconds: 1),
  });

  final Future<SyncResult> Function() _sync;
  final bool Function() _isSignedIn;
  final Stream<Object?> _signInChanges;
  final Stream<void> _localChanges;

  final Duration interval;

  /// Waits this long after a write, so a burst of writes syncs once.
  final Duration debounce;

  /// The result of the last finished run, null before the first. A profile
  /// screen can show it as the sync status.
  ValueListenable<SyncResult?> get lastResult => _lastResult;
  final _lastResult = ValueNotifier<SyncResult?>(null);

  final _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _timer;
  Timer? _debounceTimer;
  Future<SyncResult?>? _running;
  bool _runAgain = false;
  bool _disposed = false;

  /// Starts listening and syncs once now.
  void start() {
    _subscriptions
      ..add(_signInChanges.listen((_) => syncNow()))
      ..add(
        _localChanges.listen((_) {
          _debounceTimer?.cancel();
          _debounceTimer = Timer(debounce, syncNow);
        }),
      );
    _timer = Timer.periodic(interval, (_) => syncNow());
    syncNow();
  }

  /// Syncs now, or after the run in progress. Returns null when signed out
  /// or disposed.
  Future<SyncResult?> syncNow() {
    if (_disposed || !_isSignedIn()) return Future.value(null);
    final running = _running;
    if (running != null) {
      _runAgain = true;
      return running;
    }
    return _running = _runUntilSettled();
  }

  Future<SyncResult?> _runUntilSettled() async {
    SyncResult? result;
    try {
      do {
        _runAgain = false;
        try {
          result = await _sync();
        } catch (e) {
          // A bug, not a network problem: report it and keep the app going.
          debugPrint('Sync failed: $e');
          result = SyncResult(error: '$e');
        }
        if (_disposed) return result;
        _lastResult.value = result;
      } while (_runAgain && _isSignedIn());
      return result;
    } finally {
      _running = null;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _debounceTimer?.cancel();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _lastResult.dispose();
  }
}
