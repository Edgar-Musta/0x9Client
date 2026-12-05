import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/db/app_database.dart';
import '../../core/domain/cart_models.dart';

/// Rebuilds a POS basket from a stored order. Held baskets and pipeline orders
/// use exactly the same reconstructed cart, so resuming one never invents a
/// different price, tax rule or unit.
Future<CartState> cartFromOrder(AppDatabase db, PosOrder order) async {
  final items = await db.salesDao.getOrderItems(order.id);
  final lines = <CartLine>[];
  final orderData = _decode(order.customData);

  for (final item in items) {
    final product = await db.catalogDao.getProduct(item.productId);
    if (product == null) continue;
    final data = _decode(item.customData);
    ProductVariant? variant;
    if (item.variantId != null) {
      variant = await (db.select(db.productVariants)
            ..where((v) => v.id.equals(item.variantId!)))
          .getSingleOrNull();
    }
    ProductUnit? unit;
    final unitId = data['unit_id'];
    if (unitId is String && unitId.isNotEmpty) {
      unit = await (db.select(db.productUnits)
            ..where((u) => u.id.equals(unitId)))
          .getSingleOrNull();
    }
    if (unit == null) {
      unit = await (db.select(db.productUnits)
            ..where((u) =>
                u.productId.equals(product.id) &
                u.isBase.equals(true) &
                u.deletedAt.isNull())
            ..limit(1))
          .getSingleOrNull();
    }
    TaxRule? taxRule;
    if (item.taxRuleId != null) {
      taxRule = await (db.select(db.taxRules)
            ..where((t) => t.id.equals(item.taxRuleId!)))
          .getSingleOrNull();
    }
    taxRule ??= await _defaultTaxRule(db);
    if (taxRule == null) {
      throw StateError('This catalog has no tax rule configured.');
    }
    final serials = <ProductSerial>[];
    final rawSerials = data['serial_ids'];
    if (rawSerials is List) {
      for (final id in rawSerials.whereType<String>()) {
        final serial = await (db.select(db.productSerials)
              ..where((s) => s.id.equals(id)))
            .getSingleOrNull();
        if (serial != null && serial.deletedAt == null) serials.add(serial);
      }
    }
    lines.add(CartLine(
      product: product,
      variant: variant,
      unit: unit,
      quantity: item.quantity,
      unitPrice: item.unitPrice,
      discount: item.discount,
      taxRule: taxRule,
      batchId: item.batchId,
      batchNumber: data['batch_number']?.toString(),
      serials: serials,
      customData: data,
    ));
  }

  Customer? customer;
  if (order.customerId != null) {
    customer = await db.catalogDao.getCustomer(order.customerId!);
  }
  PriceTier? tier;
  final tierId = orderData['price_tier_id'];
  if (tierId is String && tierId.isNotEmpty) {
    tier = await (db.select(db.priceTiers)
          ..where((t) => t.id.equals(tierId)))
        .getSingleOrNull();
  }
  final held = orderData['held'] == true;
  return CartState(
    lines: lines,
    customer: customer,
    tier: tier,
    orderDiscount: order.discountTotal,
    notes: order.notes ?? '',
    unitSpace: order.unitSpace,
    customData: orderData,
    heldOrderId: held ? order.id : null,
    sourceOrderId: held ? null : order.id,
    isQuotation: order.orderType == 'quotation',
  );
}

Future<TaxRule?> _defaultTaxRule(AppDatabase db) async {
  final rows = await (db.select(db.taxRules)
        ..where((t) => t.deletedAt.isNull() & t.isActive.equals(true))
        ..orderBy([(t) => OrderingTerm.desc(t.isDefault)])
        ..limit(1))
      .getSingleOrNull();
  return rows;
}

Map<String, dynamic> _decode(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    }
  } on FormatException {
    // A malformed blob is treated as empty.
  }
  return <String, dynamic>{};
}
