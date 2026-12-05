import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';
import '../db/tables/operations_tables.dart';

/// One unit of measure attached to a product.
class UnitDraft {
  const UnitDraft({
    required this.name,
    required this.abbreviation,
    required this.conversionFactor,
    required this.isBase,
  });

  final String name;
  final String abbreviation;
  final double conversionFactor;
  final bool isBase;
}

class BarcodeMatch {
  const BarcodeMatch({required this.product, this.variant});

  final Product product;
  final ProductVariant? variant;
}

class CatalogDao extends DatabaseAccessor<AppDatabase> {
  CatalogDao(super.db);

  static const Uuid _uuid = Uuid();

  // ------------------------------------------------------------------ reads

  Stream<List<ProductCategory>> watchCategories() {
    return (select(categories)
          ..where((c) => c.deletedAt.isNull())
          ..orderBy([
            (c) => OrderingTerm.asc(c.sortOrder),
            (c) => OrderingTerm.asc(c.name),
          ]))
        .watch();
  }

  Future<List<ProductCategory>> getCategories() {
    return (select(categories)
          ..where((c) => c.deletedAt.isNull())
          ..orderBy([
            (c) => OrderingTerm.asc(c.sortOrder),
            (c) => OrderingTerm.asc(c.name),
          ]))
        .get();
  }

  Stream<List<Product>> watchProducts({bool activeOnly = true}) {
    final query = select(products)..where((p) => p.deletedAt.isNull());
    if (activeOnly) {
      query.where((p) => p.isActive.equals(true));
    }
    query.orderBy([(p) => OrderingTerm.asc(p.name)]);
    return query.watch();
  }

  Future<Product?> getProduct(String id) {
    return (select(products)
          ..where((p) => p.id.equals(id) & p.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Stream<List<ProductVariant>> watchAllVariants() {
    return (select(productVariants)
          ..where((v) => v.deletedAt.isNull() & v.isActive.equals(true))
          ..orderBy([(v) => OrderingTerm.asc(v.name)]))
        .watch();
  }

  Stream<List<ProductVariant>> watchVariants(String productId) {
    return (select(productVariants)
          ..where((v) =>
              v.productId.equals(productId) &
              v.deletedAt.isNull() &
              v.isActive.equals(true))
          ..orderBy([(v) => OrderingTerm.asc(v.name)]))
        .watch();
  }

  Future<List<ProductVariant>> getVariants(String productId) {
    return (select(productVariants)
          ..where((v) => v.productId.equals(productId) & v.deletedAt.isNull())
          ..orderBy([(v) => OrderingTerm.asc(v.name)]))
        .get();
  }

  Stream<List<ProductUnit>> watchAllUnits() {
    return (select(productUnits)
          ..where((u) => u.deletedAt.isNull())
          ..orderBy([(u) => OrderingTerm.desc(u.isBase)]))
        .watch();
  }

  Stream<List<ProductUnit>> watchUnits(String productId) {
    return (select(productUnits)
          ..where((u) => u.productId.equals(productId) & u.deletedAt.isNull())
          ..orderBy([(u) => OrderingTerm.desc(u.isBase)]))
        .watch();
  }

  Future<List<ProductUnit>> getUnits(String productId) {
    return (select(productUnits)
          ..where((u) => u.productId.equals(productId) & u.deletedAt.isNull())
          ..orderBy([(u) => OrderingTerm.desc(u.isBase)]))
        .get();
  }

  Stream<List<ProductPrice>> watchAllPrices() {
    return (select(productPrices)
          ..where((p) => p.deletedAt.isNull()))
        .watch();
  }

  Stream<List<ProductPrice>> watchPrices(String productId) {
    return (select(productPrices)
          ..where((p) =>
              p.productId.equals(productId) & p.deletedAt.isNull()))
        .watch();
  }

  Future<List<ProductPrice>> getPrices(String productId) {
    return (select(productPrices)
          ..where((p) =>
              p.productId.equals(productId) & p.deletedAt.isNull()))
        .get();
  }

  Stream<List<ProductBatch>> watchAllBatches(String branchId) {
    return (select(productBatches)
          ..where((b) =>
              b.branchId.equals(branchId) & b.deletedAt.isNull())
          ..orderBy([
            (b) => OrderingTerm.asc(b.expiryDate),
            (b) => OrderingTerm.asc(b.batchNumber),
          ]))
        .watch();
  }

  Stream<List<ProductBatch>> watchBatches(String productId, String branchId) {
    return (select(productBatches)
          ..where((b) =>
              b.productId.equals(productId) &
              b.branchId.equals(branchId) &
              b.deletedAt.isNull())
          ..orderBy([
            (b) => OrderingTerm.asc(b.expiryDate),
            (b) => OrderingTerm.asc(b.batchNumber),
          ]))
        .watch();
  }

  Future<List<ProductBatch>> getBatches(
    String productId,
    String branchId,
  ) {
    return (select(productBatches)
          ..where((b) =>
              b.productId.equals(productId) &
              b.branchId.equals(branchId) &
              b.deletedAt.isNull())
          ..orderBy([
            (b) => OrderingTerm.asc(b.expiryDate),
            (b) => OrderingTerm.asc(b.batchNumber),
          ]))
        .get();
  }

  Stream<List<ProductSerial>> watchSerials(String productId, String branchId) {
    return (select(productSerials)
          ..where((s) =>
              s.productId.equals(productId) &
              (s.branchId.equals(branchId) | s.branchId.isNull()) &
              s.deletedAt.isNull())
          ..orderBy([(s) => OrderingTerm.asc(s.serialNumber)]))
        .watch();
  }

  Future<List<ProductSerial>> getSerials(
    String productId,
    String branchId, {
    String? status,
  }) {
    final query = select(productSerials)
      ..where((s) =>
          s.productId.equals(productId) &
          (s.branchId.equals(branchId) | s.branchId.isNull()) &
          s.deletedAt.isNull());
    if (status != null) {
      query.where((s) => s.status.equals(status));
    }
    query.orderBy([(s) => OrderingTerm.asc(s.serialNumber)]);
    return query.get();
  }

  Stream<List<StockBalance>> watchStockBalances(String branchId) {
    return (select(stockBalances)
          ..where((b) =>
              b.branchId.equals(branchId) & b.deletedAt.isNull()))
        .watch();
  }

  Future<List<StockBalance>> getStockBalances(String branchId) {
    return (select(stockBalances)
          ..where((b) =>
              b.branchId.equals(branchId) & b.deletedAt.isNull()))
        .get();
  }

  Stream<List<ProductRecipe>> watchRecipes(String productId) {
    return (select(productRecipes)
          ..where((r) =>
              r.productId.equals(productId) & r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
        .watch();
  }

  Future<List<ProductRecipe>> getRecipes(String productId) {
    return (select(productRecipes)
          ..where((r) =>
              r.productId.equals(productId) & r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
        .get();
  }

  Future<BarcodeMatch?> findByBarcode(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return null;
    final variant = await (select(productVariants)
          ..where((v) => v.barcode.equals(code) & v.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (variant != null) {
      final parent = await getProduct(variant.productId);
      if (parent != null) {
        return BarcodeMatch(product: parent, variant: variant);
      }
    }
    final product = await (select(products)
          ..where((p) =>
              p.barcode.equals(code) &
              p.deletedAt.isNull() &
              p.isActive.equals(true))
          ..limit(1))
        .getSingleOrNull();
    return product == null ? null : BarcodeMatch(product: product);
  }

  Future<ProductSerial?> findSerialByCode(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return null;
    return (select(productSerials)
          ..where((s) =>
              (s.serialNumber.equals(code) | s.imei.equals(code)) &
              s.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
  }

  // ----------------------------------------------------------------- writes

  Future<String> saveCategory({
    String? id,
    required String tenantId,
    required String name,
    String? code,
    String? color,
    int sortOrder = 0,
    bool isActive = true,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Give the category a name.');
    final now = DateTime.now().toUtc();
    if (id == null) {
      final categoryId = _uuid.v7();
      await into(categories).insert(
        CategoriesCompanion.insert(
          id: categoryId,
          tenantId: tenantId,
          name: trimmed,
          code: Value(code?.trim().isEmpty ?? true ? null : code!.trim()),
          color: Value(color),
          sortOrder: Value(sortOrder),
          isActive: Value(isActive),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return categoryId;
    }
    await (update(categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        name: Value(trimmed),
        code: Value(code?.trim().isEmpty ?? true ? null : code!.trim()),
        color: Value(color),
        sortOrder: Value(sortOrder),
        isActive: Value(isActive),
        updatedAt: Value(now),
      ),
    );
    return id;
  }

  Future<void> deleteCategory(String id) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      await (update(products)
            ..where((p) => p.categoryId.equals(id) & p.deletedAt.isNull()))
          .write(ProductsCompanion(
        categoryId: const Value(null),
        updatedAt: Value(now),
      ));
      await (update(categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          deletedAt: Value(now),
          isActive: const Value(false),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<String> createProduct({
    required String tenantId,
    required String name,
    required String sku,
    String? barcode,
    String? categoryId,
    String? description,
    String baseUnit = 'pcs',
    int costPrice = 0,
    int defaultPrice = 0,
    String? taxRuleId,
    bool trackInventory = true,
    bool hasBatches = false,
    bool hasSerials = false,
    double reorderLevel = 0,
    String? imageUrl,
    Map<String, dynamic> customData = const <String, dynamic>{},
    bool isActive = true,
    String? defaultTierId,
  }) async {
    final productName = name.trim();
    final productSku = sku.trim();
    final unit = baseUnit.trim();
    if (productName.isEmpty) throw ArgumentError('Give the product a name.');
    if (productSku.isEmpty) throw ArgumentError('Give the product a SKU.');
    if (unit.isEmpty) throw ArgumentError('Choose a base unit.');
    final now = DateTime.now().toUtc();
    final productId = _uuid.v7();
    await transaction(() async {
      await into(products).insert(
        ProductsCompanion.insert(
          id: productId,
          tenantId: tenantId,
          categoryId: Value(categoryId),
          name: productName,
          sku: productSku,
          barcode: Value(_clean(barcode)),
          description: Value(_clean(description)),
          baseUnit: Value(unit),
          costPrice: Value(costPrice),
          defaultPrice: Value(defaultPrice),
          taxRuleId: Value(taxRuleId),
          trackInventory: Value(trackInventory),
          hasBatches: Value(hasBatches),
          hasSerials: Value(hasSerials),
          reorderLevel: Value(reorderLevel),
          imageUrl: Value(_clean(imageUrl)),
          customData: Value(_encode(customData)),
          isActive: Value(isActive),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await into(productUnits).insert(
        ProductUnitsCompanion.insert(
          id: _uuid.v7(),
          tenantId: tenantId,
          productId: productId,
          name: unit,
          abbreviation: unit,
          conversionFactor: const Value(1),
          isBase: const Value(true),
          createdAt: now,
          updatedAt: now,
        ),
      );
      if (defaultTierId != null && defaultPrice > 0) {
        await into(productPrices).insert(
          ProductPricesCompanion.insert(
            id: _uuid.v7(),
            tenantId: tenantId,
            productId: productId,
            priceTierId: defaultTierId,
            price: defaultPrice,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    });
    return productId;
  }

  Future<void> updateProduct({
    required String id,
    required String name,
    required String sku,
    String? barcode,
    String? categoryId,
    String? description,
    String baseUnit = 'pcs',
    int costPrice = 0,
    int defaultPrice = 0,
    String? taxRuleId,
    bool trackInventory = true,
    bool hasBatches = false,
    bool hasSerials = false,
    double reorderLevel = 0,
    String? imageUrl,
    Map<String, dynamic> customData = const <String, dynamic>{},
    bool isActive = true,
  }) async {
    final productName = name.trim();
    final productSku = sku.trim();
    final unit = baseUnit.trim();
    if (productName.isEmpty) throw ArgumentError('Give the product a name.');
    if (productSku.isEmpty) throw ArgumentError('Give the product a SKU.');
    if (unit.isEmpty) throw ArgumentError('Choose a base unit.');
    final now = DateTime.now().toUtc();
    await transaction(() async {
      final current = await getProduct(id);
      if (current == null) throw StateError('That product no longer exists.');
      await (update(products)..where((p) => p.id.equals(id))).write(
        ProductsCompanion(
          categoryId: Value(categoryId),
          name: Value(productName),
          sku: Value(productSku),
          barcode: Value(_clean(barcode)),
          description: Value(_clean(description)),
          baseUnit: Value(unit),
          costPrice: Value(costPrice),
          defaultPrice: Value(defaultPrice),
          taxRuleId: Value(taxRuleId),
          trackInventory: Value(trackInventory),
          hasBatches: Value(hasBatches),
          hasSerials: Value(hasSerials),
          reorderLevel: Value(reorderLevel),
          imageUrl: Value(_clean(imageUrl)),
          customData: Value(_encode(customData)),
          isActive: Value(isActive),
          updatedAt: Value(now),
        ),
      );
      if (current.baseUnit != unit) {
        final base = await (select(productUnits)
              ..where((u) =>
                  u.productId.equals(id) &
                  u.isBase.equals(true) &
                  u.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
        if (base != null) {
          await (update(productUnits)..where((u) => u.id.equals(base.id)))
              .write(ProductUnitsCompanion(
            name: Value(unit),
            abbreviation: Value(unit),
            updatedAt: Value(now),
          ));
        }
      }
    });
  }

  Future<void> deleteProduct(String id) async {
    final now = DateTime.now().toUtc();
    await (update(products)..where((p) => p.id.equals(id))).write(
      ProductsCompanion(
        deletedAt: Value(now),
        isActive: const Value(false),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> saveTierPrices({
    required String tenantId,
    required String productId,
    required Map<String, int> prices,
  }) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      final existing = await getPrices(productId);
      final byTier = <String, ProductPrice>{
        for (final price in existing) price.priceTierId: price,
      };
      for (final entry in prices.entries) {
        final row = byTier[entry.key];
        if (row == null) {
          await into(productPrices).insert(
            ProductPricesCompanion.insert(
              id: _uuid.v7(),
              tenantId: tenantId,
              productId: productId,
              priceTierId: entry.key,
              price: entry.value,
              createdAt: now,
              updatedAt: now,
            ),
          );
        } else {
          await (update(productPrices)..where((p) => p.id.equals(row.id)))
              .write(ProductPricesCompanion(
            price: Value(entry.value),
            deletedAt: const Value(null),
            updatedAt: Value(now),
          ));
        }
      }
      for (final row in existing) {
        if (prices.containsKey(row.priceTierId)) continue;
        await (update(productPrices)..where((p) => p.id.equals(row.id)))
            .write(ProductPricesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ));
      }
    });
  }

  Future<void> saveVariant({
    String? id,
    required String tenantId,
    required String productId,
    required String name,
    required String sku,
    String? barcode,
    Map<String, dynamic> attributes = const <String, dynamic>{},
    int costPrice = 0,
    int defaultPrice = 0,
    bool isActive = true,
  }) async {
    final variantName = name.trim();
    final variantSku = sku.trim();
    if (variantName.isEmpty) throw ArgumentError('Give the variant a name.');
    if (variantSku.isEmpty) throw ArgumentError('Give the variant a SKU.');
    final now = DateTime.now().toUtc();
    if (id == null) {
      await into(productVariants).insert(
        ProductVariantsCompanion.insert(
          id: _uuid.v7(),
          tenantId: tenantId,
          productId: productId,
          name: variantName,
          sku: variantSku,
          barcode: Value(_clean(barcode)),
          attributes: Value(_encode(attributes)),
          costPrice: Value(costPrice),
          defaultPrice: Value(defaultPrice),
          isActive: Value(isActive),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return;
    }
    await (update(productVariants)..where((v) => v.id.equals(id))).write(
      ProductVariantsCompanion(
        name: Value(variantName),
        sku: Value(variantSku),
        barcode: Value(_clean(barcode)),
        attributes: Value(_encode(attributes)),
        costPrice: Value(costPrice),
        defaultPrice: Value(defaultPrice),
        isActive: Value(isActive),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> deleteVariant(String id) async {
    final now = DateTime.now().toUtc();
    await (update(productVariants)..where((v) => v.id.equals(id))).write(
      ProductVariantsCompanion(
        deletedAt: Value(now),
        isActive: const Value(false),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> saveUnit({
    required String tenantId,
    required String productId,
    required String name,
    required String abbreviation,
    required double conversionFactor,
    required bool isBase,
  }) async {
    final unitName = name.trim();
    final unitAbbreviation = abbreviation.trim();
    if (unitName.isEmpty || unitAbbreviation.isEmpty) {
      throw ArgumentError('A unit needs a name and an abbreviation.');
    }
    if (conversionFactor <= 0) {
      throw ArgumentError('The conversion factor must be greater than zero.');
    }
    final now = DateTime.now().toUtc();
    await transaction(() async {
      if (isBase) {
        await (update(productUnits)
              ..where((u) =>
                  u.productId.equals(productId) & u.deletedAt.isNull()))
            .write(const ProductUnitsCompanion(isBase: Value(false)));
      }
      await into(productUnits).insert(
        ProductUnitsCompanion.insert(
          id: _uuid.v7(),
          tenantId: tenantId,
          productId: productId,
          name: unitName,
          abbreviation: unitAbbreviation,
          conversionFactor: Value(conversionFactor),
          isBase: Value(isBase),
          createdAt: now,
          updatedAt: now,
        ),
      );
      if (isBase) {
        await (update(products)..where((p) => p.id.equals(productId))).write(
          ProductsCompanion(
            baseUnit: Value(unitAbbreviation),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  Future<void> deleteUnit(String id) async {
    final unit = await (select(productUnits)
          ..where((u) => u.id.equals(id)))
        .getSingleOrNull();
    if (unit == null) return;
    if (unit.isBase) {
      throw StateError('The base unit cannot be removed.');
    }
    final now = DateTime.now().toUtc();
    await (update(productUnits)..where((u) => u.id.equals(id))).write(
      ProductUnitsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> saveBatch({
    required String tenantId,
    required String productId,
    required String branchId,
    required String batchNumber,
    DateTime? expiryDate,
    int costPrice = 0,
  }) async {
    final number = batchNumber.trim();
    if (number.isEmpty) throw ArgumentError('Give the batch a number.');
    final now = DateTime.now().toUtc();
    await into(productBatches).insert(
      ProductBatchesCompanion.insert(
        id: _uuid.v7(),
        tenantId: tenantId,
        productId: productId,
        branchId: branchId,
        batchNumber: number,
        expiryDate: Value(expiryDate),
        costPrice: Value(costPrice),
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> deleteBatch(String id) async {
    final now = DateTime.now().toUtc();
    await (update(productBatches)..where((b) => b.id.equals(id))).write(
      ProductBatchesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> addSerial({
    required String tenantId,
    required String productId,
    String? variantId,
    String? branchId,
    required String serialNumber,
    String? imei,
  }) async {
    final serial = serialNumber.trim();
    if (serial.isEmpty) throw ArgumentError('Enter a serial number.');
    final existing = await (select(productSerials)
          ..where((s) =>
              s.tenantId.equals(tenantId) &
              s.serialNumber.equals(serial) &
              s.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (existing != null) {
      throw StateError('Serial $serial is already registered.');
    }
    final now = DateTime.now().toUtc();
    await into(productSerials).insert(
      ProductSerialsCompanion.insert(
        id: _uuid.v7(),
        tenantId: tenantId,
        productId: productId,
        variantId: Value(variantId),
        branchId: Value(branchId),
        serialNumber: serial,
        imei: Value(_clean(imei)),
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> deleteSerial(String id) async {
    final serial = await (select(productSerials)
          ..where((s) => s.id.equals(id)))
        .getSingleOrNull();
    if (serial == null) return;
    if (serial.status != 'in_stock') {
      throw StateError('A sold serial cannot be deleted.');
    }
    final now = DateTime.now().toUtc();
    await (update(productSerials)..where((s) => s.id.equals(id))).write(
      ProductSerialsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> saveRecipe({
    required String tenantId,
    required String productId,
    required String componentProductId,
    required double quantity,
    String? note,
  }) async {
    if (quantity <= 0) {
      throw ArgumentError('A recipe quantity must be greater than zero.');
    }
    if (productId == componentProductId) {
      throw ArgumentError('A product cannot contain itself.');
    }
    final now = DateTime.now().toUtc();
    await into(productRecipes).insert(
      ProductRecipesCompanion.insert(
        id: _uuid.v7(),
        tenantId: tenantId,
        productId: productId,
        componentProductId: componentProductId,
        quantity: quantity,
        note: Value(_clean(note)),
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> deleteRecipe(String id) async {
    final now = DateTime.now().toUtc();
    await (update(productRecipes)..where((r) => r.id.equals(id))).write(
      ProductRecipesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  // ---------------------------------------------------------------- customers

  Stream<List<Customer>> watchCustomers({bool activeOnly = true}) {
    final query = select(customers)..where((c) => c.deletedAt.isNull());
    if (activeOnly) {
      query.where((c) => c.isActive.equals(true));
    }
    query.orderBy([(c) => OrderingTerm.asc(c.name)]);
    return query.watch();
  }

  Future<Customer?> getCustomer(String id) {
    return (select(customers)
          ..where((c) => c.id.equals(id) & c.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Future<String> saveCustomer({
    String? id,
    required String tenantId,
    required String name,
    String? phone,
    String? email,
    String? address,
    int creditLimit = 0,
    double loyaltyPoints = 0,
    String? taxId,
    Map<String, dynamic> customData = const <String, dynamic>{},
    bool isActive = true,
  }) async {
    final customerName = name.trim();
    if (customerName.isEmpty) throw ArgumentError('Give the customer a name.');
    if (creditLimit < 0) {
      throw ArgumentError('The credit limit cannot be negative.');
    }
    final now = DateTime.now().toUtc();
    if (id == null) {
      final customerId = _uuid.v7();
      await into(customers).insert(
        CustomersCompanion.insert(
          id: customerId,
          tenantId: tenantId,
          name: customerName,
          phone: Value(_clean(phone)),
          email: Value(_clean(email)),
          address: Value(_clean(address)),
          creditLimit: Value(creditLimit),
          loyaltyPoints: Value(loyaltyPoints),
          taxId: Value(_clean(taxId)),
          customData: Value(_encode(customData)),
          isActive: Value(isActive),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return customerId;
    }
    await (update(customers)..where((c) => c.id.equals(id))).write(
      CustomersCompanion(
        name: Value(customerName),
        phone: Value(_clean(phone)),
        email: Value(_clean(email)),
        address: Value(_clean(address)),
        creditLimit: Value(creditLimit),
        loyaltyPoints: Value(loyaltyPoints),
        taxId: Value(_clean(taxId)),
        customData: Value(_encode(customData)),
        isActive: Value(isActive),
        updatedAt: Value(now),
      ),
    );
    return id;
  }

  Future<void> adjustLoyaltyPoints({
    required String customerId,
    required double points,
  }) async {
    if (points == 0) return;
    final customer = await getCustomer(customerId);
    if (customer == null) throw StateError('That customer no longer exists.');
    if (customer.loyaltyPoints + points < 0) {
      throw StateError('The customer does not have enough points.');
    }
    final now = DateTime.now().toUtc();
    await (update(customers)..where((c) => c.id.equals(customerId))).write(
      CustomersCompanion(
        loyaltyPoints: Value(customer.loyaltyPoints + points),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> deleteCustomer(String id) async {
    final now = DateTime.now().toUtc();
    await (update(customers)..where((c) => c.id.equals(id))).write(
      CustomersCompanion(
        deletedAt: Value(now),
        isActive: const Value(false),
        updatedAt: Value(now),
      ),
    );
  }

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _encode(Map<String, dynamic> value) {
    if (value.isEmpty) return '{}';
    return const JsonEncoder().convert(value);
  }
}
