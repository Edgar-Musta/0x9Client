/// Orchestrates the sync worker for the UI.
///
/// The worker itself ([SyncEngine]) is pure database + HTTP. This controller
/// owns everything that is about *when* to run:
///
///  * connectivity changes,
///  * app resume,
///  * a 45-second heartbeat that notices locally-queued rows,
///  * exponential backoff with jitter after a failure,
///  * single-flight so manual taps and timers never overlap.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../providers/app_providers.dart';
import 'sync_api.dart';
import 'sync_engine.dart';
import 'sync_models.dart';

final syncApiProvider = Provider<SyncApi>((ref) {
  final api = SyncApi(baseUrl: defaultApiBaseUrl);
  ref.onDispose(api.close);
  return api;
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  return SyncEngine(
    db: ref.watch(databaseProvider),
    api: ref.watch(syncApiProvider),
  );
});

final syncControllerProvider =
    StateNotifierProvider<SyncController, SyncStatus>((ref) {
  final controller = SyncController(engine: ref.watch(syncEngineProvider));
  unawaited(controller.start());
  return controller;
});

class SyncController extends StateNotifier<SyncStatus>
    implements WidgetsBindingObserver {
  SyncController({required SyncEngine engine, Connectivity? connectivity})
      : _engine = engine,
        _connectivity = connectivity ?? Connectivity(),
        super(const SyncStatus());

  final SyncEngine _engine;
  final Connectivity _connectivity;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _retryTimer;
  Timer? _drainTimer;
  Timer? _heartbeat;
  Future<void>? _inFlight;
  bool _started = false;
  bool _online = true;
  int _failures = 0;

  String get apiBaseUrl => _engine.apiBaseUrl;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _connectivitySub = _connectivity.onConnectivityChanged.listen(
      _onConnectivityChanged,
      onError: (Object _) {},
    );
    _heartbeat = Timer.periodic(
      const Duration(seconds: 45),
      (_) => unawaited(_onHeartbeat()),
    );
    await _refresh();
    if (state.enrolled) await syncNow();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // actions
  // ───────────────────────────────────────────────────────────────────────────

  /// Connects the device and starts the first full sync. Validation failures
  /// are rethrown so the enrollment form can attach them to the right field.
  Future<void> enroll({
    required String email,
    required String password,
    required String deviceName,
    required String platform,
  }) async {
    state = state.copyWith(phase: SyncPhase.syncing, clearMessage: true);
    try {
      await _engine.enroll(
        email: email,
        password: password,
        deviceName: deviceName,
        platform: platform,
      );
      _failures = 0;
      await _refresh();
      await syncNow();
    } catch (error) {
      if (mounted) {
        state = state.copyWith(
          phase: SyncPhase.error,
          message: _describe(error),
        );
      }
      rethrow;
    }
  }

  Future<void> disconnect() async {
    _retryTimer?.cancel();
    _drainTimer?.cancel();
    await _engine.disconnect();
    _failures = 0;
    if (mounted) state = const SyncStatus();
  }

  Future<int> retryConflicts() async {
    final retried = await _engine.retryConflicts();
    await _refresh();
    if (retried > 0) await syncNow();
    return retried;
  }

  /// Runs now unless a run is already in flight, in which case the call joins
  /// that run rather than starting a second one.
  Future<void> syncNow() {
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _runOnce();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
  }

  Future<void> refresh() => _refresh();

  // ───────────────────────────────────────────────────────────────────────────
  // scheduling
  // ───────────────────────────────────────────────────────────────────────────

  Future<void> _runOnce() async {
    final enrolled = await _engine.isEnrolled();
    if (!enrolled) {
      await _refresh();
      return;
    }
    _online = await _checkOnline();
    if (!_online) {
      if (mounted) {
        state = state.copyWith(
          phase: SyncPhase.offline,
          message: 'Offline. Every change is safe on this device.',
        );
      }
      return;
    }

    _retryTimer?.cancel();
    if (mounted) {
      state = state.copyWith(phase: SyncPhase.syncing, clearMessage: true);
    }

    try {
      final result = await _engine.run();
      _failures = 0;
      final status = await _engine.loadStatus();
      if (!mounted) return;
      final summary = _summary(result);
      state = status.copyWith(
        phase: SyncPhase.idle,
        failures: 0,
        message: summary,
        clearMessage: summary == null,
      );
      if (state.pending > 0) _scheduleDrain();
    } catch (error) {
      _failures++;
      final offline = _isNetworkError(error);
      if (offline) _online = false;
      final status = await _engine.loadStatus();
      if (!mounted) return;
      state = status.copyWith(
        phase: offline ? SyncPhase.offline : SyncPhase.error,
        failures: _failures,
        message: _describe(error),
      );
      _scheduleRetry();
    }
  }

  Future<void> _onHeartbeat() async {
    if (!state.enrolled || state.isSyncing) return;
    if (_retryTimer?.isActive ?? false) return;
    await _refresh();
    if (state.pending > 0) await syncNow();
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final online = results.isEmpty ||
        results.any((result) => result != ConnectivityResult.none);
    _online = online;
    if (!online) {
      _retryTimer?.cancel();
      if (mounted && state.enrolled) {
        state = state.copyWith(
          phase: SyncPhase.offline,
          message: 'Offline. Every change is safe on this device.',
        );
      }
      return;
    }
    if (state.enrolled) unawaited(syncNow());
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    if (!state.enrolled) return;
    final exponent = math.min(_failures, 7);
    final seconds = math.min(300, 2 << exponent);
    final jitter = math.Random().nextInt(math.max(1, seconds * 250));
    _retryTimer = Timer(
      Duration(seconds: seconds, milliseconds: jitter),
      () => unawaited(syncNow()),
    );
  }

  void _scheduleDrain() {
    _drainTimer?.cancel();
    _drainTimer = Timer(
      const Duration(seconds: 3),
      () => unawaited(syncNow()),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // plumbing
  // ───────────────────────────────────────────────────────────────────────────

  Future<void> _refresh() async {
    try {
      final status = await _engine.loadStatus();
      if (!mounted || state.isSyncing) return;
      state = status.copyWith(
        phase: !status.enrolled
            ? SyncPhase.disabled
            : (_online ? SyncPhase.idle : SyncPhase.offline),
        failures: _failures,
      );
    } catch (_) {
      // A read of local bookkeeping must never take the UI down.
    }
  }

  Future<bool> _checkOnline() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return results.isEmpty ||
          results.any((result) => result != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  static bool _isNetworkError(Object error) {
    return error is TimeoutException || error is http.ClientException;
  }

  static String? _summary(SyncRunResult result) {
    if (result.rejected > 0) {
      return '${result.rejected} record${result.rejected == 1 ? '' : 's'} '
          'need attention before they can reach the cloud.';
    }
    if (result.deferred > 0) {
      return '${result.deferred} record${result.deferred == 1 ? '' : 's'} '
          'are waiting for related data and will retry automatically.';
    }
    return null;
  }

  static String _describe(Object error) {
    if (error is SyncApiException) {
      if (error.isAuthFailure) {
        return 'Cloud sync was disconnected. Connect this device again.';
      }
      return error.message;
    }
    if (error is TimeoutException) {
      return 'The server took too long to respond. Retrying shortly.';
    }
    if (error is http.ClientException) {
      return 'No connection to the cloud. Retrying when online.';
    }
    return 'Sync stopped unexpectedly. Retrying shortly.';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed && state.enrolled) {
      unawaited(syncNow());
    }
  }

  @override
  void dispose() {
    if (_started) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {
        // The binding can already be gone during a hot restart.
      }
    }
    _connectivitySub?.cancel();
    _retryTimer?.cancel();
    _drainTimer?.cancel();
    _heartbeat?.cancel();
    super.dispose();
  }
}
