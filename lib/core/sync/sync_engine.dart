/// The offline-first sync worker.
///
/// Responsibilities, in order:
///
///  1. **Push** every pending row, parent-first, in batches of at most 500.
///     The server resolves conflicts by revision: applied, duplicate, stale or
///     invalid. Canonical rows returned for duplicate/stale are written back
///     when they are at least as new as the local row.
///  2. **Pull** per-table deltas for every pullable table, applying a whole
///     page inside one SQLite transaction. A row whose foreign key cannot be
///     satisfied yet is rolled back to its savepoint and the table's cursor is
///     not advanced, so the next run retries it.
///
/// All writes performed by this worker run with `sync_guard.remote_apply = 1`,
/// which suppresses the `trg_*_sync_update` triggers. Without that flag an
/// applied remote row would immediately be marked pending again.
library;

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../db/app_database.dart';
import 'sync_api.dart';
import 'sync_models.dart';
import 'sync_registry.dart';
import 'sync_values.dart';

/// `stock_balances` is derived on the server and its rows carry server-created
/// ids, unlike every other table where the device owns the UUID. Pulling a
/// balance for a bucket the device already has must adopt the server id.
const String _stockBalances = 'stock_balances';

const String _stateToken = 'device_token';
const String _stateDeviceId = 'device_id';
const String _stateDeviceName = 'device_name';
const String _stateTenantId = 'tenant_id';
const String _stateTenantName = 'tenant_name';
const String _stateEnrolledAt = 'enrolled_at';
const String _stateLastSyncedAt = 'last_synced_at';

class SyncEngine {
  SyncEngine({required AppDatabase db, required SyncApi api})
      : _db = db,
        _api = api;

  final AppDatabase _db;
  final SyncApi _api;

  String get apiBaseUrl => _api.baseUrl;

  // ───────────────────────────────────────────────────────────────────────────
  // enrollment
  // ───────────────────────────────────────────────────────────────────────────

  Future<String?> deviceToken() => _readState(_stateToken);

  Future<String?> deviceName() => _readState(_stateDeviceName);

  Future<String?> tenantName() => _readState(_stateTenantName);

  Future<bool> isEnrolled() async => (await deviceToken()) != null;

  /// Connects this device to the cloud. When the business was created offline,
  /// the local UUIDs are sent along so the server preserves every foreign key.
  /// The password proves ownership; the device token is what sync uses.
  Future<EnrolledDevice> enroll({
    required String email,
    required String password,
    required String deviceName,
    required String platform,
  }) async {
    final tenant = await _db.tenancyDao.getTenant();
    final branch = await _db.tenancyDao.getMainBranch();
    final owner = await _db.tenancyDao.getOwner();
    final subscription = await _db.tenancyDao.getSubscription();

    final payload = <String, dynamic>{
      'device_name': deviceName,
      'platform': platform,
      'owner_email': email.trim(),
      'owner_password': password,
      if (tenant != null) ...<String, dynamic>{
        'tenant_id': tenant.id,
        'business_name': tenant.name,
        'category': tenant.category,
        'phone': tenant.phone ?? '',
        'address': tenant.address ?? '',
        'tin': tenant.tin ?? '',
      },
      if (branch != null) ...<String, dynamic>{
        'branch_id': branch.id,
        'branch_name': branch.name,
      },
      if (owner != null) ...<String, dynamic>{
        'user_id': owner.id,
        'owner_name': owner.name,
      },
      if (subscription != null) 'subscription_id': subscription.id,
    };

    final device = await _api.enroll(payload);
    await _db.transaction(() async {
      // A fresh enrollment must not inherit another tenant's pull positions.
      await _db.customStatement(
        "DELETE FROM sync_state WHERE key LIKE 'cursor:%'",
      );
      await _writeState(_stateToken, device.token);
      await _writeState(_stateDeviceId, device.deviceId);
      await _writeState(_stateDeviceName, deviceName.trim());
      await _writeState(_stateTenantId, device.tenantId);
      if (device.tenantName != null && device.tenantName!.isNotEmpty) {
        await _writeState(_stateTenantName, device.tenantName!);
      }
      await _writeState(_stateEnrolledAt, DateTime.now().toUtc().toIso8601String());
    });
    return device;
  }

  /// Forgets the token but keeps all business data. Reconnecting enrolls again
  /// and performs a full pull.
  Future<void> disconnect() async {
    await _db.customStatement(
      'DELETE FROM sync_state WHERE key IN (?, ?, ?, ?, ?, ?, ?)',
      [
        Variable<Object>(_stateToken),
        Variable<Object>(_stateDeviceId),
        Variable<Object>(_stateDeviceName),
        Variable<Object>(_stateTenantId),
        Variable<Object>(_stateTenantName),
        Variable<Object>(_stateEnrolledAt),
        Variable<Object>(_stateLastSyncedAt),
      ],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // status
  // ───────────────────────────────────────────────────────────────────────────

  Future<SyncStatus> loadStatus() async {
    final token = await deviceToken();
    final counts = await _counts();
    final last = await _readState(_stateLastSyncedAt);
    final message = await latestConflictMessage();
    return SyncStatus(
      phase: token == null ? SyncPhase.disabled : SyncPhase.idle,
      pending: counts.pending,
      conflicts: counts.conflicts,
      lastSyncedAt: last == null ? null : DateTime.tryParse(last),
      message: message,
      enrolled: token != null,
    );
  }

  Future<String?> latestConflictMessage() async {
    final row = await _db.customSelect(
      "SELECT value FROM sync_state WHERE key LIKE 'conflict:%' "
      'ORDER BY updated_at DESC LIMIT 1',
    ).getSingleOrNull();
    return row?.data['value'] as String?;
  }

  /// Returns every row that has been rejected, back to `pending`, and clears
  /// the remembered messages. The worker does not bump revisions here: the
  /// record is retried exactly as the user saved it.
  Future<int> retryConflicts() async {
    var total = 0;
    await _db.transaction(() async {
      await _guarded(() async {
        for (final table in syncTables) {
          if (!table.pushable) continue;
          final row = await _db.customSelect(
            'SELECT COUNT(*) AS n FROM ${table.name} '
            "WHERE sync_status = 'conflict'",
          ).getSingle();
          total += _asInt(row.data['n']) ?? 0;
          await _db.customStatement(
            'UPDATE ${table.name} SET sync_status = ? WHERE sync_status = ?',
            [Variable<Object>('pending'), Variable<Object>('conflict')],
          );
        }
      });
    });
    await _db.customStatement(
      "DELETE FROM sync_state WHERE key LIKE 'conflict:%'",
    );
    return total;
  }

  // ───────────────────────────────────────────────────────────────────────────
  // run
  // ───────────────────────────────────────────────────────────────────────────

  Future<SyncRunResult> run({
    int maxPushBatches = 10,
    int maxPullPages = 20,
    int pushBatchSize = maxPushRecords,
  }) async {
    final token = await deviceToken();
    if (token == null) {
      throw const SyncApiException(
        statusCode: 401,
        code: 'not_enrolled',
        message: 'Connect cloud sync before syncing.',
      );
    }

    var applied = 0;
    var duplicates = 0;
    var stale = 0;
    var rejected = 0;
    var pulled = 0;
    var deferred = 0;

    for (var batch = 0; batch < maxPushBatches; batch++) {
      final records = await _collectPending(pushBatchSize);
      if (records.isEmpty) break;
      final outcome = await _api.push(token: token, records: records);
      final counts = await _applyPushOutcome(outcome);
      applied += counts.applied;
      duplicates += counts.duplicates;
      stale += counts.stale;
      rejected += counts.rejected;
      if (outcome.results.isEmpty) break;
    }

    var cursors = await _loadCursors();
    for (var page = 0; page < maxPullPages; page++) {
      final outcome = await _api.pull(token: token, cursors: cursors);
      final result = await _applyPull(outcome, cursors);
      pulled += result.applied;
      deferred += result.deferred;
      cursors = result.cursors;
      if (!outcome.hasMore) break;
      // A page that only deferred rows cannot make progress until the parents
      // exist; stop rather than re-fetching the identical page.
      if (result.applied == 0 && result.deferred > 0) break;
    }

    final finishedAt = DateTime.now().toUtc();
    await _writeState(_stateLastSyncedAt, finishedAt.toIso8601String());

    return SyncRunResult(
      applied: applied,
      duplicates: duplicates,
      stale: stale,
      rejected: rejected,
      pulled: pulled,
      deferred: deferred,
      finishedAt: finishedAt,
    );
  }

  /// Parent-first collection, bounded so one push request never exceeds the
  /// server's 500-record limit.
  Future<List<Map<String, dynamic>>> _collectPending(int limit) async {
    final records = <Map<String, dynamic>>[];
    for (final table in syncTables) {
      if (!table.pushable) continue;
      final remaining = limit - records.length;
      if (remaining <= 0) break;
      final rows = await _db.customSelect(
        'SELECT * FROM ${table.name} WHERE sync_status = ? '
        'ORDER BY created_at, id LIMIT ?',
        variables: [Variable<Object>('pending'), Variable<Object>(remaining)],
      ).get();
      for (final row in rows) {
        final record = buildPushRecord(table, row.data);
        if (record != null) records.add(record);
      }
    }
    return records;
  }

  Future<_PushCounts> _applyPushOutcome(PushOutcome outcome) {
    return _db.transaction<_PushCounts>(() {
      return _guarded(() async {
        for (final result in outcome.results) {
          final table = syncTableByName[result.table];
          if (table == null || !table.pushable) continue;

          if (result.isInvalid) {
            await _markConflict(
              table,
              result.id,
              result.message ?? 'This record could not be synced.',
            );
            continue;
          }
          if (result.isApplied) {
            await _markSynced(table, result.id, result.revision);
            continue;
          }

          // duplicate and stale both carry the canonical server row.
          final canonical = result.record;
          if (canonical != null) {
            final written = await _writeRemoteRow(table, canonical);
            if (!written) {
              await _markConflict(
                table,
                result.id,
                'The server has a newer version of this record that this '
                'device could not apply.',
              );
            }
            continue;
          }
          if (result.isDuplicate) {
            await _markSynced(table, result.id, result.revision);
          }
        }
        return _PushCounts(
          applied: outcome.applied,
          duplicates: outcome.duplicates,
          stale: outcome.stale,
          rejected: outcome.rejected,
        );
      });
    });
  }

  Future<void> _markSynced(SyncTable table, String id, int revision) async {
    await _db.customStatement(
      'UPDATE ${table.name} SET sync_status = ? '
      'WHERE id = ? AND revision <= ?',
      [
        Variable<Object>('synced'),
        Variable<Object>(id),
        Variable<Object>(revision),
      ],
    );
    await _clearConflictMessage(table, id);
  }

  Future<void> _markConflict(SyncTable table, String id, String message) async {
    await _db.customStatement(
      'UPDATE ${table.name} SET sync_status = ? WHERE id = ?',
      [Variable<Object>('conflict'), Variable<Object>(id)],
    );
    await _writeState('conflict:${table.name}:$id', message);
  }

  Future<void> _clearConflictMessage(SyncTable table, String id) {
    return _db.customStatement(
      'DELETE FROM sync_state WHERE key = ?',
      [Variable<Object>('conflict:${table.name}:$id')],
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // pull
  // ───────────────────────────────────────────────────────────────────────────

  Future<_PullPage> _applyPull(
    PullOutcome outcome,
    Map<String, SyncCursor> current,
  ) async {
    var applied = 0;
    var deferred = 0;
    final next = Map<String, SyncCursor>.of(outcome.cursors);

    await _db.transaction(() async {
      await _guarded(() async {
        // Parent-first: a child row can only satisfy its foreign keys after
        // its parent has been written in this same transaction.
        for (final table in syncTables) {
          if (!table.pullable) continue;
          var complete = true;

          final rows = outcome.changes[table.name];
          if (rows != null) {
            for (final row in rows) {
              if (await _writeRemoteRow(table, row)) {
                applied++;
              } else {
                deferred++;
                complete = false;
              }
            }
          }

          final cursor = outcome.cursors[table.name];
          if (cursor == null || cursor.isEmpty) continue;
          if (!complete) {
            // Keep the last durable position so the deferred rows come back.
            final previous = current[table.name];
            if (previous == null) {
              next.remove(table.name);
            } else {
              next[table.name] = previous;
            }
            continue;
          }
          await _writeState('cursor:${table.name}', jsonEncode(cursor.toJson()));
        }
      });
    });

    return _PullPage(applied: applied, deferred: deferred, cursors: next);
  }

  /// Writes one server row. Returns false when the row could not be applied
  /// (usually a missing parent); the caller then holds the cursor back.
  Future<bool> _writeRemoteRow(SyncTable table, Map<String, dynamic> row) async {
    final id = row['id'];
    if (id is! String || id.isEmpty) return false;
    final incoming = _asInt(row['revision']);
    if (incoming == null || incoming < 1) return false;

    try {
      await _db.customStatement('SAVEPOINT sync_row');
      var local = await _localRevision(table.name, id);
      if (local == null && table.name == _stockBalances) {
        local = await _adoptBalanceId(row, id);
      }
      if (local != null && local > incoming) {
        // The device has unsynced edits newer than what was pulled. Leave
        // them pending; the next push carries them to the server.
        await _db.customStatement('RELEASE sync_row');
        return true;
      }

      final values = <String, dynamic>{};
      for (final column in table.columns) {
        if (!row.containsKey(column.name)) continue;
        values[column.name] = decodeSyncValue(column, row[column.name]);
      }
      final updatedSeconds = asEpochSeconds(row['updated_at']) ?? _nowSeconds();
      final tenant = row['tenant_id'];

      if (local == null) {
        final names = <String>['id'];
        final marks = <String>['?'];
        final args = <Variable<Object>>[Variable<Object>(id)];
        if (tenant is String) {
          names.add('tenant_id');
          marks.add('?');
          args.add(Variable<Object>(tenant));
        }
        for (final entry in values.entries) {
          names.add(entry.key);
          marks.add('?');
          args.add(Variable<Object>(entry.value));
        }
        names.addAll(<String>['updated_at', 'sync_status', 'revision']);
        marks.addAll(<String>['?', "'synced'", '?']);
        args.add(Variable<Object>(updatedSeconds));
        args.add(Variable<Object>(incoming));
        await _db.customStatement(
          'INSERT INTO ${table.name} (${names.join(', ')}) '
          'VALUES (${marks.join(', ')})',
          args,
        );
      } else {
        final sets = <String>[];
        final args = <Variable<Object>>[];
        for (final entry in values.entries) {
          sets.add('${entry.key} = ?');
          args.add(Variable<Object>(entry.value));
        }
        sets.addAll(<String>['updated_at = ?', "sync_status = 'synced'", 'revision = ?']);
        args.add(Variable<Object>(updatedSeconds));
        args.add(Variable<Object>(incoming));
        args.add(Variable<Object>(id));
        await _db.customStatement(
          'UPDATE ${table.name} SET ${sets.join(', ')} WHERE id = ?',
          args,
        );
      }

      await _db.customStatement('RELEASE sync_row');
      await _clearConflictMessage(table, id);
      return true;
    } catch (error) {
      try {
        await _db.customStatement('ROLLBACK TO sync_row');
        await _db.customStatement('RELEASE sync_row');
      } catch (_) {
        // The enclosing transaction will roll back; nothing else to do.
      }
      debugPrint('sync: ${table.name} row held back: $error');
      return false;
    }
  }

  Future<int?> _localRevision(String table, String id) async {
    final row = await _db.customSelect(
      'SELECT revision FROM $table WHERE id = ?',
      variables: [Variable<Object>(id)],
    ).getSingleOrNull();
    return row == null ? null : _asInt(row.data['revision']);
  }

  /// The server creates the id for a stock balance when a movement first
  /// touches a bucket. If the device already has that bucket under its own
  /// id, adopt the server id instead of violating the unique bucket index.
  Future<int?> _adoptBalanceId(Map<String, dynamic> row, String incomingId) async {
    final tenant = row['tenant_id'];
    final branch = row['branch_id'];
    final product = row['product_id'];
    final location = row['location'];
    if (tenant is! String ||
        branch is! String ||
        product is! String ||
        location is! String) {
      return null;
    }
    if (row['deleted_at'] != null) return null;

    final twin = await _db.customSelect(
      'SELECT id, revision FROM $_stockBalances '
      'WHERE tenant_id = ? AND branch_id = ? AND product_id = ? '
      "AND COALESCE(variant_id, '') = COALESCE(?, '') "
      "AND COALESCE(batch_id, '') = COALESCE(?, '') "
      'AND location = ? AND deleted_at IS NULL AND id <> ? '
      'LIMIT 1',
      variables: [
        Variable<Object>(tenant),
        Variable<Object>(branch),
        Variable<Object>(product),
        Variable<Object>(row['variant_id']),
        Variable<Object>(row['batch_id']),
        Variable<Object>(location),
        Variable<Object>(incomingId),
      ],
    ).getSingleOrNull();
    if (twin == null) return null;

    final twinId = twin.data['id'] as String;
    await _db.customStatement(
      'UPDATE $_stockBalances SET id = ? WHERE id = ?',
      [Variable<Object>(incomingId), Variable<Object>(twinId)],
    );
    return _asInt(twin.data['revision']);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // state helpers
  // ───────────────────────────────────────────────────────────────────────────

  Future<Map<String, SyncCursor>> _loadCursors() async {
    final rows = await _db.customSelect(
      "SELECT key, value FROM sync_state WHERE key LIKE 'cursor:%'",
    ).get();
    final cursors = <String, SyncCursor>{};
    for (final row in rows) {
      final key = row.data['key'] as String;
      final cursor = SyncCursor.fromJson(_tryDecode(row.data['value']));
      if (cursor != null) {
        cursors[key.substring('cursor:'.length)] = cursor;
      }
    }
    return cursors;
  }

  Future<_SyncCounts> _counts() async {
    final pending = <String>[];
    for (final table in syncTables) {
      if (!table.pushable) continue;
      pending.add(
        "SELECT COUNT(*) FROM ${table.name} WHERE sync_status = 'pending'",
      );
    }
    final conflict = <String>[
      for (final table in syncTables)
        if (table.pushable)
          "SELECT COUNT(*) FROM ${table.name} WHERE sync_status = 'conflict'",
    ];
    final row = await _db.customSelect(
      'SELECT (${pending.join(' + ')}) AS p, '
      '(${conflict.join(' + ')}) AS c',
    ).getSingle();
    return _SyncCounts(
      pending: _asInt(row.data['p']) ?? 0,
      conflicts: _asInt(row.data['c']) ?? 0,
    );
  }

  /// Runs [action] with the change triggers suppressed. Must be called inside
  /// a transaction: the flag and the writes commit or roll back together.
  Future<T> _guarded<T>(Future<T> Function() action) async {
    await _db.customStatement(
      'UPDATE sync_guard SET remote_apply = 1 WHERE id = 1',
    );
    try {
      return await action();
    } finally {
      await _db.customStatement(
        'UPDATE sync_guard SET remote_apply = 0 WHERE id = 1',
      );
    }
  }

  Future<String?> _readState(String key) async {
    final row = await _db.customSelect(
      'SELECT value FROM sync_state WHERE key = ?',
      variables: [Variable<Object>(key)],
    ).getSingleOrNull();
    return row?.data['value'] as String?;
  }

  Future<void> _writeState(String key, String value) {
    return _db.customStatement(
      'INSERT INTO sync_state (key, value, updated_at) VALUES (?, ?, ?) '
      'ON CONFLICT(key) DO UPDATE SET '
      'value = excluded.value, updated_at = excluded.updated_at',
      [
        Variable<Object>(key),
        Variable<Object>(value),
        Variable<Object>(_nowSeconds()),
      ],
    );
  }
}

class _SyncCounts {
  const _SyncCounts({required this.pending, required this.conflicts});

  final int pending;
  final int conflicts;
}

class _PushCounts {
  const _PushCounts({
    required this.applied,
    required this.duplicates,
    required this.stale,
    required this.rejected,
  });

  final int applied;
  final int duplicates;
  final int stale;
  final int rejected;
}

class _PullPage {
  const _PullPage({
    required this.applied,
    required this.deferred,
    required this.cursors,
  });

  final int applied;
  final int deferred;
  final Map<String, SyncCursor> cursors;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

int _nowSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

Object? _tryDecode(Object? value) {
  if (value is! String) return value;
  try {
    return jsonDecode(value);
  } on FormatException {
    return null;
  }
}
