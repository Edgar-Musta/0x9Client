import 'package:drift/drift.dart';

/// Local-only bookkeeping for the sync worker. Neither table is part of the
/// sync registry, so their rows never leave the device.
///
/// `sync_state` holds the device token, per-table pull cursors, the last sync
/// time and remembered conflict messages, keyed by a short string.
@DataClassName('SyncStateEntry')
class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}

/// A single row (`id = 1`) that suppresses local change triggers while the
/// sync worker is writing remote rows (or acknowledging a push). Without it,
/// applying a pulled row would immediately mark it pending again.
@DataClassName('SyncGuardRow')
class SyncGuard extends Table {
  IntColumn get id => integer()();
  BoolColumn get remoteApply => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}
