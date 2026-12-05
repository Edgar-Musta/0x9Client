import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../blueprints/blueprint_models.dart';
import '../app_database.dart';

/// A Ugandan SME chart of accounts, identical to the Go seed. System codes are
/// stable because payment methods reference them by code.
class LedgerSeed {
  const LedgerSeed(this.code, this.name, this.type);

  final String code;
  final String name;
  final String type;
}

const List<LedgerSeed> kDefaultAccounts = <LedgerSeed>[
  LedgerSeed('1000', 'Cash on Hand', 'asset'),
  LedgerSeed('1010', 'MTN Mobile Money', 'asset'),
  LedgerSeed('1011', 'Airtel Money', 'asset'),
  LedgerSeed('1020', 'Bank Account', 'asset'),
  LedgerSeed('1100', 'Accounts Receivable', 'asset'),
  LedgerSeed('1200', 'Inventory', 'asset'),
  LedgerSeed('1300', 'Input VAT Recoverable', 'asset'),
  LedgerSeed('2000', 'Accounts Payable', 'liability'),
  LedgerSeed('2100', 'VAT Payable', 'liability'),
  LedgerSeed('2200', 'Customer Loyalty Liability', 'liability'),
  LedgerSeed('3000', 'Owner\'s Equity', 'equity'),
  LedgerSeed('3100', 'Retained Earnings', 'equity'),
  LedgerSeed('4000', 'Sales Revenue', 'income'),
  LedgerSeed('4100', 'Other Income', 'income'),
  LedgerSeed('5000', 'Cost of Goods Sold', 'expense'),
  LedgerSeed('6000', 'Operating Expenses', 'expense'),
  LedgerSeed('6100', 'Rent', 'expense'),
  LedgerSeed('6200', 'Salaries and Wages', 'expense'),
  LedgerSeed('6300', 'Utilities', 'expense'),
  LedgerSeed('6400', 'Transport and Delivery', 'expense'),
  LedgerSeed('6500', 'Marketing and Advertising', 'expense'),
  LedgerSeed('6900', 'Miscellaneous Expense', 'expense'),
];

/// Writes a resolved blueprint into the five meta-engine tables.
class BlueprintSeeder {
  const BlueprintSeeder(this.db);

  final AppDatabase db;

  static const Uuid _uuid = Uuid();

  Future<void> seedLedger(String tenantId) async {
    final now = DateTime.now().toUtc();
    await db.batch((batch) {
      batch.insertAll(
        db.chartOfAccounts,
        kDefaultAccounts
            .map(
              (account) => ChartOfAccountsCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                code: account.code,
                name: account.name,
                accountType: account.type,
                isSystem: const Value(true),
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
    });
  }

  Future<void> seedDefinition({
    required String tenantId,
    required ResolvedBlueprint definition,
  }) async {
    final now = DateTime.now().toUtc();
    final sortedTerms = definition.terms.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final sortedStages = [...definition.workflow]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final sortedPayments = [...definition.payments]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final sortedFields = [...definition.customFields]
      ..sort((a, b) {
        final byEntity = a.entityType.compareTo(b.entityType);
        return byEntity != 0 ? byEntity : a.sortOrder.compareTo(b.sortOrder);
      });

    await db.batch((batch) {
      batch.insertAll(
        db.terminologyOverrides,
        sortedTerms
            .map(
              (entry) => TerminologyOverridesCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                termKey: entry.key,
                singular: entry.value.singular,
                plural: entry.value.plural,
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
      batch.insertAll(
        db.workflowStages,
        sortedStages
            .map(
              (stage) => WorkflowStagesCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                stageKey: stage.key,
                name: stage.name,
                color: Value(stage.color),
                sortOrder: Value(stage.sortOrder),
                triggers: Value(jsonEncode(stage.triggers)),
                isInitial: Value(stage.isInitial),
                isTerminalPaid: Value(stage.isTerminalPaid),
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
      batch.insertAll(
        db.paymentMethods,
        sortedPayments
            .map(
              (payment) => PaymentMethodsCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                code: payment.code,
                name: payment.name,
                methodType: payment.type,
                requiresReference: Value(payment.requiresReference),
                ledgerAccountCode: payment.ledgerAccountCode,
                icon: Value(payment.icon),
                sortOrder: Value(payment.sortOrder),
                isActive: Value(payment.isActive),
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
      batch.insertAll(
        db.taxRules,
        definition.taxes
            .map(
              (tax) => TaxRulesCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                code: tax.code,
                name: tax.name,
                ratePercent: Value(tax.ratePercent),
                isInclusive: Value(tax.isInclusive),
                efrisCode: Value(tax.efrisCode),
                isDefault: Value(tax.isDefault),
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
      batch.insertAll(
        db.priceTiers,
        definition.priceTiers
            .map(
              (tier) => PriceTiersCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                code: tier.code,
                name: tier.name,
                sortOrder: Value(tier.sortOrder),
                isDefault: Value(tier.isDefault),
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
      batch.insertAll(
        db.customFieldDefinitions,
        sortedFields
            .map(
              (field) => CustomFieldDefinitionsCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                entityType: field.entityType,
                fieldKey: field.fieldKey,
                label: field.label,
                dataType: field.dataType,
                options: Value(jsonEncode(field.options)),
                isRequired: Value(field.isRequired),
                showInPosGrid: Value(field.showInPosGrid),
                showOnReceipt: Value(field.showOnReceipt),
                showOnInvoice: Value(field.showOnInvoice),
                showInReports: Value(field.showInReports),
                sortOrder: Value(field.sortOrder),
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
      batch.insertAll(
        db.documentTemplates,
        definition.templates
            .map(
              (template) => DocumentTemplatesCompanion.insert(
                id: _uuid.v7(),
                tenantId: tenantId,
                kind: template.kind,
                name: template.name,
                paperSize: Value(template.paperSize),
                layout: Value(jsonEncode(template.layout)),
                isDefault: Value(template.isDefault),
                createdAt: now,
                updatedAt: now,
              ),
            )
            .toList(growable: false),
      );
    });
  }

  /// Replaces vocabulary with the industry defaults while keeping custom keys
  /// the tenant added themselves.
  Future<void> resetTerminology({
    required String tenantId,
    required ResolvedBlueprint definition,
  }) async {
    await db.transaction(() async {
      final existing = await db.metaDao.getTerminology();
      final byKey = <String, TerminologyOverride>{
        for (final row in existing) row.termKey: row,
      };
      final now = DateTime.now().toUtc();
      for (final entry in definition.terms.entries) {
        final current = byKey[entry.key];
        if (current == null) {
          await db.into(db.terminologyOverrides).insert(
                TerminologyOverridesCompanion.insert(
                  id: _uuid.v7(),
                  tenantId: tenantId,
                  termKey: entry.key,
                  singular: entry.value.singular,
                  plural: entry.value.plural,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          continue;
        }
        await (db.update(db.terminologyOverrides)
              ..where((t) => t.id.equals(current.id)))
            .write(
          TerminologyOverridesCompanion(
            singular: Value(entry.value.singular),
            plural: Value(entry.value.plural),
            deletedAt: const Value(null),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }
}
