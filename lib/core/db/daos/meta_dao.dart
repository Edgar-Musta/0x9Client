import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../app_database.dart';
import '../tables/meta_tables.dart';

part 'meta_dao.g.dart';

/// Reads and writes for the five meta-engines. The DAO enforces the
/// invariants the database triggers enforce on PostgreSQL: one initial
/// workflow stage, one terminal paid stage, one default per template kind,
/// price tier and tax rule.
@DriftAccessor(tables: [
  CustomFieldDefinitions,
  TerminologyOverrides,
  WorkflowStages,
  DocumentTemplates,
  PaymentMethods,
  PriceTiers,
  TaxRules,
])
class MetaDao extends DatabaseAccessor<AppDatabase> with _$MetaDaoMixin {
  MetaDao(super.db);

  static const _uuid = Uuid();

  // ---------------------------------------------------------------- terminology

  Stream<List<TerminologyOverride>> watchTerminology() {
    return (select(terminologyOverrides)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.termKey)]))
        .watch();
  }

  Future<List<TerminologyOverride>> getTerminology() {
    return (select(terminologyOverrides)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.termKey)]))
        .get();
  }

  Future<void> updateTerminology({
    required String id,
    required String singular,
    required String plural,
  }) {
    final trimmedSingular = singular.trim();
    final trimmedPlural = plural.trim();
    if (trimmedSingular.isEmpty || trimmedPlural.isEmpty) {
      throw ArgumentError('A term needs both a singular and a plural label.');
    }
    return (update(terminologyOverrides)..where((t) => t.id.equals(id))).write(
      TerminologyOverridesCompanion(
        singular: Value(trimmedSingular),
        plural: Value(trimmedPlural),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  // -------------------------------------------------------------- custom fields

  Stream<List<CustomFieldDefinition>> watchCustomFields(String entityType) {
    return (select(customFieldDefinitions)
          ..where((f) => f.entityType.equals(entityType) & f.deletedAt.isNull())
          ..orderBy([
            (f) => OrderingTerm.asc(f.sortOrder),
            (f) => OrderingTerm.asc(f.label),
          ]))
        .watch();
  }

  Stream<List<CustomFieldDefinition>> watchAllCustomFields() {
    return (select(customFieldDefinitions)
          ..where((f) => f.deletedAt.isNull())
          ..orderBy([
            (f) => OrderingTerm.asc(f.entityType),
            (f) => OrderingTerm.asc(f.sortOrder),
            (f) => OrderingTerm.asc(f.label),
          ]))
        .watch();
  }

  Future<void> saveCustomField({
    String? id,
    required String tenantId,
    required String entityType,
    required String fieldKey,
    required String label,
    required String dataType,
    required List<String> options,
    required bool isRequired,
    required bool showInPosGrid,
    required bool showOnReceipt,
    required bool showOnInvoice,
    required bool showInReports,
    required String? defaultValue,
    required int sortOrder,
  }) async {
    final trimmedLabel = label.trim();
    final trimmedKey = fieldKey.trim();
    if (trimmedLabel.isEmpty) {
      throw ArgumentError('Give the field a label.');
    }
    if (trimmedKey.isEmpty) {
      throw ArgumentError('Give the field a key.');
    }
    if (dataType == 'dropdown' && options.isEmpty) {
      throw ArgumentError('A dropdown field needs at least one option.');
    }

    final now = DateTime.now().toUtc();
    final encodedOptions = jsonEncode(options);
    final encodedDefault = (defaultValue == null || defaultValue.trim().isEmpty)
        ? null
        : defaultValue.trim();

    if (id == null) {
      await into(customFieldDefinitions).insert(
        CustomFieldDefinitionsCompanion.insert(
          id: _uuid.v7(),
          tenantId: tenantId,
          entityType: entityType,
          fieldKey: trimmedKey,
          label: trimmedLabel,
          dataType: dataType,
          options: Value(encodedOptions),
          isRequired: Value(isRequired),
          showInPosGrid: Value(showInPosGrid),
          showOnReceipt: Value(showOnReceipt),
          showOnInvoice: Value(showOnInvoice),
          showInReports: Value(showInReports),
          defaultValue: Value(encodedDefault),
          sortOrder: Value(sortOrder),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return;
    }

    await (update(customFieldDefinitions)..where((f) => f.id.equals(id))).write(
      CustomFieldDefinitionsCompanion(
        label: Value(trimmedLabel),
        dataType: Value(dataType),
        options: Value(encodedOptions),
        isRequired: Value(isRequired),
        showInPosGrid: Value(showInPosGrid),
        showOnReceipt: Value(showOnReceipt),
        showOnInvoice: Value(showOnInvoice),
        showInReports: Value(showInReports),
        defaultValue: Value(encodedDefault),
        sortOrder: Value(sortOrder),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> deleteCustomField(String id) {
    final now = DateTime.now().toUtc();
    return (update(customFieldDefinitions)..where((f) => f.id.equals(id))).write(
      CustomFieldDefinitionsCompanion(
        deletedAt: Value(now),
        isActive: const Value(false),
        updatedAt: Value(now),
      ),
    );
  }

  // ------------------------------------------------------------- workflow stages

  Stream<List<WorkflowStage>> watchStages() {
    return (select(workflowStages)
          ..where((s) => s.deletedAt.isNull())
          ..orderBy([
            (s) => OrderingTerm.asc(s.sortOrder),
            (s) => OrderingTerm.asc(s.name),
          ]))
        .watch();
  }

  Future<List<WorkflowStage>> getStages() {
    return (select(workflowStages)
          ..where((s) => s.deletedAt.isNull())
          ..orderBy([
            (s) => OrderingTerm.asc(s.sortOrder),
            (s) => OrderingTerm.asc(s.name),
          ]))
        .get();
  }

  Future<void> saveStage({
    String? id,
    required String tenantId,
    required String stageKey,
    required String name,
    required String color,
    required Map<String, dynamic> triggers,
    required bool isInitial,
    required bool isTerminalPaid,
  }) {
    final trimmedName = name.trim();
    final trimmedKey = stageKey.trim();
    if (trimmedName.isEmpty || trimmedKey.isEmpty) {
      throw ArgumentError('A stage needs a name and a key.');
    }

    return transaction(() async {
      final now = DateTime.now().toUtc();
      final excludeSelf = id == null
          ? const Constant<bool>(true)
          : workflowStages.id.equals(id).not();

      if (isInitial) {
        await (update(workflowStages)
              ..where((s) =>
                  s.tenantId.equals(tenantId) &
                  s.deletedAt.isNull() &
                  s.isInitial.equals(true) &
                  excludeSelf))
            .write(const WorkflowStagesCompanion(isInitial: Value(false)));
      }
      if (isTerminalPaid) {
        await (update(workflowStages)
              ..where((s) =>
                  s.tenantId.equals(tenantId) &
                  s.deletedAt.isNull() &
                  s.isTerminalPaid.equals(true) &
                  excludeSelf))
            .write(const WorkflowStagesCompanion(isTerminalPaid: Value(false)));
      }

      if (id == null) {
        final existing = await getStages();
        final nextOrder = existing.isEmpty
            ? 0
            : existing
                    .map((s) => s.sortOrder)
                    .reduce((a, b) => a > b ? a : b) +
                1;
        await into(workflowStages).insert(
          WorkflowStagesCompanion.insert(
            id: _uuid.v7(),
            tenantId: tenantId,
            stageKey: trimmedKey,
            name: trimmedName,
            color: Value(color),
            sortOrder: Value(nextOrder),
            triggers: Value(jsonEncode(triggers)),
            isInitial: Value(isInitial),
            isTerminalPaid: Value(isTerminalPaid),
            createdAt: now,
            updatedAt: now,
          ),
        );
      } else {
        await (update(workflowStages)..where((s) => s.id.equals(id))).write(
          WorkflowStagesCompanion(
            name: Value(trimmedName),
            color: Value(color),
            triggers: Value(jsonEncode(triggers)),
            isInitial: Value(isInitial),
            isTerminalPaid: Value(isTerminalPaid),
            updatedAt: Value(now),
          ),
        );
      }

      final active = await getStages();
      if (!active.any((s) => s.isInitial)) {
        throw StateError('One stage must be the starting stage.');
      }
      if (!active.any((s) => s.isTerminalPaid)) {
        throw StateError('One stage must mark the order as paid.');
      }
    });
  }

  Future<void> deleteStage(String id) {
    return transaction(() async {
      final stage = await (select(workflowStages)
            ..where((s) => s.id.equals(id) & s.deletedAt.isNull()))
          .getSingleOrNull();
      if (stage == null) return;
      if (stage.isInitial) {
        throw StateError('Choose another starting stage first.');
      }
      if (stage.isTerminalPaid) {
        throw StateError('Choose another paid stage first.');
      }
      final active = await getStages();
      if (active.length <= 1) {
        throw StateError('A pipeline needs at least one stage.');
      }
      final now = DateTime.now().toUtc();
      await (update(workflowStages)..where((s) => s.id.equals(id))).write(
        WorkflowStagesCompanion(
          deletedAt: Value(now),
          isActive: const Value(false),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<void> moveStage({required String id, required int direction}) {
    return transaction(() async {
      final stages = await getStages();
      final index = stages.indexWhere((s) => s.id == id);
      final target = index + direction;
      if (index < 0 || target < 0 || target >= stages.length) return;

      final current = stages[index];
      final neighbour = stages[target];
      final now = DateTime.now().toUtc();
      await (update(workflowStages)
            ..where((s) => s.id.equals(current.id)))
          .write(WorkflowStagesCompanion(
        sortOrder: Value(neighbour.sortOrder == current.sortOrder
            ? target
            : neighbour.sortOrder),
        updatedAt: Value(now),
      ));
      await (update(workflowStages)
            ..where((s) => s.id.equals(neighbour.id)))
          .write(WorkflowStagesCompanion(
        sortOrder: Value(neighbour.sortOrder == current.sortOrder
            ? index
            : current.sortOrder),
        updatedAt: Value(now),
      ));
    });
  }

  // ----------------------------------------------------------- document templates

  Stream<List<DocumentTemplate>> watchTemplates() {
    return (select(documentTemplates)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.kind),
            (t) => OrderingTerm.desc(t.isDefault),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch();
  }

  Future<DocumentTemplate?> getTemplate(String id) {
    return (select(documentTemplates)
          ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Future<String> saveTemplate({
    String? id,
    required String tenantId,
    required String kind,
    required String name,
    required String paperSize,
    required Map<String, dynamic> layout,
    required bool isDefault,
  }) {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Give the template a name.');
    }
    return transaction<String>(() async {
      final now = DateTime.now().toUtc();
      final excludeSelf = id == null
          ? const Constant<bool>(true)
          : documentTemplates.id.equals(id).not();

      if (isDefault) {
        await (update(documentTemplates)
              ..where((t) =>
                  t.tenantId.equals(tenantId) &
                  t.kind.equals(kind) &
                  t.deletedAt.isNull() &
                  excludeSelf))
            .write(const DocumentTemplatesCompanion(isDefault: Value(false)));
      }

      if (id == null) {
        final newId = _uuid.v7();
        await into(documentTemplates).insert(
          DocumentTemplatesCompanion.insert(
            id: newId,
            tenantId: tenantId,
            kind: kind,
            name: trimmedName,
            paperSize: Value(paperSize),
            layout: Value(jsonEncode(layout)),
            isDefault: Value(isDefault),
            createdAt: now,
            updatedAt: now,
          ),
        );
        return newId;
      } else {
        await (update(documentTemplates)..where((t) => t.id.equals(id))).write(
          DocumentTemplatesCompanion(
            name: Value(trimmedName),
            paperSize: Value(paperSize),
            layout: Value(jsonEncode(layout)),
            isDefault: Value(isDefault),
            updatedAt: Value(now),
          ),
        );
        return id;
      }
    });
  }

  Future<void> setDefaultTemplate(String id) {
    return transaction(() async {
      final template = await getTemplate(id);
      if (template == null) return;
      final now = DateTime.now().toUtc();
      await (update(documentTemplates)
            ..where((t) =>
                t.tenantId.equals(template.tenantId) &
                t.kind.equals(template.kind) &
                t.deletedAt.isNull()))
          .write(const DocumentTemplatesCompanion(isDefault: Value(false)));
      await (update(documentTemplates)..where((t) => t.id.equals(id))).write(
        DocumentTemplatesCompanion(
          isDefault: const Value(true),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<void> deleteTemplate(String id) {
    return transaction(() async {
      final template = await getTemplate(id);
      if (template == null) return;
      if (template.isDefault) {
        throw StateError(
          'Make another template the default before deleting this one.',
        );
      }
      final now = DateTime.now().toUtc();
      await (update(documentTemplates)..where((t) => t.id.equals(id))).write(
        DocumentTemplatesCompanion(
          deletedAt: Value(now),
          isActive: const Value(false),
          updatedAt: Value(now),
        ),
      );
    });
  }

  // -------------------------------------------------------------- payment methods

  Stream<List<PaymentMethod>> watchPaymentMethods() {
    return (select(paymentMethods)
          ..where((p) => p.deletedAt.isNull())
          ..orderBy([
            (p) => OrderingTerm.asc(p.sortOrder),
            (p) => OrderingTerm.asc(p.name),
          ]))
        .watch();
  }

  Future<void> savePaymentMethod({
    String? id,
    required String tenantId,
    required String code,
    required String name,
    required String methodType,
    required bool requiresReference,
    required String ledgerAccountCode,
    required String icon,
    required int sortOrder,
  }) async {
    final trimmedName = name.trim();
    final trimmedCode = code.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]+'), '_');
    if (trimmedName.isEmpty || trimmedCode.isEmpty) {
      throw ArgumentError('A payment method needs a name and a code.');
    }
    final now = DateTime.now().toUtc();
    if (id == null) {
      await into(paymentMethods).insert(
        PaymentMethodsCompanion.insert(
          id: _uuid.v7(),
          tenantId: tenantId,
          code: trimmedCode,
          name: trimmedName,
          methodType: methodType,
          requiresReference: Value(requiresReference),
          ledgerAccountCode: ledgerAccountCode,
          icon: Value(icon),
          sortOrder: Value(sortOrder),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return;
    }
    await (update(paymentMethods)..where((p) => p.id.equals(id))).write(
      PaymentMethodsCompanion(
        name: Value(trimmedName),
        methodType: Value(methodType),
        requiresReference: Value(requiresReference),
        ledgerAccountCode: Value(ledgerAccountCode),
        icon: Value(icon),
        sortOrder: Value(sortOrder),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> deletePaymentMethod(String id) {
    final now = DateTime.now().toUtc();
    return (update(paymentMethods)..where((p) => p.id.equals(id))).write(
      PaymentMethodsCompanion(
        deletedAt: Value(now),
        isActive: const Value(false),
        updatedAt: Value(now),
      ),
    );
  }

  // ----------------------------------------------------------------- price tiers

  Stream<List<PriceTier>> watchPriceTiers() {
    return (select(priceTiers)
          ..where((p) => p.deletedAt.isNull())
          ..orderBy([
            (p) => OrderingTerm.asc(p.sortOrder),
            (p) => OrderingTerm.asc(p.name),
          ]))
        .watch();
  }

  Future<void> savePriceTier({
    String? id,
    required String tenantId,
    required String code,
    required String name,
    required bool isDefault,
  }) {
    final trimmedName = name.trim();
    final trimmedCode = code.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]+'), '_');
    if (trimmedName.isEmpty || trimmedCode.isEmpty) {
      throw ArgumentError('A price tier needs a name and a code.');
    }
    return transaction(() async {
      final now = DateTime.now().toUtc();
      final excludeSelf =
          id == null ? const Constant<bool>(true) : priceTiers.id.equals(id).not();
      if (isDefault) {
        await (update(priceTiers)
              ..where((p) =>
                  p.tenantId.equals(tenantId) &
                  p.deletedAt.isNull() &
                  p.isDefault.equals(true) &
                  excludeSelf))
            .write(const PriceTiersCompanion(isDefault: Value(false)));
      }
      if (id == null) {
        final existing = await (select(priceTiers)
              ..where((p) => p.deletedAt.isNull()))
            .get();
        final nextOrder = existing.isEmpty
            ? 0
            : existing.map((p) => p.sortOrder).reduce((a, b) => a > b ? a : b) + 1;
        await into(priceTiers).insert(
          PriceTiersCompanion.insert(
            id: _uuid.v7(),
            tenantId: tenantId,
            code: trimmedCode,
            name: trimmedName,
            sortOrder: Value(nextOrder),
            isDefault: Value(isDefault),
            createdAt: now,
            updatedAt: now,
          ),
        );
      } else {
        await (update(priceTiers)..where((p) => p.id.equals(id))).write(
          PriceTiersCompanion(
            name: Value(trimmedName),
            isDefault: Value(isDefault),
            updatedAt: Value(now),
          ),
        );
      }
      final all = await (select(priceTiers)
            ..where((p) => p.deletedAt.isNull()))
          .get();
      if (all.isNotEmpty && !all.any((p) => p.isDefault)) {
        throw StateError('One price tier must be the default.');
      }
    });
  }

  Future<void> deletePriceTier(String id) {
    return transaction(() async {
      final tier = await (select(priceTiers)
            ..where((p) => p.id.equals(id) & p.deletedAt.isNull()))
          .getSingleOrNull();
      if (tier == null) return;
      if (tier.isDefault) {
        throw StateError('Choose another default price tier first.');
      }
      final now = DateTime.now().toUtc();
      await (update(priceTiers)..where((p) => p.id.equals(id))).write(
        PriceTiersCompanion(
          deletedAt: Value(now),
          isActive: const Value(false),
          updatedAt: Value(now),
        ),
      );
    });
  }

  // ------------------------------------------------------------------- tax rules

  Stream<List<TaxRule>> watchTaxRules() {
    return (select(taxRules)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isDefault),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch();
  }

  Future<void> saveTaxRule({
    String? id,
    required String tenantId,
    required String code,
    required String name,
    required double ratePercent,
    required bool isInclusive,
    required String? efrisCode,
    required bool isDefault,
  }) {
    final trimmedName = name.trim();
    final trimmedCode = code.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]+'), '_');
    if (trimmedName.isEmpty || trimmedCode.isEmpty) {
      throw ArgumentError('A tax rule needs a name and a code.');
    }
    if (ratePercent < 0 || ratePercent > 100) {
      throw ArgumentError('The tax rate must be between 0 and 100 percent.');
    }
    return transaction(() async {
      final now = DateTime.now().toUtc();
      final excludeSelf =
          id == null ? const Constant<bool>(true) : taxRules.id.equals(id).not();
      if (isDefault) {
        await (update(taxRules)
              ..where((t) =>
                  t.tenantId.equals(tenantId) &
                  t.deletedAt.isNull() &
                  t.isDefault.equals(true) &
                  excludeSelf))
            .write(const TaxRulesCompanion(isDefault: Value(false)));
      }
      final encodedEfris =
          (efrisCode == null || efrisCode.trim().isEmpty) ? null : efrisCode.trim();
      if (id == null) {
        await into(taxRules).insert(
          TaxRulesCompanion.insert(
            id: _uuid.v7(),
            tenantId: tenantId,
            code: trimmedCode,
            name: trimmedName,
            ratePercent: Value(ratePercent),
            isInclusive: Value(isInclusive),
            efrisCode: Value(encodedEfris),
            isDefault: Value(isDefault),
            createdAt: now,
            updatedAt: now,
          ),
        );
      } else {
        await (update(taxRules)..where((t) => t.id.equals(id))).write(
          TaxRulesCompanion(
            name: Value(trimmedName),
            ratePercent: Value(ratePercent),
            isInclusive: Value(isInclusive),
            efrisCode: Value(encodedEfris),
            isDefault: Value(isDefault),
            updatedAt: Value(now),
          ),
        );
      }
      final all = await (select(taxRules)
            ..where((t) => t.deletedAt.isNull()))
          .get();
      if (all.isNotEmpty && !all.any((t) => t.isDefault)) {
        throw StateError('One tax rule must be the default.');
      }
    });
  }

  Future<void> deleteTaxRule(String id) {
    return transaction(() async {
      final rule = await (select(taxRules)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (rule == null) return;
      if (rule.isDefault) {
        throw StateError('Choose another default tax rule first.');
      }
      final now = DateTime.now().toUtc();
      await (update(taxRules)..where((t) => t.id.equals(id))).write(
        TaxRulesCompanion(
          deletedAt: Value(now),
          isActive: const Value(false),
          updatedAt: Value(now),
        ),
      );
    });
  }
}
