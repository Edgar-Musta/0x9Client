import 'package:drift/drift.dart';

// The five meta-engines. Every row here is tenant-editable configuration —
// no domain vocabulary, payment type or workflow behaviour is compiled in.

@DataClassName('CustomFieldDefinition')
class CustomFieldDefinitions extends Table {
  TextColumn get id => text()();
  TextColumn get tenantId => text()();
  TextColumn get entityType => text()();
  TextColumn get fieldKey => text()();
  TextColumn get label => text()();
  TextColumn get dataType => text()();
  TextColumn get options => text().withDefault(const Constant('[]'))();
  BoolColumn get isRequired => boolean().withDefault(const Constant(false))();
  BoolColumn get showInPosGrid => boolean().withDefault(const Constant(false))();
  BoolColumn get showOnReceipt => boolean().withDefault(const Constant(false))();
  BoolColumn get showOnInvoice => boolean().withDefault(const Constant(false))();
  BoolColumn get showInReports => boolean().withDefault(const Constant(false))();
  TextColumn get defaultValue => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TerminologyOverride')
class TerminologyOverrides extends Table {
  TextColumn get id => text()();
  TextColumn get tenantId => text()();
  TextColumn get termKey => text()();
  TextColumn get singular => text()();
  TextColumn get plural => text()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('WorkflowStage')
class WorkflowStages extends Table {
  TextColumn get id => text()();
  TextColumn get tenantId => text()();
  TextColumn get stageKey => text()();
  TextColumn get name => text()();
  TextColumn get color => text().withDefault(const Constant('slate'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get triggers => text().withDefault(const Constant('{}'))();
  BoolColumn get isInitial => boolean().withDefault(const Constant(false))();
  BoolColumn get isTerminalPaid => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('DocumentTemplate')
class DocumentTemplates extends Table {
  TextColumn get id => text()();
  TextColumn get tenantId => text()();
  TextColumn get kind => text()();
  TextColumn get name => text()();
  TextColumn get paperSize => text().withDefault(const Constant('58mm'))();
  TextColumn get layout => text().withDefault(const Constant('{"blocks":[]}'))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PaymentMethod')
class PaymentMethods extends Table {
  TextColumn get id => text()();
  TextColumn get tenantId => text()();
  TextColumn get code => text()();
  TextColumn get name => text()();
  TextColumn get methodType => text()();
  BoolColumn get requiresReference => boolean().withDefault(const Constant(false))();
  TextColumn get ledgerAccountCode => text()();
  TextColumn get icon => text().withDefault(const Constant('payments'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PriceTier')
class PriceTiers extends Table {
  TextColumn get id => text()();
  TextColumn get tenantId => text()();
  TextColumn get code => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TaxRule')
class TaxRules extends Table {
  TextColumn get id => text()();
  TextColumn get tenantId => text()();
  TextColumn get code => text()();
  TextColumn get name => text()();
  RealColumn get ratePercent => real().withDefault(const Constant(0))();
  BoolColumn get isInclusive => boolean().withDefault(const Constant(false))();
  TextColumn get efrisCode => text().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
