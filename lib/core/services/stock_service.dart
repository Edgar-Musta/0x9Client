import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../shared/format/money.dart';
import '../db/app_database.dart';
import '../domain/stock_effect.dart';

/// Raised when a sale would take stock below zero (unless the business allows
/// negative stock). The message is shown to the cashier verbatim.
class StockIssue implements Exception {
  const StockIssue(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The batch a sale actually came out of, so the order line can remember it.
class StockDeduction {
  const StockDeduction({this.batchId, this.batchNumber});

  static const StockDeduction none = StockDeduction();

  final String? batchId;
  final String? batchNumber;
}

/// Writes the local stock ledger and the derived balance buckets.
///
/// The sign rules mirror `0x9Server/internal/syncengine/service.go` exactly:
/// inbound movements add, outbound movements subtract, and an adjustment keeps
/// the operator's sign. Movement rows themselves always store the positive
/// quantity the operator entered.
class StockService {
  StockService(this._db);

  final AppDatabase _db;

  static const Uuid _uuid = Uuid();
  static const double _epsilon = 0.000001;

  Future<Product?> _product(String id) {
    return (_db.select(_db.products)
          ..where((p) => p.id.equals(id)))
        .getSingleOrNull();
  }

  Future<List<ProductRecipe>> _recipes(String productId) {
    return (_db.select(_db.productRecipes)
          ..where((r) =>
              r.productId.equals(productId) & r.deletedAt.isNull()))
        .get();
  }

  /// Sellable quantity for the grid and for pre-check. Composite products
  /// report how many complete sets their components can make.
  Future<double> availableForSale(
    Product product, {
    required String branchId,
    String? variantId,
  }) async {
    if (!product.trackInventory) return double.infinity;
    final recipes = await _recipes(product.id);
    if (recipes.isEmpty) {
      return availableQuantity(
        branchId: branchId,
        productId: product.id,
        variantId: variantId,
      );
    }
    var result = double.infinity;
    for (final recipe in recipes) {
      final component = await _product(recipe.componentProductId);
      if (component == null || component.deletedAt != null) {
        return 0;
      }
      final componentAvailable = await availableQuantity(
        branchId: branchId,
        productId: component.id,
      );
      result = math.min(result, componentAvailable / recipe.quantity);
    }
    return result.isFinite ? math.max(0, result) : 0;
  }

  Future<double> availableQuantity({
    required String branchId,
    required String productId,
    String? variantId,
  }) async {
    final query = _db.select(_db.stockBalances)
      ..where((b) =>
          b.branchId.equals(branchId) &
          b.productId.equals(productId) &
          b.deletedAt.isNull());
    if (variantId == null) {
      query.where((b) => b.variantId.isNull());
    } else {
      query.where((b) => b.variantId.equals(variantId));
    }
    final rows = await query.get();
    return rows.fold<double>(0, (sum, row) => sum + row.quantity);
  }

  /// Deducts a sold quantity, spreading it FEFO across batches when the product
  /// is batch-tracked and no batch was explicitly chosen. Recipes deduct their
  /// components instead of the parent product.
  Future<StockDeduction> deductForSale({
    required String tenantId,
    required String branchId,
    required Product product,
    required double baseQuantity,
    String? variantId,
    String? batchId,
    String? referenceId,
    String? referenceType,
    String? userId,
    String? note,
    bool allowNegative = false,
  }) async {
    if (baseQuantity <= 0 || !product.trackInventory) {
      return StockDeduction.none;
    }
    return _db.transaction(() async {
      final recipes = await _recipes(product.id);
      if (recipes.isNotEmpty) {
        for (final recipe in recipes) {
          final component = await _product(recipe.componentProductId);
          if (component == null || component.deletedAt != null) {
            throw StockIssue(
              '${product.name} uses a component that no longer exists.',
            );
          }
          await _deductProduct(
            tenantId: tenantId,
            branchId: branchId,
            product: component,
            baseQuantity: recipe.quantity * baseQuantity,
            referenceId: referenceId,
            referenceType: referenceType,
            userId: userId,
            note: note ?? 'Component of ${product.name}',
            allowNegative: allowNegative,
          );
        }
        return StockDeduction.none;
      }
      return _deductProduct(
        tenantId: tenantId,
        branchId: branchId,
        product: product,
        baseQuantity: baseQuantity,
        variantId: variantId,
        batchId: batchId,
        referenceId: referenceId,
        referenceType: referenceType,
        userId: userId,
        note: note,
        allowNegative: allowNegative,
      );
    });
  }

  Future<StockDeduction> _deductProduct({
    required String tenantId,
    required String branchId,
    required Product product,
    required double baseQuantity,
    String? variantId,
    String? batchId,
    String? referenceId,
    String? referenceType,
    String? userId,
    String? note,
    required bool allowNegative,
  }) async {
    if (baseQuantity <= 0) return StockDeduction.none;

    if (product.hasBatches && batchId != null) {
      final batch = await (_db.select(_db.productBatches)
            ..where((b) => b.id.equals(batchId)))
          .getSingleOrNull();
      await _deductBucket(
        tenantId: tenantId,
        branchId: branchId,
        product: product,
        variantId: variantId,
        batchId: batchId,
        quantity: baseQuantity,
        referenceId: referenceId,
        referenceType: referenceType,
        userId: userId,
        note: note,
        allowNegative: allowNegative,
        batchLabel: batch?.batchNumber,
      );
      return StockDeduction(batchId: batchId, batchNumber: batch?.batchNumber);
    }

    if (!product.hasBatches) {
      await _deductBucket(
        tenantId: tenantId,
        branchId: branchId,
        product: product,
        variantId: variantId,
        batchId: null,
        quantity: baseQuantity,
        referenceId: referenceId,
        referenceType: referenceType,
        userId: userId,
        note: note,
        allowNegative: allowNegative,
      );
      return StockDeduction.none;
    }

    final batches = await _batchesFefo(
      branchId: branchId,
      productId: product.id,
      variantId: variantId,
    );
    var remaining = baseQuantity;
    String? primaryId;
    String? primaryNumber;

    for (final batch in batches) {
      if (remaining <= _epsilon) break;
      final take = math.min(remaining, batch.quantity);
      if (take <= _epsilon) continue;
      await _deductBucket(
        tenantId: tenantId,
        branchId: branchId,
        product: product,
        variantId: variantId,
        batchId: batch.batchId,
        quantity: take,
        referenceId: referenceId,
        referenceType: referenceType,
        userId: userId,
        note: note,
        allowNegative: allowNegative,
        batchLabel: batch.batchNumber,
      );
      primaryId ??= batch.batchId;
      primaryNumber ??= batch.batchNumber;
      remaining -= take;
    }

    if (remaining > _epsilon) {
      if (!allowNegative) {
        final available = baseQuantity - remaining;
        throw StockIssue(
          'Only ${formatQuantity(available)} ${product.baseUnit} of '
          '${product.name} left in stock.',
        );
      }
      await _deductBucket(
        tenantId: tenantId,
        branchId: branchId,
        product: product,
        variantId: variantId,
        batchId: null,
        quantity: remaining,
        referenceId: referenceId,
        referenceType: referenceType,
        userId: userId,
        note: note,
        allowNegative: true,
      );
    }

    return StockDeduction(batchId: primaryId, batchNumber: primaryNumber);
  }

  Future<void> _deductBucket({
    required String tenantId,
    required String branchId,
    required Product product,
    required double quantity,
    required bool allowNegative,
    String? variantId,
    String? batchId,
    String? referenceId,
    String? referenceType,
    String? userId,
    String? note,
    String? batchLabel,
  }) async {
    final bucket = await _findBucket(
      branchId: branchId,
      productId: product.id,
      variantId: variantId,
      batchId: batchId,
    );
    final available = bucket?.quantity ?? 0;
    if (!allowNegative && available + _epsilon < quantity) {
      final label = batchLabel == null ? product.name : '${product.name} ($batchLabel)';
      throw StockIssue(
        'Only ${formatQuantity(math.max(0, available))} ${product.baseUnit} '
        'of $label left in stock.',
      );
    }
    await _writeBucket(
      tenantId: tenantId,
      branchId: branchId,
      productId: product.id,
      variantId: variantId,
      batchId: batchId,
      existing: bucket,
      delta: -quantity,
      reorderLevel: product.reorderLevel,
    );
    await _writeMovement(
      tenantId: tenantId,
      branchId: branchId,
      productId: product.id,
      variantId: variantId,
      batchId: batchId,
      movementType: 'sale',
      quantity: quantity,
      unitCost: product.costPrice,
      referenceId: referenceId,
      referenceType: referenceType,
      userId: userId,
      note: note,
    );
  }

  /// Puts stock back after a return. The original batch is reused when known.
  Future<void> restoreForReturn({
    required String tenantId,
    required String branchId,
    required Product product,
    required double baseQuantity,
    String? variantId,
    String? batchId,
    String? referenceId,
    String? referenceType,
    String? userId,
    String? note,
  }) async {
    if (baseQuantity <= 0 || !product.trackInventory) return;
    await _db.transaction(() async {
      final recipes = await _recipes(product.id);
      if (recipes.isNotEmpty) {
        for (final recipe in recipes) {
          final component = await _product(recipe.componentProductId);
          if (component == null || component.deletedAt != null) continue;
          await _restoreBucket(
            tenantId: tenantId,
            branchId: branchId,
            product: component,
            quantity: recipe.quantity * baseQuantity,
            referenceId: referenceId,
            referenceType: referenceType,
            userId: userId,
            note: note,
          );
        }
        return;
      }
      await _restoreBucket(
        tenantId: tenantId,
        branchId: branchId,
        product: product,
        quantity: baseQuantity,
        variantId: variantId,
        batchId: batchId,
        referenceId: referenceId,
        referenceType: referenceType,
        userId: userId,
        note: note,
      );
    });
  }

  Future<void> _restoreBucket({
    required String tenantId,
    required String branchId,
    required Product product,
    required double quantity,
    String? variantId,
    String? batchId,
    String? referenceId,
    String? referenceType,
    String? userId,
    String? note,
  }) async {
    final bucket = await _findBucket(
      branchId: branchId,
      productId: product.id,
      variantId: variantId,
      batchId: batchId,
    );
    await _writeBucket(
      tenantId: tenantId,
      branchId: branchId,
      productId: product.id,
      variantId: variantId,
      batchId: batchId,
      existing: bucket,
      delta: quantity,
      reorderLevel: product.reorderLevel,
    );
    await _writeMovement(
      tenantId: tenantId,
      branchId: branchId,
      productId: product.id,
      variantId: variantId,
      batchId: batchId,
      movementType: 'sale_return',
      quantity: quantity,
      unitCost: product.costPrice,
      referenceId: referenceId,
      referenceType: referenceType,
      userId: userId,
      note: note,
    );
  }

  /// Opening stock and manual adjustments entered from the catalog.
  Future<void> recordEntry({
    required String tenantId,
    required String branchId,
    required Product product,
    required String movementType,
    required double quantity,
    String? variantId,
    String? batchId,
    int unitCost = 0,
    String? note,
    String? userId,
  }) async {
    if (movementType != 'opening_stock' && movementType != 'adjustment') {
      throw ArgumentError('That movement type is not entered by hand.');
    }
    if (quantity == 0) throw ArgumentError('Enter a quantity other than zero.');
    if (movementType == 'opening_stock' && quantity < 0) {
      throw ArgumentError('Opening stock cannot be negative.');
    }
    if (!product.trackInventory) return;
    await _db.transaction(() async {
      final bucket = await _findBucket(
        branchId: branchId,
        productId: product.id,
        variantId: variantId,
        batchId: batchId,
      );
      await _writeBucket(
        tenantId: tenantId,
        branchId: branchId,
        productId: product.id,
        variantId: variantId,
        batchId: batchId,
        existing: bucket,
        delta: stockEffect(movementType, quantity),
        reorderLevel: product.reorderLevel,
      );
      await _writeMovement(
        tenantId: tenantId,
        branchId: branchId,
        productId: product.id,
        variantId: variantId,
        batchId: batchId,
        movementType: movementType,
        quantity: quantity,
        unitCost: unitCost,
        note: note,
        userId: userId,
      );
    });
  }

  Future<void> markSerialsSold({
    required List<String> serialIds,
    required String orderItemId,
  }) async {
    if (serialIds.isEmpty) return;
    final now = DateTime.now().toUtc();
    for (final id in serialIds) {
      final serial = await (_db.select(_db.productSerials)
            ..where((s) => s.id.equals(id)))
          .getSingleOrNull();
      if (serial == null || serial.deletedAt != null) {
        throw const StockIssue('A selected serial no longer exists.');
      }
      if (serial.status != 'in_stock') {
        throw StockIssue('Serial ${serial.serialNumber} is not available.');
      }
      await (_db.update(_db.productSerials)..where((s) => s.id.equals(id)))
          .write(ProductSerialsCompanion(
        status: const Value('sold'),
        orderItemId: Value(orderItemId),
        updatedAt: Value(now),
      ));
    }
  }

  Future<void> restoreSerials(List<String> serialIds) async {
    if (serialIds.isEmpty) return;
    final now = DateTime.now().toUtc();
    for (final id in serialIds) {
      await (_db.update(_db.productSerials)..where((s) => s.id.equals(id)))
          .write(ProductSerialsCompanion(
        status: const Value('in_stock'),
        orderItemId: const Value(null),
        updatedAt: Value(now),
      ));
    }
  }

  Stream<List<ProductSerial>> watchAvailableSerials({
    required String productId,
    required String branchId,
    String? variantId,
  }) {
    final query = _db.select(_db.productSerials)
      ..where((s) =>
          s.productId.equals(productId) &
          s.status.equals('in_stock') &
          s.deletedAt.isNull() &
          (s.branchId.equals(branchId) | s.branchId.isNull()));
    if (variantId != null) {
      query.where((s) => s.variantId.equals(variantId));
    }
    query.orderBy([(s) => OrderingTerm.asc(s.serialNumber)]);
    return query.watch();
  }

  Future<List<_BatchBucket>> _batchesFefo({
    required String branchId,
    required String productId,
    String? variantId,
  }) async {
    final balance = _db.stockBalances;
    final batch = _db.productBatches;
    final query = _db.select(balance).join([
      leftOuterJoin(batch, batch.id.equalsExp(balance.batchId)),
    ])
      ..where(balance.branchId.equals(branchId) &
          balance.productId.equals(productId) &
          balance.batchId.isNotNull() &
          balance.deletedAt.isNull());
    if (variantId == null) {
      query.where(balance.variantId.isNull());
    } else {
      query.where(balance.variantId.equals(variantId));
    }
    final rows = await query.get();
    rows.sort((a, b) {
      final aExpiry = a.readTableOrNull(batch)?.expiryDate;
      final bExpiry = b.readTableOrNull(batch)?.expiryDate;
      if (aExpiry == null && bExpiry == null) {
        return (a.readTableOrNull(batch)?.createdAt ?? DateTime(0))
            .compareTo(b.readTableOrNull(batch)?.createdAt ?? DateTime(0));
      }
      if (aExpiry == null) return 1;
      if (bExpiry == null) return -1;
      return aExpiry.compareTo(bExpiry);
    });
    return [
      for (final row in rows)
        if (row.readTable(balance).batchId != null)
          _BatchBucket(
            batchId: row.readTable(balance).batchId!,
            batchNumber: row.readTableOrNull(batch)?.batchNumber ?? 'Batch',
            quantity: row.readTable(balance).quantity,
          ),
    ];
  }

  Future<StockBalance?> _findBucket({
    required String branchId,
    required String productId,
    String? variantId,
    String? batchId,
  }) async {
    final query = _db.select(_db.stockBalances)
      ..where((b) =>
          b.branchId.equals(branchId) &
          b.productId.equals(productId) &
          b.deletedAt.isNull());
    if (variantId == null) {
      query.where((b) => b.variantId.isNull());
    } else {
      query.where((b) => b.variantId.equals(variantId));
    }
    if (batchId == null) {
      query.where((b) => b.batchId.isNull());
    } else {
      query.where((b) => b.batchId.equals(batchId));
    }
    query.limit(1);
    return query.getSingleOrNull();
  }

  Future<void> _writeBucket({
    required String tenantId,
    required String branchId,
    required String productId,
    required double delta,
    required double reorderLevel,
    String? variantId,
    String? batchId,
    StockBalance? existing,
  }) async {
    final now = DateTime.now().toUtc();
    if (existing == null) {
      await _db.into(_db.stockBalances).insert(
        StockBalancesCompanion.insert(
          id: _uuid.v7(),
          tenantId: tenantId,
          branchId: branchId,
          productId: productId,
          variantId: Value(variantId),
          batchId: Value(batchId),
          quantity: Value(delta),
          reorderLevel: Value(reorderLevel),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return;
    }
    await (_db.update(_db.stockBalances)
          ..where((b) => b.id.equals(existing.id)))
        .write(StockBalancesCompanion(
      quantity: Value(existing.quantity + delta),
      reorderLevel: Value(reorderLevel),
      updatedAt: Value(now),
    ));
  }

  Future<void> _writeMovement({
    required String tenantId,
    required String branchId,
    required String productId,
    required String movementType,
    required double quantity,
    int unitCost = 0,
    String? variantId,
    String? batchId,
    String? referenceType,
    String? referenceId,
    String? note,
    String? userId,
  }) async {
    final rounded = double.parse(quantity.toStringAsFixed(6));
    if (rounded == 0) return;
    final now = DateTime.now().toUtc();
    await _db.into(_db.stockMovements).insert(
      StockMovementsCompanion.insert(
        id: _uuid.v7(),
        tenantId: tenantId,
        branchId: branchId,
        productId: productId,
        variantId: Value(variantId),
        batchId: Value(batchId),
        movementType: movementType,
        quantity: movementType == 'adjustment' ? rounded : rounded.abs(),
        unitCost: Value(unitCost),
        referenceType: Value(referenceType),
        referenceId: Value(referenceId),
        note: Value(note?.trim().isEmpty ?? true ? null : note!.trim()),
        userId: Value(userId),
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
}

class _BatchBucket {
  const _BatchBucket({
    required this.batchId,
    required this.batchNumber,
    required this.quantity,
  });

  final String batchId;
  final String batchNumber;
  final double quantity;
}
