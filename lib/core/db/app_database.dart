import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../sync/sync_registry.dart';
import 'daos/catalog_dao.dart';
import 'daos/meta_dao.dart';
import 'daos/sales_dao.dart';
import 'daos/tenancy_dao.dart';
import 'tables/catalog_tables.dart';
import 'tables/meta_tables.dart';
import 'tables/operations_tables.dart';
import 'tables/sync_tables.dart';
import 'tables/tenancy_tables.dart';

part 'app_database.g.dart';

/// The local, offline-first system of record.
///
/// Every business mutation is committed here first, inside a single SQLite
/// transaction. The sync layer (Phase 2) replays those commits to PostgreSQL.
@DriftDatabase(
  tables: [
    // Tenancy, identity, accounting.
    Tenants,
    Subscriptions,
    Branches,
    Users,
    ChartOfAccounts,
    // Meta-engines.
    CustomFieldDefinitions,
    TerminologyOverrides,
    WorkflowStages,
    DocumentTemplates,
    PaymentMethods,
    PriceTiers,
    TaxRules,
    // Catalog.
    Categories,
    Products,
    ProductVariants,
    ProductUnits,
    ProductBatches,
    ProductSerials,
    ProductRecipes,
    ProductPrices,
    // Operations.
    StockBalances,
    StockMovements,
    StockTransfers,
    StockTransferItems,
    RegisterShifts,
    Customers,
    Suppliers,
    PurchaseOrders,
    PurchaseOrderItems,
    Orders,
    OrderItems,
    OrderPayments,
    Expenses,
    JournalEntries,
    JournalEntryLines,
    // Sync bookkeeping (local-only).
    SyncState,
    SyncGuard,
  ],
  daos: [TenancyDao, MetaDao, CatalogDao, SalesDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase()
      : super(
          driftDatabase(
            name: 'zero9pos',
            web: DriftWebOptions(
              sqlite3Wasm: Uri.parse('sqlite3.wasm'),
              driftWorker: Uri.parse('drift_worker.js'),
            ),
          ),
        );

  /// Used by tests with an in-memory [QueryExecutor].
  AppDatabase.forTesting(QueryExecutor executor) : super(executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (migrator) async {
          await migrator.createAll();
          await _createIndexes();
          await _installSyncSchema();
        },
        onUpgrade: (migrator, from, to) async {
          if (from < 2) {
            // Every syncable table gains its bookkeeping columns. Existing
            // rows are pending: they were written before the cloud existed.
            for (final table in syncTableNames) {
              await customStatement(
                'ALTER TABLE $table ADD COLUMN sync_status '
                "TEXT NOT NULL DEFAULT 'pending'",
              );
              await customStatement(
                'ALTER TABLE $table ADD COLUMN revision '
                'INTEGER NOT NULL DEFAULT 1',
              );
            }
            await migrator.createTable(syncState);
            await migrator.createTable(syncGuard);
            await _installSyncSchema();
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          // A crash mid-sync must never leave triggers suppressed.
          await customStatement(
            'INSERT OR IGNORE INTO sync_guard (id, remote_apply) VALUES (1, 0)',
          );
          await customStatement(
            'UPDATE sync_guard SET remote_apply = 0 WHERE id = 1',
          );
        },
      );

  /// SQLite triggers are the guarantee that no local write can escape the
  /// outbox: every UPDATE bumps [revision] and marks the row pending, unless
  /// the sync worker itself is applying a remote row or acknowledging a push.
  ///
  /// The inner UPDATE changes `revision`, so the trigger's `WHEN` clause is
  /// false on the recursive invocation and the loop terminates even when
  /// `PRAGMA recursive_triggers` is on.
  Future<void> _installSyncSchema() async {
    await customStatement(
      'INSERT OR IGNORE INTO sync_guard (id, remote_apply) VALUES (1, 0)',
    );
    for (final table in syncTableNames) {
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ix_${table}_pending '
        'ON $table (sync_status) WHERE sync_status = \'pending\'',
      );
      await customStatement('''
        CREATE TRIGGER IF NOT EXISTS trg_${table}_sync_update
        AFTER UPDATE ON $table
        FOR EACH ROW
        WHEN (SELECT remote_apply FROM sync_guard WHERE id = 1) = 0
          AND NEW.revision = OLD.revision
        BEGIN
          UPDATE $table
          SET revision = OLD.revision + 1,
              sync_status = 'pending'
          WHERE id = NEW.id;
        END
      ''');
    }
  }

  Future<void> _createIndexes() async {
    const statements = <String>[
      // Tenancy.
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_branches_tenant_code '
          'ON branches (tenant_id, code) WHERE deleted_at IS NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_users_tenant_email '
          'ON users (tenant_id, email) WHERE deleted_at IS NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_chart_of_accounts_tenant_code '
          'ON chart_of_accounts (tenant_id, code) WHERE deleted_at IS NULL',
      // Custom fields.
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_custom_fields_tenant_entity_key '
          'ON custom_field_definitions (tenant_id, entity_type, field_key) '
          'WHERE deleted_at IS NULL',
      'CREATE INDEX IF NOT EXISTS ix_custom_fields_entity '
          'ON custom_field_definitions (tenant_id, entity_type, sort_order)',
      // Terminology.
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_terminology_tenant_key '
          'ON terminology_overrides (tenant_id, term_key) WHERE deleted_at IS NULL',
      // Workflow.
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_workflow_stages_tenant_key '
          'ON workflow_stages (tenant_id, stage_key) WHERE deleted_at IS NULL',
      'CREATE INDEX IF NOT EXISTS ix_workflow_stages_order '
          'ON workflow_stages (tenant_id, sort_order)',
      // Documents.
      'CREATE INDEX IF NOT EXISTS ix_document_templates_kind '
          'ON document_templates (tenant_id, kind, is_default)',
      // Payments, tiers, taxes.
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_payment_methods_tenant_code '
          'ON payment_methods (tenant_id, code) WHERE deleted_at IS NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_price_tiers_tenant_code '
          'ON price_tiers (tenant_id, code) WHERE deleted_at IS NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_tax_rules_tenant_code '
          'ON tax_rules (tenant_id, code) WHERE deleted_at IS NULL',
      // Catalog.
      'CREATE INDEX IF NOT EXISTS ix_products_barcode '
          'ON products (tenant_id, barcode)',
      'CREATE INDEX IF NOT EXISTS ix_products_category '
          'ON products (tenant_id, category_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_products_variant_sku '
          'ON product_variants (tenant_id, sku) WHERE deleted_at IS NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_product_prices_bucket '
          'ON product_prices (tenant_id, product_id, price_tier_id) '
          'WHERE deleted_at IS NULL',
      // Stock.
      'CREATE UNIQUE INDEX IF NOT EXISTS ux_stock_balances_bucket '
          'ON stock_balances (tenant_id, branch_id, product_id, '
          'COALESCE(variant_id, \'\'), COALESCE(batch_id, \'\'), location) '
          'WHERE deleted_at IS NULL',
      'CREATE INDEX IF NOT EXISTS ix_stock_movements_product '
          'ON stock_movements (tenant_id, product_id, created_at)',
      'CREATE INDEX IF NOT EXISTS ix_stock_movements_reference '
          'ON stock_movements (tenant_id, reference_type, reference_id)',
      // Orders.
      'CREATE INDEX IF NOT EXISTS ix_orders_branch_placed '
          'ON orders (tenant_id, branch_id, placed_at)',
      'CREATE INDEX IF NOT EXISTS ix_orders_stage '
          'ON orders (tenant_id, stage_id)',
      'CREATE INDEX IF NOT EXISTS ix_order_items_order '
          'ON order_items (order_id)',
      'CREATE INDEX IF NOT EXISTS ix_order_payments_order '
          'ON order_payments (order_id)',
      // Purchasing, expenses, ledger.
      'CREATE INDEX IF NOT EXISTS ix_purchase_orders_supplier '
          'ON purchase_orders (tenant_id, supplier_id)',
      'CREATE INDEX IF NOT EXISTS ix_expenses_tenant_date '
          'ON expenses (tenant_id, expense_date)',
      'CREATE INDEX IF NOT EXISTS ix_journal_entry_lines_entry '
          'ON journal_entry_lines (journal_entry_id)',
    ];
    for (final statement in statements) {
      await customStatement(statement);
    }
  }
}
