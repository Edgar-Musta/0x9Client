import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero9pos/core/sync/sync_models.dart';
import 'package:zero9pos/core/sync/sync_registry.dart';
import 'package:zero9pos/core/sync/sync_values.dart';

void main() {
  group('sync registry', () {
    test('mirrors the server registry: 35 parent-first tables', () {
      expect(syncTables, hasLength(35));
      expect(syncTableNames.first, 'tenants');
      expect(syncTableNames.last, 'journal_entry_lines');

      final names = <String>{};
      for (final table in syncTables) {
        expect(names.add(table.name), isTrue, reason: table.name);
        expect(table.pullable, isTrue, reason: table.name);
        expect(table.columns, isNotEmpty, reason: table.name);
        expect(syncTableByName[table.name], same(table));
        for (final column in table.columns) {
          expect(
            syncReservedColumns.contains(column.name),
            isFalse,
            reason: '${table.name}.${column.name}',
          );
        }
      }
    });

    test('derived and sensitive tables carry the right flags', () {
      expect(syncTableByName['stock_balances']!.pushable, isFalse);
      expect(syncTableByName['stock_movements']!.stockLedger, isTrue);
      expect(
        syncTableByName['users']!.hidden,
        containsAll(<String>['password_hash', 'pin_hash']),
      );
    });
  });

  group('wire values', () {
    test('timestamps travel as RFC 3339 and are stored as epoch seconds', () {
      final value = DateTime.utc(2026, 12, 5, 9, 30);
      const column = SyncColumn('created_at', SyncColumnKind.timestamptz);

      expect(
        encodeSyncValue(column, value.millisecondsSinceEpoch ~/ 1000),
        '2026-12-05T09:30:00.000Z',
      );
      expect(
        decodeSyncValue(column, '2026-12-05T09:30:00.000Z'),
        value.millisecondsSinceEpoch ~/ 1000,
      );
    });

    test('booleans, money, quantities and JSON keep their exact shape', () {
      const boolColumn = SyncColumn('is_active', SyncColumnKind.boolean);
      const moneyColumn = SyncColumn('total', SyncColumnKind.bigint);
      const quantityColumn = SyncColumn('quantity', SyncColumnKind.numeric);
      const jsonColumn = SyncColumn('settings', SyncColumnKind.jsonb);

      expect(encodeSyncValue(boolColumn, 1), isTrue);
      expect(encodeSyncValue(boolColumn, 0), isFalse);
      expect(decodeSyncValue(boolColumn, true), 1);
      expect(decodeSyncValue(boolColumn, false), 0);

      expect(encodeSyncValue(moneyColumn, 150000), 150000);
      expect(decodeSyncValue(moneyColumn, 150000), 150000);

      expect(encodeSyncValue(quantityColumn, 2.5), 2.5);
      expect(decodeSyncValue(quantityColumn, 2.5), 2.5);

      expect(encodeSyncValue(jsonColumn, '{"a":1}'), '{"a":1}');
      expect(
        jsonDecode(decodeSyncValue(jsonColumn, <String, dynamic>{'a': 1})),
        <String, dynamic>{'a': 1},
      );
    });

    test('dates are calendar days, not instants', () {
      const column = SyncColumn('expiry_date', SyncColumnKind.date);
      expect(
        encodeSyncValue(column, DateTime.utc(2027, 1, 9, 23)),
        '2027-01-09',
      );
      expect(
        decodeSyncValue(column, '2027-01-09'),
        DateTime.utc(2027, 1, 9).millisecondsSinceEpoch ~/ 1000,
      );
    });
  });

  group('push record', () {
    test('only registry columns are sent and secrets never leave', () {
      final users = syncTableByName['users']!;
      final record = buildPushRecord(users, <String, dynamic>{
        'id': '0193a4b5-0000-7000-8000-000000000001',
        'revision': 3,
        'name': 'Amina',
        'email': 'amina@shop.ug',
        'branch_id': '0193a4b5-0000-7000-8000-000000000002',
        'password_hash': 'pbkdf2_sha256$...',
        'pin_hash': 'pbkdf2_sha256$...',
        'sync_status': 'pending',
      });

      expect(record, isNotNull);
      expect(record!['table'], 'users');
      expect(record['revision'], 3);
      expect(record['data'], <String, dynamic>{
        'name': 'Amina',
        'email': 'amina@shop.ug',
        'branch_id': '0193a4b5-0000-7000-8000-000000000002',
      });
    });

    test('a row without identity or revision is not pushed', () {
      final table = syncTableByName['customers']!;
      expect(buildPushRecord(table, <String, dynamic>{'id': 'x'}), isNull);
      expect(
        buildPushRecord(table, <String, dynamic>{
          'id': 'x',
          'revision': 1,
        }),
        isNotNull,
      );
    });
  });

  group('cursors and status', () {
    test('cursors round-trip through the query string', () {
      const cursor = SyncCursor(
        updatedAt: '2026-12-05T09:00:00.500Z',
        id: '0193a4b5-0000-7000-8000-000000000001',
      );
      final encoded = encodeCursors(<String, SyncCursor>{'orders': cursor});
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      final restored = SyncCursor.fromJson(decoded['orders']);

      expect(restored, isNotNull);
      expect(restored!.updatedAt, cursor.updatedAt);
      expect(restored.id, cursor.id);
      expect(SyncCursor.fromJson(<String, dynamic>{}), isNull);
    });

    test('push outcomes expose the server status vocabulary', () {
      const applied = PushRecordResult(
        table: 'orders',
        id: 'x',
        status: 'applied',
        revision: 2,
      );
      const stale = PushRecordResult(
        table: 'orders',
        id: 'x',
        status: 'stale',
        revision: 3,
      );

      expect(applied.isApplied, isTrue);
      expect(stale.isStale, isTrue);
      expect(stale.isApplied, isFalse);
    });

    test('status copyWith keeps unrelated fields', () {
      final status = SyncStatus(
        phase: SyncPhase.idle,
        pending: 4,
        lastSyncedAt: DateTime.utc(2026, 12, 5),
        enrolled: true,
      ).copyWith(phase: SyncPhase.syncing, clearMessage: true);

      expect(status.phase, SyncPhase.syncing);
      expect(status.pending, 4);
      expect(status.enrolled, isTrue);
      expect(status.lastSyncedAt, DateTime.utc(2026, 12, 5));
    });
  });
}
