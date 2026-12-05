/// Wire types exchanged between the device and the Go sync endpoints.
///
/// These mirror `0x9Server/internal/syncengine/types.go`; keep them aligned
/// when the protocol changes.
library;

/// One record accepted, duplicated, rejected as stale or rejected outright.
class PushRecordResult {
  const PushRecordResult({
    required this.table,
    required this.id,
    required this.status,
    required this.revision,
    this.message,
    this.record,
  });

  final String table;
  final String id;
  final String status;
  final int revision;
  final String? message;

  /// The server's canonical row. Present for `duplicate` and `stale`.
  final Map<String, dynamic>? record;

  bool get isApplied => status == 'applied';
  bool get isDuplicate => status == 'duplicate';
  bool get isStale => status == 'stale';
  bool get isInvalid => status == 'invalid';
}

class PushOutcome {
  const PushOutcome({
    required this.results,
    required this.applied,
    required this.duplicates,
    required this.stale,
    required this.rejected,
  });

  final List<PushRecordResult> results;
  final int applied;
  final int duplicates;
  final int stale;
  final int rejected;

  int get total => results.length;
}

class PullOutcome {
  const PullOutcome({
    required this.cursors,
    required this.changes,
    required this.hasMore,
    required this.count,
  });

  final Map<String, SyncCursor> cursors;
  final Map<String, List<Map<String, dynamic>>> changes;
  final bool hasMore;
  final int count;
}

/// A per-table keyset position. The timestamp is kept as an ISO-8601 string so
/// it can be stored verbatim in `sync_state` and sent back without precision
/// loss.
class SyncCursor {
  const SyncCursor({required this.updatedAt, required this.id});

  final String updatedAt;
  final String id;

  bool get isEmpty => updatedAt.isEmpty && id.isEmpty;

  Map<String, String> toJson() => <String, String>{
        'updated_at': updatedAt,
        'id': id,
      };

  static SyncCursor? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final updatedAt = raw['updated_at'];
    final id = raw['id'];
    if (updatedAt is! String || id is! String) return null;
    if (updatedAt.isEmpty && id.isEmpty) return null;
    return SyncCursor(updatedAt: updatedAt, id: id);
  }
}

/// Result of a successful device enrollment.
class EnrolledDevice {
  const EnrolledDevice({
    required this.deviceId,
    required this.token,
    required this.tenantId,
    this.tenantName,
  });

  final String deviceId;
  final String token;
  final String tenantId;
  final String? tenantName;
}

/// Totals for one full push-then-pull run.
class SyncRunResult {
  const SyncRunResult({
    required this.applied,
    required this.duplicates,
    required this.stale,
    required this.rejected,
    required this.pulled,
    required this.deferred,
    required this.finishedAt,
  });

  final int applied;
  final int duplicates;
  final int stale;
  final int rejected;
  final int pulled;

  /// Pages held back because a parent row had not arrived yet. They are
  /// retried on the next run; their cursors were not advanced.
  final int deferred;
  final DateTime finishedAt;

  int get conflicts => rejected;
  bool get changedAnything => applied + pulled > 0;
}

enum SyncPhase {
  /// No device token: cloud sync has not been connected.
  disabled,
  idle,
  syncing,
  offline,
  error,
}

/// The live state rendered by the sync badge and the cloud sync screen.
class SyncStatus {
  const SyncStatus({
    this.phase = SyncPhase.disabled,
    this.pending = 0,
    this.conflicts = 0,
    this.lastSyncedAt,
    this.message,
    this.failures = 0,
    this.enrolled = false,
  });

  final SyncPhase phase;
  final int pending;
  final int conflicts;
  final DateTime? lastSyncedAt;
  final String? message;
  final int failures;
  final bool enrolled;

  bool get isSyncing => phase == SyncPhase.syncing;
  bool get canSync => enrolled && phase != SyncPhase.syncing;
  bool get hasWork => pending > 0 || conflicts > 0;

  SyncStatus copyWith({
    SyncPhase? phase,
    int? pending,
    int? conflicts,
    DateTime? lastSyncedAt,
    String? message,
    int? failures,
    bool? enrolled,
    bool clearMessage = false,
  }) {
    return SyncStatus(
      phase: phase ?? this.phase,
      pending: pending ?? this.pending,
      conflicts: conflicts ?? this.conflicts,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      message: clearMessage ? null : (message ?? this.message),
      failures: failures ?? this.failures,
      enrolled: enrolled ?? this.enrolled,
    );
  }
}

/// Raised for any non-2xx sync response. The code and message come from the
/// API's single error envelope.
class SyncApiException implements Exception {
  const SyncApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.fields = const <String, String>{},
  });

  final int statusCode;
  final String code;
  final String message;
  final Map<String, String> fields;

  bool get isAuthFailure => statusCode == 401 || statusCode == 403;

  @override
  String toString() => message;
}
