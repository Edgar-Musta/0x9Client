import '../db/app_database.dart';

/// A product with everything the POS grid needs to price and sell it.
class PosProduct {
  const PosProduct({
    required this.product,
    required this.variants,
    required this.units,
    required this.prices,
    required this.taxRule,
  });

  final Product product;
  final List<ProductVariant> variants;
  final List<ProductUnit> units;
  final List<ProductPrice> prices;
  final TaxRule taxRule;

  String get id => product.id;

  String get name => product.name;

  ProductUnit get baseUnit {
    for (final unit in units) {
      if (unit.isBase) return unit;
    }
    return ProductUnit(
      id: '',
      tenantId: product.tenantId,
      productId: product.id,
      name: product.baseUnit,
      abbreviation: product.baseUnit,
      conversionFactor: 1,
      isBase: true,
      createdAt: product.createdAt,
      syncStatus: 'synced',
      revision: product.revision,
      updatedAt: product.updatedAt,
    );
  }

  ProductUnit unitFor(String? unitId) {
    if (unitId == null) return baseUnit;
    for (final unit in units) {
      if (unit.id == unitId) return unit;
    }
    return baseUnit;
  }

  ProductVariant? variantFor(String? variantId) {
    if (variantId == null) return null;
    for (final variant in variants) {
      if (variant.id == variantId) return variant;
    }
    return null;
  }

  int priceFor({String? tierId, ProductVariant? variant}) {
    if (tierId != null) {
      for (final price in prices) {
        if (price.priceTierId == tierId) return price.price;
      }
    }
    if (variant != null && variant.defaultPrice > 0) {
      return variant.defaultPrice;
    }
    return product.defaultPrice;
  }
}

/// Aggregates stock buckets into the numbers the grid shows. Quantities are
/// always in base units.
class StockIndex {
  const StockIndex({
    this.productTotals = const <String, double>{},
    this.variantTotals = const <String, double>{},
    this.batchTotals = const <String, double>{},
  });

  final Map<String, double> productTotals;
  final Map<String, double> variantTotals;
  final Map<String, double> batchTotals;

  factory StockIndex.from(List<StockBalance> rows) {
    final productTotals = <String, double>{};
    final variantTotals = <String, double>{};
    final batchTotals = <String, double>{};
    for (final row in rows) {
      productTotals[row.productId] =
          (productTotals[row.productId] ?? 0) + row.quantity;
      if (row.variantId != null) {
        variantTotals[row.variantId!] =
            (variantTotals[row.variantId!] ?? 0) + row.quantity;
      }
      if (row.batchId != null) {
        batchTotals[row.batchId!] =
            (batchTotals[row.batchId!] ?? 0) + row.quantity;
      }
    }
    return StockIndex(
      productTotals: productTotals,
      variantTotals: variantTotals,
      batchTotals: batchTotals,
    );
  }

  double forProduct(String productId, {String? variantId}) {
    if (variantId != null && variantTotals.containsKey(variantId)) {
      return variantTotals[variantId] ?? 0;
    }
    return productTotals[productId] ?? 0;
  }

  double forBatch(String batchId) => batchTotals[batchId] ?? 0;
}
