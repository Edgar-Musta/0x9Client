import 'package:drift/drift.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

/// Produces order numbers that are unique across every device of a tenant even
/// while offline.
///
/// PostgreSQL enforces `UNIQUE (tenant_id, order_number)`, so a plain sequence
/// would collide the moment two tills both created `S-0001`. Each installation
/// therefore stamps a four-character code derived from its first UUID v7 and
/// keeps its own monotonic sequence in the local-only `sync_state` table.
class OrderNumberService {
  OrderNumberService(this._db);

  final AppDatabase _db;

  static const String _installKey = 'install_code';
  static const String _sequenceKey = 'order_sequence';
  static const Uuid _uuid = Uuid();

  Future<String> next(String prefix) async {
    final install = await installCode();
    final sequence = await _nextSequence();
    final day = DateFormat('yyMMdd').format(DateTime.now());
    return '$prefix-$day-${sequence.toString().padLeft(4, '0')}-$install';
  }

  Future<String> installCode() async {
    final existing = await _read(_installKey);
    if (existing != null && existing.length >= 4) return existing;
    final raw = _uuid.v7().replaceAll('-', '');
    final code = raw.substring(raw.length - 4).toUpperCase();
    await _db.transaction(() async {
      final current = await _read(_installKey);
      if (current != null && current.length >= 4) return;
      await _db.into(_db.syncState).insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _installKey,
              value: code,
              updatedAt: DateTime.now().toUtc(),
            ),
          );
    });
    return (await _read(_installKey)) ?? code;
  }

  Future<int> _nextSequence() async {
    var result = 0;
    await _db.transaction(() async {
      final existing = await _read(_sequenceKey);
      result = (int.tryParse(existing ?? '') ?? 0) + 1;
      await _db.into(_db.syncState).insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _sequenceKey,
              value: result.toString(),
              updatedAt: DateTime.now().toUtc(),
            ),
          );
    });
    return result;
  }

  Future<String?> _read(String key) async {
    final row = await (_db.select(_db.syncState)
          ..where((state) => state.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }
}
