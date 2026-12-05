import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../blueprints/blueprint_models.dart';
import '../db/app_database.dart';
import '../text/humanize.dart';

/// Overridden in `main()` with the real [AppDatabase] and catalog.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden.'),
);

final blueprintCatalogProvider = Provider<BlueprintCatalog>(
  (ref) => throw UnimplementedError(
    'blueprintCatalogProvider must be overridden with the loaded catalog.',
  ),
);

final currentTenantProvider = StreamProvider<Tenant?>(
  (ref) => ref.watch(databaseProvider).tenancyDao.watchTenant(),
);

final subscriptionProvider = StreamProvider<Subscription?>(
  (ref) => ref.watch(databaseProvider).tenancyDao.watchSubscription(),
);

final branchesProvider = StreamProvider<List<Branch>>(
  (ref) => ref.watch(databaseProvider).tenancyDao.watchBranches(),
);

final mainBranchProvider = Provider<Branch?>((ref) {
  final branches = ref.watch(branchesProvider).valueOrNull ?? const <Branch>[];
  for (final branch in branches) {
    if (branch.isMain) return branch;
  }
  return branches.isEmpty ? null : branches.first;
});

final staffProvider = StreamProvider<List<AppUser>>(
  (ref) => ref.watch(databaseProvider).tenancyDao.watchUsers(),
);

final ledgerAccountsProvider = StreamProvider<List<LedgerAccount>>(
  (ref) => ref.watch(databaseProvider).tenancyDao.watchAccounts(),
);

final terminologyProvider = StreamProvider<List<TerminologyOverride>>(
  (ref) => ref.watch(databaseProvider).metaDao.watchTerminology(),
);

/// The reactive vocabulary hook used by every screen. Until the local rows
/// have loaded it falls back to a humanized key, never a hardcoded label.
final termProvider = Provider.family<String, String>((ref, key) {
  final rows = ref.watch(terminologyProvider).valueOrNull;
  if (rows != null) {
    for (final row in rows) {
      if (row.termKey == key) return row.singular;
    }
  }
  return humanizeToken(key);
});

final termPluralProvider = Provider.family<String, String>((ref, key) {
  final rows = ref.watch(terminologyProvider).valueOrNull;
  if (rows != null) {
    for (final row in rows) {
      if (row.termKey == key) return row.plural;
    }
  }
  return '${humanizeToken(key)}s';
});

final customFieldsProvider =
    StreamProvider.family<List<CustomFieldDefinition>, String>((ref, entity) {
  return ref.watch(databaseProvider).metaDao.watchCustomFields(entity);
});

final allCustomFieldsProvider = StreamProvider<List<CustomFieldDefinition>>(
  (ref) => ref.watch(databaseProvider).metaDao.watchAllCustomFields(),
);

final workflowStagesProvider = StreamProvider<List<WorkflowStage>>(
  (ref) => ref.watch(databaseProvider).metaDao.watchStages(),
);

final documentTemplatesProvider = StreamProvider<List<DocumentTemplate>>(
  (ref) => ref.watch(databaseProvider).metaDao.watchTemplates(),
);

final paymentMethodsProvider = StreamProvider<List<PaymentMethod>>(
  (ref) => ref.watch(databaseProvider).metaDao.watchPaymentMethods(),
);

final priceTiersProvider = StreamProvider<List<PriceTier>>(
  (ref) => ref.watch(databaseProvider).metaDao.watchPriceTiers(),
);

final taxRulesProvider = StreamProvider<List<TaxRule>>(
  (ref) => ref.watch(databaseProvider).metaDao.watchTaxRules(),
);

/// Convenience for the template editor: the default layout for a kind, used
/// when a tenant creates an additional template.
final templateLayoutForKindProvider =
    Provider.family<Map<String, dynamic>?, String>((ref, kind) {
  final catalog = ref.watch(blueprintCatalogProvider);
  final tenant = ref.watch(currentTenantProvider).valueOrNull;
  if (tenant == null) return null;
  try {
    final definition = catalog.resolve(tenant.category);
    for (final template in definition.templates) {
      if (template.kind == kind) {
        return template.layout;
      }
    }
  } on FormatException {
    return null;
  }
  return null;
});

/// Resolves a category summary safely for display.
BlueprintCategory? categoryFor(Ref ref, String key) {
  final catalog = ref.watch(blueprintCatalogProvider);
  try {
    return catalog.categoryByKey(key);
  } on FormatException {
    return null;
  }
}
