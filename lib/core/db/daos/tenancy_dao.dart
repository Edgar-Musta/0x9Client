import 'dart:convert';

import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/tenancy_tables.dart';

part 'tenancy_dao.g.dart';

/// Local reads and writes for the business, its branches, staff and ledger.
@DriftAccessor(tables: [Tenants, Subscriptions, Branches, Users, ChartOfAccounts])
class TenancyDao extends DatabaseAccessor<AppDatabase> with _$TenancyDaoMixin {
  TenancyDao(super.db);

  Stream<Tenant?> watchTenant() {
    return (select(tenants)
          ..where((t) => t.deletedAt.isNull())
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<Tenant?> getTenant() {
    return (select(tenants)
          ..where((t) => t.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
  }

  Stream<Subscription?> watchSubscription() {
    return (select(subscriptions)
          ..where((s) => s.deletedAt.isNull())
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<Subscription?> getSubscription() {
    return (select(subscriptions)
          ..where((s) => s.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
  }

  /// The owner account, used to build the cloud enrollment request. Falls back
  /// to the first active user so an unusual role name can never dead-end
  /// enrollment.
  Future<AppUser?> getOwner() async {
    final owner = await (select(users)
          ..where((u) => u.deletedAt.isNull() & u.role.equals('owner'))
          ..orderBy([(u) => OrderingTerm.asc(u.createdAt)])
          ..limit(1))
        .getSingleOrNull();
    if (owner != null) return owner;
    return (select(users)
          ..where((u) => u.deletedAt.isNull())
          ..orderBy([(u) => OrderingTerm.asc(u.createdAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Stream<List<Branch>> watchBranches() {
    return (select(branches)
          ..where((b) => b.deletedAt.isNull())
          ..orderBy([
            (b) => OrderingTerm.desc(b.isMain),
            (b) => OrderingTerm.asc(b.name),
          ]))
        .watch();
  }

  Future<Branch?> getMainBranch() {
    return (select(branches)
          ..where((b) => b.deletedAt.isNull() & b.isMain.equals(true))
          ..limit(1))
        .getSingleOrNull();
  }

  Stream<List<AppUser>> watchUsers() {
    return (select(users)
          ..where((u) => u.deletedAt.isNull())
          ..orderBy([(u) => OrderingTerm.asc(u.name)]))
        .watch();
  }

  Stream<List<LedgerAccount>> watchAccounts() {
    return (select(chartOfAccounts)
          ..where((a) => a.deletedAt.isNull())
          ..orderBy([(a) => OrderingTerm.asc(a.code)]))
        .watch();
  }

  Future<void> updateProfile({
    required String tenantId,
    required String name,
    required String? tin,
    required String? phone,
    required String? email,
    required String? address,
  }) {
    return (update(tenants)..where((t) => t.id.equals(tenantId))).write(
      TenantsCompanion(
        name: Value(name),
        tin: Value(tin),
        phone: Value(phone),
        email: Value(email),
        address: Value(address),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  /// Merges [changes] into the tenant's JSON settings without dropping keys set
  /// by another screen. A null value removes the key.
  Future<void> mergeSettings(
    String tenantId,
    Map<String, Object?> changes,
  ) async {
    final tenant = await getTenant();
    if (tenant == null || tenant.id != tenantId) {
      throw StateError('That business no longer exists.');
    }
    final current = _decode(tenant.settings);
    for (final entry in changes.entries) {
      if (entry.value == null) {
        current.remove(entry.key);
      } else {
        current[entry.key] = entry.value;
      }
    }
    await (update(tenants)..where((t) => t.id.equals(tenantId))).write(
      TenantsCompanion(
        settings: Value(jsonEncode(current)),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  Future<void> mergeBranchSettings(
    String branchId,
    Map<String, Object?> changes,
  ) async {
    final branch = await (select(branches)
          ..where((b) => b.id.equals(branchId) & b.deletedAt.isNull()))
        .getSingleOrNull();
    if (branch == null) throw StateError('That branch no longer exists.');
    final current = _decode(branch.settings);
    for (final entry in changes.entries) {
      if (entry.value == null) {
        current.remove(entry.key);
      } else {
        current[entry.key] = entry.value;
      }
    }
    await (update(branches)..where((b) => b.id.equals(branchId))).write(
      BranchesCompanion(
        settings: Value(jsonEncode(current)),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  Future<AppUser?> getUser(String id) {
    return (select(users)
          ..where((u) => u.id.equals(id) & u.deletedAt.isNull()))
        .getSingleOrNull();
  }

  static Map<String, Object?> _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } on FormatException {
      // A hand-edited or truncated settings blob must not brick the app.
    }
    return <String, Object?>{};
  }
}
