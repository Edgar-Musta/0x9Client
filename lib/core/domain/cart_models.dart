import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

const Object _unset = Object();

/// One editable line on the POS counter. All money is whole shillings; only
/// quantities are decimal.
class CartLine {
  CartLine({
    String? key,
    required this.product,
    this.variant,
    this.unit,
    required this.quantity,
    required this.unitPrice,
    this.discount = 0,
    required this.taxRule,
    this.batchId,
    this.batchNumber,
    this.serials = const <ProductSerial>[],
    Map<String, dynamic> customData = const <String, dynamic>{},
  })  : key = key ?? const Uuid().v7(),
        customData = Map<String, dynamic>.unmodifiable(customData);

  final String key;
  final Product product;
  final ProductVariant? variant;
  final ProductUnit? unit;
  final double quantity;
  final int unitPrice;
  final int discount;
  final TaxRule taxRule;
  final String? batchId;
  final String? batchNumber;
  final List<ProductSerial> serials;
  final Map<String, dynamic> customData;

  String get displayName {
    final variantName = variant?.name.trim();
    if (variantName == null || variantName.isEmpty) return product.name;
    return '${product.name} · $variantName';
  }

  String get unitName => unit?.abbreviation ?? product.baseUnit;

  double get conversionFactor => unit?.conversionFactor ?? 1;

  /// Stock is always kept in the product's base unit.
  double get baseQuantity => quantity * conversionFactor;

  int get gross => (unitPrice * quantity).round();

  int get netAfterLineDiscount => math.max(0, gross - discount);

  Map<String, dynamic> toItemCustomData() {
    return <String, dynamic>{
      ...customData,
      'unit_id': unit?.id,
      'unit_conversion': conversionFactor,
      'serial_ids': serials.map((serial) => serial.id).toList(growable: false),
      if (batchNumber != null) 'batch_number': batchNumber,
      'product_name': product.name,
    };
  }

  CartLine copyWith({
    double? quantity,
    int? unitPrice,
    int? discount,
    List<ProductSerial>? serials,
    Map<String, dynamic>? customData,
    Object? variant = _unset,
    Object? unit = _unset,
    Object? batchId = _unset,
    Object? batchNumber = _unset,
  }) {
    return CartLine(
      key: key,
      product: product,
      variant: variant == _unset ? this.variant : variant as ProductVariant?,
      unit: unit == _unset ? this.unit : unit as ProductUnit?,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      discount: discount ?? this.discount,
      taxRule: taxRule,
      batchId: batchId == _unset ? this.batchId : batchId as String?,
      batchNumber: batchNumber == _unset
          ? this.batchNumber
          : batchNumber as String?,
      serials: serials ?? this.serials,
      customData: customData ?? this.customData,
    );
  }
}

class PricedLine {
  const PricedLine({
    required this.line,
    required this.discount,
    required this.taxAmount,
    required this.lineTotal,
    required this.net,
  });

  final CartLine line;

  /// Line discount plus this line's share of the order-level discount.
  final int discount;
  final int taxAmount;
  final int lineTotal;

  /// Amount after discount, before an exclusive tax is added.
  final int net;

  int get gross => line.gross;
}

/// Deterministic counter arithmetic shared by the cart, the stored order and
/// the documents. An order-level discount is allocated across lines so every
/// stored line reconciles: subtotal − discount + exclusive tax = total.
class CartPricing {
  const CartPricing({
    required this.lines,
    required this.subtotal,
    required this.discountTotal,
    required this.taxTotal,
    required this.total,
  });

  final List<PricedLine> lines;
  final int subtotal;
  final int discountTotal;
  final int taxTotal;
  final int total;

  static const CartPricing empty = CartPricing(
    lines: <PricedLine>[],
    subtotal: 0,
    discountTotal: 0,
    taxTotal: 0,
    total: 0,
  );

  factory CartPricing.of(List<CartLine> lines, {int orderDiscount = 0}) {
    if (lines.isEmpty) return empty;
    final grosses = lines.map((line) => line.gross).toList(growable: false);
    final lineDiscounts = <int>[
      for (var index = 0; index < lines.length; index++)
        math.min(lines[index].discount, grosses[index]),
    ];
    final postDiscount = <int>[
      for (var index = 0; index < lines.length; index++)
        grosses[index] - lineDiscounts[index],
    ];
    final totalPost = postDiscount.fold<int>(0, (sum, value) => sum + value);
    final requested = math.max(0, math.min(orderDiscount, totalPost));
    final allocated = List<int>.filled(lines.length, 0);

    if (requested > 0 && totalPost > 0) {
      final remainders = <(int, double)>[];
      var assigned = 0;
      for (var index = 0; index < lines.length; index++) {
        final exact = requested * postDiscount[index] / totalPost;
        final floor = exact.floor();
        allocated[index] = floor;
        assigned += floor;
        remainders.add((index, exact - floor));
      }
      remainders.sort((a, b) => b.$2.compareTo(a.$2));
      var remainder = requested - assigned;
      var cursor = 0;
      while (remainder > 0 && remainders.isNotEmpty) {
        final index = remainders[cursor % remainders.length].$1;
        if (allocated[index] < postDiscount[index]) {
          allocated[index]++;
          remainder--;
        }
        cursor++;
        if (cursor > remainders.length * 2 + requested) break;
      }
    }

    final priced = <PricedLine>[];
    var subtotal = 0;
    var discountTotal = 0;
    var taxTotal = 0;
    var total = 0;

    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final gross = grosses[index];
      final discount = lineDiscounts[index] + allocated[index];
      final net = math.max(0, gross - discount);
      final rate = line.taxRule.ratePercent;
      final int tax;
      final int lineTotal;
      if (line.taxRule.isInclusive) {
        tax = rate <= 0 ? 0 : (net * rate / (100 + rate)).round();
        lineTotal = net;
      } else {
        tax = rate <= 0 ? 0 : (net * rate / 100).round();
        lineTotal = net + tax;
      }
      priced.add(PricedLine(
        line: line,
        discount: discount,
        taxAmount: math.max(0, tax),
        lineTotal: lineTotal,
        net: net,
      ));
      subtotal += gross;
      discountTotal += discount;
      taxTotal += math.max(0, tax);
      total += lineTotal;
    }

    return CartPricing(
      lines: List<PricedLine>.unmodifiable(priced),
      subtotal: subtotal,
      discountTotal: discountTotal,
      taxTotal: taxTotal,
      total: total,
    );
  }

  int get itemCount => lines.length;

  double get quantityTotal => lines.fold<double>(
        0,
        (sum, line) => sum + line.line.quantity,
      );
}

class Tender {
  const Tender({
    required this.method,
    required this.amount,
    this.reference,
  });

  final PaymentMethod method;
  final int amount;
  final String? reference;

  bool get isCredit => method.methodType == 'credit';

  bool get isLoyalty => method.methodType == 'loyalty';

  bool get isCash => method.methodType == 'cash';
}

/// The cart is immutable so Riverpod never hands a half-updated basket to a
/// screen while a transaction is in flight.
class CartState {
  const CartState({
    this.lines = const <CartLine>[],
    this.customer,
    this.tier,
    this.orderDiscount = 0,
    this.notes = '',
    this.unitSpace,
    this.customData = const <String, dynamic>{},
    this.heldOrderId,
    this.sourceOrderId,
    this.isQuotation = false,
  });

  final List<CartLine> lines;
  final Customer? customer;
  final PriceTier? tier;
  final int orderDiscount;
  final String notes;
  final String? unitSpace;
  final Map<String, dynamic> customData;
  final String? heldOrderId;

  /// Set when the cart was loaded from a pipeline order that is being settled
  /// or edited. The writer updates that order instead of inserting a new one.
  final String? sourceOrderId;
  final bool isQuotation;

  CartPricing get pricing =>
      CartPricing.of(lines, orderDiscount: orderDiscount);

  bool get isEmpty => lines.isEmpty;

  CartState copyWith({
    List<CartLine>? lines,
    Object? customer = _unset,
    Object? tier = _unset,
    int? orderDiscount,
    String? notes,
    Object? unitSpace = _unset,
    Map<String, dynamic>? customData,
    Object? heldOrderId = _unset,
    Object? sourceOrderId = _unset,
    bool? isQuotation,
  }) {
    return CartState(
      lines: lines ?? this.lines,
      customer:
          customer == _unset ? this.customer : customer as Customer?,
      tier: tier == _unset ? this.tier : tier as PriceTier?,
      orderDiscount: orderDiscount ?? this.orderDiscount,
      notes: notes ?? this.notes,
      unitSpace:
          unitSpace == _unset ? this.unitSpace : unitSpace as String?,
      customData: customData ?? this.customData,
      heldOrderId:
          heldOrderId == _unset ? this.heldOrderId : heldOrderId as String?,
      sourceOrderId: sourceOrderId == _unset
          ? this.sourceOrderId
          : sourceOrderId as String?,
      isQuotation: isQuotation ?? this.isQuotation,
    );
  }
}
