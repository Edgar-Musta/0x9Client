import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../shared/format/money.dart';
import '../db/app_database.dart';
import '../domain/cart_models.dart';
import 'order_number_service.dart';
import 'stock_service.dart';

/// A business rule stopped the checkout. The message is safe to show as-is.
class CheckoutIssue implements Exception {
  const CheckoutIssue(this.message);

  final String message;

  @override
  String toString() => message;
}

class CheckoutResult {
  const CheckoutResult({
    required this.orderId,
    required this.orderNumber,
    required this.total,
    required this.amountPaid,
    required this.balanceDue,
    required this.changeDue,
    this.printTicket = false,
    this.notifyKitchen = false,
  });

  final String orderId;
  final String orderNumber;
  final int total;
  final int amountPaid;
  final int balanceDue;
  final int changeDue;

  /// The stage the order entered carries `print_ticket_on_enter`.
  final bool printTicket;

  /// The stage the order entered carries `notify_kitchen`.
  final bool notifyKitchen;
}

/// One line of a refund, always expressed as a positive quantity of the
/// original order line.
class RefundLine {
  const RefundLine({
    required this.item,
    required this.quantity,
    this.serials = const <ProductSerial>[],
  });

  final OrderItem item;
  final double quantity;
  final List<ProductSerial> serials;
}

class ReturnHistory {
  const ReturnHistory({
    required this.quantities,
    required this.amount,
  });

  static const ReturnHistory empty =
      ReturnHistory(quantities: <String, double>{}, amount: 0);

  /// Keyed by `productId|variantId`.
  final Map<String, double> quantities;
  final int amount;
}

/// The single write path for sales, held baskets, quotations, pipeline orders
/// and refunds.
///
/// Every method runs in one SQLite transaction, so an order, its lines, its
/// payments, the stock ledger and the customer's loyalty balance either all
/// commit or none of them do. The sync engine sees the same rows a moment later.
class CheckoutService {
  CheckoutService(this._db)
      : _numbers = OrderNumberService(_db),
        _stock = StockService(_db);

  final AppDatabase _db;
  final OrderNumberService _numbers;
  final StockService _stock;

  static const Uuid _uuid = Uuid();

  // ---------------------------------------------------------------- checkout

  /// Completes a counter sale immediately: the initial stage triggers run, the
  /// order moves straight to the paid stage, and stock leaves once.
  Future<CheckoutResult> checkout({
    required CartState cart,
    required RegisterShift shift,
    required AppUser user,
    required Tenant tenant,
    required WorkflowStage initialStage,
    required WorkflowStage paidStage,
    required List<Tender> tenders,
    required bool allowNegativeStock,
    required double loyaltyPointValue,
  }) {
    return _db.transaction(() async {
      final pricing = cart.pricing;
      if (pricing.lines.isEmpty) {
        throw const CheckoutIssue('Add at least one item before charging.');
      }
      final now = DateTime.now().toUtc();
      final orderId = _uuid.v7();
      final orderNumber = await _numbers.next('S');
      final triggers = _triggers(initialStage);
      final applied = await _applyTenders(
        tenders: tenders,
        due: pricing.total,
        customerId: cart.customer?.id,
        loyaltyPointValue: loyaltyPointValue,
        excludeOrderId: null,
      );
      final customData = <String, dynamic>{
        ...cart.customData,
        'price_tier_id': cart.tier?.id,
        'price_tier_name': cart.tier?.name,
        'cashier_id': user.id,
        'cashier_name': user.name,
        'stock_deducted': true,
        'is_quotation': false,
        'held': false,
        if (triggers['notify_kitchen'] == true) 'kitchen_notified': true,
      };

      await _db.salesDao.insertOrder(
        OrdersCompanion.insert(
          id: orderId,
          tenantId: tenant.id,
          branchId: shift.branchId,
          orderNumber: orderNumber,
          orderType: const Value('sale'),
          customerId: Value(cart.customer?.id),
          userId: Value(user.id),
          shiftId: Value(shift.id),
          unitSpace: Value(_clean(cart.unitSpace)),
          stageId: Value(paidStage.id),
          stageKey: Value(paidStage.stageKey),
          subtotal: Value(pricing.subtotal),
          discountTotal: Value(pricing.discountTotal),
          taxTotal: Value(pricing.taxTotal),
          total: Value(pricing.total),
          amountPaid: Value(applied.amountPaid),
          balanceDue: Value(applied.balanceDue(pricing.total)),
          changeDue: Value(applied.change),
          currency: Value(tenant.currency),
          notes: Value(_clean(cart.notes)),
          customData: Value(jsonEncode(customData)),
          placedAt: now,
          completedAt: Value(now),
          createdAt: now,
          updatedAt: now,
        ),
      );

      await _insertCartItems(
        orderId: orderId,
        tenantId: tenant.id,
        branchId: shift.branchId,
        pricing: pricing,
        deductStock: true,
        allowNegativeStock: allowNegativeStock,
        userId: user.id,
        reserveSerials: true,
      );

      await _insertPayments(orderId, tenant.id, user.id, applied, now);
      await _redeemLoyalty(applied.pointsUsed, cart.customer?.id);

      if (cart.heldOrderId != null) {
        await _discardHeldOrder(cart.heldOrderId!, now);
      }

      return CheckoutResult(
        orderId: orderId,
        orderNumber: orderNumber,
        total: pricing.total,
        amountPaid: applied.amountPaid,
        balanceDue: applied.balanceDue(pricing.total),
        changeDue: applied.change,
        printTicket: triggers['print_ticket_on_enter'] == true,
        notifyKitchen: triggers['notify_kitchen'] == true,
      );
    });
  }

  /// Sends an unpaid order to the pipeline at [stage]. The order is immediately
  /// visible on the board; stock only leaves when a stage asks for it.
  Future<CheckoutResult> sendToPipeline({
    required CartState cart,
    required RegisterShift shift,
    required AppUser user,
    required Tenant tenant,
    required WorkflowStage stage,
    required bool allowNegativeStock,
    required bool isInitialStage,
  }) {
    return _db.transaction(() async {
      final pricing = cart.pricing;
      if (pricing.lines.isEmpty) {
        throw const CheckoutIssue('Add at least one item first.');
      }
      final now = DateTime.now().toUtc();
      final orderId = _uuid.v7();
      final orderNumber = await _numbers.next('S');
      final triggers = _triggers(stage);
      final deduct = isInitialStage && triggers['deduct_stock_on_enter'] == true;
      final customData = <String, dynamic>{
        ...cart.customData,
        'price_tier_id': cart.tier?.id,
        'price_tier_name': cart.tier?.name,
        'cashier_id': user.id,
        'cashier_name': user.name,
        'stock_deducted': deduct,
        'held': false,
        'is_quotation': false,
        if (triggers['notify_kitchen'] == true) 'kitchen_notified': true,
      };

      await _db.salesDao.insertOrder(
        OrdersCompanion.insert(
          id: orderId,
          tenantId: tenant.id,
          branchId: shift.branchId,
          orderNumber: orderNumber,
          orderType: const Value('sale'),
          customerId: Value(cart.customer?.id),
          userId: Value(user.id),
          shiftId: Value(shift.id),
          unitSpace: Value(_clean(cart.unitSpace)),
          stageId: Value(stage.id),
          stageKey: Value(stage.stageKey),
          subtotal: Value(pricing.subtotal),
          discountTotal: Value(pricing.discountTotal),
          taxTotal: Value(pricing.taxTotal),
          total: Value(pricing.total),
          amountPaid: const Value(0),
          balanceDue: Value(pricing.total),
          changeDue: const Value(0),
          currency: Value(tenant.currency),
          notes: Value(_clean(cart.notes)),
          customData: Value(jsonEncode(customData)),
          placedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

      await _insertCartItems(
        orderId: orderId,
        tenantId: tenant.id,
        branchId: shift.branchId,
        pricing: pricing,
        deductStock: deduct,
        allowNegativeStock: allowNegativeStock,
        userId: user.id,
        reserveSerials: true,
      );

      if (cart.heldOrderId != null) {
        await _discardHeldOrder(cart.heldOrderId!, now);
      }

      return CheckoutResult(
        orderId: orderId,
        orderNumber: orderNumber,
        total: pricing.total,
        amountPaid: 0,
        balanceDue: pricing.total,
        changeDue: 0,
        printTicket: triggers['print_ticket_on_enter'] == true,
        notifyKitchen: triggers['notify_kitchen'] == true,
      );
    });
  }

  Future<CheckoutResult> holdCart({
    required CartState cart,
    required RegisterShift shift,
    required AppUser user,
    required Tenant tenant,
  }) {
    return _db.transaction(() async {
      final pricing = cart.pricing;
      if (pricing.lines.isEmpty) {
        throw const CheckoutIssue('Add at least one item before holding.');
      }
      final now = DateTime.now().toUtc();
      final orderId = _uuid.v7();
      final orderNumber = await _numbers.next('H');
      final customData = <String, dynamic>{
        ...cart.customData,
        'price_tier_id': cart.tier?.id,
        'price_tier_name': cart.tier?.name,
        'cashier_id': user.id,
        'cashier_name': user.name,
        'held': true,
        'stock_deducted': false,
        'is_quotation': false,
      };
      await _db.salesDao.insertOrder(
        OrdersCompanion.insert(
          id: orderId,
          tenantId: tenant.id,
          branchId: shift.branchId,
          orderNumber: orderNumber,
          orderType: const Value('sale'),
          customerId: Value(cart.customer?.id),
          userId: Value(user.id),
          shiftId: Value(shift.id),
          unitSpace: Value(_clean(cart.unitSpace)),
          subtotal: Value(pricing.subtotal),
          discountTotal: Value(pricing.discountTotal),
          taxTotal: Value(pricing.taxTotal),
          total: Value(pricing.total),
          amountPaid: const Value(0),
          balanceDue: Value(pricing.total),
          changeDue: const Value(0),
          currency: Value(tenant.currency),
          notes: Value(_clean(cart.notes)),
          customData: Value(jsonEncode(customData)),
          placedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _insertCartItems(
        orderId: orderId,
        tenantId: tenant.id,
        branchId: shift.branchId,
        pricing: pricing,
        deductStock: false,
        allowNegativeStock: true,
        userId: user.id,
        reserveSerials: false,
      );
      return CheckoutResult(
        orderId: orderId,
        orderNumber: orderNumber,
        total: pricing.total,
        amountPaid: 0,
        balanceDue: pricing.total,
        changeDue: 0,
      );
    });
  }

  /// A quotation is a document, not a commitment: no stock moves, no serials
  /// are reserved, and no payment exists. It is excluded from the pipeline
  /// because its order type is `quotation`.
  Future<CheckoutResult> saveQuotation({
    required CartState cart,
    required AppUser user,
    required Tenant tenant,
    required Branch branch,
    required WorkflowStage initialStage,
  }) {
    return _db.transaction(() async {
      final pricing = cart.pricing;
      if (pricing.lines.isEmpty) {
        throw const CheckoutIssue('Add at least one item first.');
      }
      final branchId = branch.id;
      final now = DateTime.now().toUtc();
      final orderId = _uuid.v7();
      final orderNumber = await _numbers.next('Q');
      final customData = <String, dynamic>{
        ...cart.customData,
        'price_tier_id': cart.tier?.id,
        'price_tier_name': cart.tier?.name,
        'cashier_id': user.id,
        'cashier_name': user.name,
        'is_quotation': true,
        'stock_deducted': false,
        'held': false,
      };
      await _db.salesDao.insertOrder(
        OrdersCompanion.insert(
          id: orderId,
          tenantId: tenant.id,
          branchId: branchId,
          orderNumber: orderNumber,
          orderType: const Value('quotation'),
          customerId: Value(cart.customer?.id),
          userId: Value(user.id),
          unitSpace: Value(_clean(cart.unitSpace)),
          stageId: Value(initialStage.id),
          stageKey: Value(initialStage.stageKey),
          subtotal: Value(pricing.subtotal),
          discountTotal: Value(pricing.discountTotal),
          taxTotal: Value(pricing.taxTotal),
          total: Value(pricing.total),
          amountPaid: const Value(0),
          balanceDue: Value(pricing.total),
          changeDue: const Value(0),
          currency: Value(tenant.currency),
          notes: Value(_clean(cart.notes)),
          customData: Value(jsonEncode(customData)),
          placedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _insertCartItems(
        orderId: orderId,
        tenantId: tenant.id,
        branchId: branchId,
        pricing: pricing,
        deductStock: false,
        allowNegativeStock: true,
        userId: user.id,
        reserveSerials: false,
      );
      return CheckoutResult(
        orderId: orderId,
        orderNumber: orderNumber,
        total: pricing.total,
        amountPaid: 0,
        balanceDue: pricing.total,
        changeDue: 0,
      );
    });
  }

  // ---------------------------------------------------------------- settling

  /// Takes payment for an order that is already on the pipeline and closes it.
  Future<CheckoutResult> settleOrder({
    required String orderId,
    required RegisterShift shift,
    required AppUser user,
    required Tenant tenant,
    required WorkflowStage paidStage,
    required List<Tender> tenders,
    required bool allowNegativeStock,
    required double loyaltyPointValue,
  }) {
    return _db.transaction(() async {
      final order = await _db.salesDao.getOrder(orderId);
      if (order == null || order.deletedAt != null) {
        throw const CheckoutIssue('That order no longer exists.');
      }
      if (order.orderType != 'sale') {
        throw const CheckoutIssue('Only a sale can be settled.');
      }
      if (order.cancelledAt != null) {
        throw const CheckoutIssue('That order was cancelled.');
      }
      final payments = await _db.salesDao.getOrderPayments(orderId);
      var covered = 0;
      var completedAlready = 0;
      for (final payment in payments) {
        covered += payment.amount;
        if (payment.status == 'completed') completedAlready += payment.amount;
      }
      final remaining = math.max(0, order.total - covered);
      if (remaining == 0) {
        throw const CheckoutIssue('That order is already fully covered.');
      }
      final applied = await _applyTenders(
        tenders: tenders,
        due: remaining,
        customerId: order.customerId,
        loyaltyPointValue: loyaltyPointValue,
        excludeOrderId: orderId,
      );
      final now = DateTime.now().toUtc();
      await _insertPayments(orderId, tenant.id, user.id, applied, now);
      await _redeemLoyalty(applied.pointsUsed, order.customerId);

      final newPaid = completedAlready + applied.amountPaid;
      final balanceDue = math.max(0, order.total - newPaid);
      final stage = paidStage;
      await _db.salesDao.updateOrder(
        orderId,
        OrdersCompanion(
          shiftId: Value(order.shiftId ?? shift.id),
          stageId: Value(stage.id),
          stageKey: Value(stage.stageKey),
          amountPaid: Value(newPaid),
          balanceDue: Value(balanceDue),
          changeDue: Value(order.changeDue + applied.change),
          completedAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await deductStockForOrder(
        orderId: orderId,
        tenantId: tenant.id,
        branchId: order.branchId,
        userId: user.id,
        allowNegativeStock: allowNegativeStock,
      );

      return CheckoutResult(
        orderId: orderId,
        orderNumber: order.orderNumber,
        total: order.total,
        amountPaid: newPaid,
        balanceDue: balanceDue,
        changeDue: applied.change,
      );
    });
  }

  /// Collects an outstanding credit balance later, from the sales screen.
  Future<void> collectBalance({
    required String orderId,
    required AppUser user,
    required Tender tender,
    required double loyaltyPointValue,
  }) async {
    await _db.transaction(() async {
      final order = await _db.salesDao.getOrder(orderId);
      if (order == null || order.cancelledAt != null || order.deletedAt != null) {
        throw const CheckoutIssue('That sale is not open.');
      }
      if (tender.isCredit) {
        throw const CheckoutIssue('Choose the method the customer is paying with.');
      }
      if (order.balanceDue <= 0) {
        throw const CheckoutIssue('That sale has no balance left.');
      }
      final applied = await _applyTenders(
        tenders: [tender],
        due: order.balanceDue,
        customerId: order.customerId,
        loyaltyPointValue: loyaltyPointValue,
        excludeOrderId: orderId,
      );
      final now = DateTime.now().toUtc();
      await _insertPayments(orderId, order.tenantId, user.id, applied, now);
      await _redeemLoyalty(applied.pointsUsed, order.customerId);
      final paid = order.amountPaid + applied.amountPaid;
      await _db.salesDao.updateOrder(
        orderId,
        OrdersCompanion(
          amountPaid: Value(paid),
          balanceDue: Value(math.max(0, order.total - paid)),
          changeDue: Value(order.changeDue + applied.change),
          updatedAt: Value(now),
        ),
      );
    });
  }

  // ----------------------------------------------------------------- refunds

  Future<ReturnHistory> returnHistory(String originalOrderId) async {
    final returns = await _db.salesDao.getOrders(orderType: 'return');
    final quantities = <String, double>{};
    var amount = 0;
    for (final order in returns) {
      final data = _decode(order.customData);
      if (data['original_order_id'] != originalOrderId) continue;
      amount += order.total;
      final items = await _db.salesDao.getOrderItems(order.id);
      for (final item in items) {
        final key = '${item.productId}|${item.variantId ?? ''}';
        quantities[key] = (quantities[key] ?? 0) + item.quantity;
      }
    }
    return ReturnHistory(quantities: quantities, amount: amount);
  }

  /// Records a refund against a completed sale, restores stock and serials, and
  /// writes the positive-valued return order the server expects.
  Future<CheckoutResult> refund({
    required String originalOrderId,
    required List<RefundLine> lines,
    required RegisterShift shift,
    required AppUser user,
    required Tenant tenant,
    required PaymentMethod refundMethod,
    String? reference,
    String? notes,
    required double loyaltyPointValue,
  }) {
    return _db.transaction(() async {
      if (lines.isEmpty) {
        throw const CheckoutIssue('Choose at least one item to return.');
      }
      final original = await _db.salesDao.getOrder(originalOrderId);
      if (original == null || original.orderType != 'sale') {
        throw const CheckoutIssue('That sale no longer exists.');
      }
      if (original.cancelledAt != null) {
        throw const CheckoutIssue('A cancelled sale cannot be returned.');
      }
      if (refundMethod.methodType == 'credit') {
        throw const CheckoutIssue(
          'A refund must pay the customer, not add credit.',
        );
      }
      if (refundMethod.requiresReference &&
          (reference == null || reference.trim().isEmpty)) {
        throw CheckoutIssue('Enter the ${refundMethod.name} reference.');
      }
      final history = await returnHistory(originalOrderId);
      final originalItems = await _db.salesDao.getOrderItems(originalOrderId);
      final byId = {for (final item in originalItems) item.id: item};
      final originalReturned =
          original.total <= 0 ? 0 : history.amount;

      var subtotal = 0;
      var discountTotal = 0;
      var taxTotal = 0;
      var total = 0;
      final prepared = <_RefundPrepared>[];

      for (final line in lines) {
        final item = byId[line.item.id];
        if (item == null) {
          throw const CheckoutIssue('A refund line does not belong to this sale.');
        }
        final key = '${item.productId}|${item.variantId ?? ''}';
        final already = history.quantities[key] ?? 0;
        final remainingQty = item.quantity - already;
        if (line.quantity <= 0 || line.quantity > remainingQty + 0.000001) {
          throw CheckoutIssue(
            'Only ${formatQuantity(math.max(0, remainingQty))} of '
            '${item.description} can still be returned.',
          );
        }
        final product = await (_db.select(_db.products)
              ..where((p) => p.id.equals(item.productId)))
            .getSingleOrNull();
        if (product == null) {
          throw const CheckoutIssue('A returned product no longer exists.');
        }
        if (product.hasSerials) {
          final whole = line.quantity == line.quantity.roundToDouble();
          if (!whole || line.serials.length != line.quantity.round()) {
            throw CheckoutIssue(
              'Select ${line.quantity.round()} serial number(s) for '
              '${item.description}.',
            );
          }
        }
        final ratio = line.quantity / item.quantity;
        final gross = (item.unitPrice * line.quantity).round();
        final lineDiscount = (item.discount * ratio).round();
        final lineTax = (item.taxAmount * ratio).round();
        final lineTotal = (item.lineTotal * ratio).round();
        subtotal += gross;
        discountTotal += lineDiscount;
        taxTotal += lineTax;
        total += lineTotal;
        prepared.add(_RefundPrepared(
          original: item,
          product: product,
          quantity: line.quantity,
          discount: lineDiscount,
          tax: lineTax,
          lineTotal: lineTotal,
          serials: line.serials,
        ));
      }

      if (total + originalReturned > original.total) {
        throw CheckoutIssue(
          'The refund cannot exceed the ${formatUgx(original.total)} sale.',
        );
      }

      final now = DateTime.now().toUtc();
      final returnId = _uuid.v7();
      final returnNumber = await _numbers.next('R');
      final customData = <String, dynamic>{
        'original_order_id': original.id,
        'original_order_number': original.orderNumber,
        'cashier_id': user.id,
        'cashier_name': user.name,
        'stock_restored': true,
      };
      await _db.salesDao.insertOrder(
        OrdersCompanion.insert(
          id: returnId,
          tenantId: tenant.id,
          branchId: original.branchId,
          orderNumber: returnNumber,
          orderType: const Value('return'),
          customerId: Value(original.customerId),
          userId: Value(user.id),
          shiftId: Value(shift.id),
          subtotal: Value(subtotal),
          discountTotal: Value(discountTotal),
          taxTotal: Value(taxTotal),
          total: Value(total),
          amountPaid: Value(total),
          balanceDue: const Value(0),
          changeDue: const Value(0),
          currency: Value(tenant.currency),
          notes: Value(_clean(notes) ?? 'Return of ${original.orderNumber}'),
          customData: Value(jsonEncode(customData)),
          placedAt: now,
          completedAt: Value(now),
          createdAt: now,
          updatedAt: now,
        ),
      );

      final itemRows = <OrderItemsCompanion>[];
      for (final refund in prepared) {
        final itemId = _uuid.v7();
        final originalData = _decode(refund.original.customData);
        final conversion = _double(originalData['unit_conversion'], 1);
        itemRows.add(
          OrderItemsCompanion.insert(
            id: itemId,
            tenantId: tenant.id,
            orderId: returnId,
            productId: refund.original.productId,
            variantId: Value(refund.original.variantId),
            batchId: Value(refund.original.batchId),
            description: refund.original.description,
            unitName: Value(refund.original.unitName),
            quantity: refund.quantity,
            unitPrice: refund.original.unitPrice,
            discount: Value(refund.discount),
            taxRuleId: Value(refund.original.taxRuleId),
            taxRatePercent: Value(refund.original.taxRatePercent),
            taxInclusive: Value(refund.original.taxInclusive),
            taxAmount: Value(refund.tax),
            lineTotal: refund.lineTotal,
            customData: Value(jsonEncode(<String, dynamic>{
              ...originalData,
              'original_order_item_id': refund.original.id,
              'returned_serial_ids':
                  refund.serials.map((serial) => serial.id).toList(),
            })),
            createdAt: now,
            updatedAt: now,
          ),
        );
        await _stock.restoreForReturn(
          tenantId: tenant.id,
          branchId: original.branchId,
          product: refund.product,
          baseQuantity: refund.quantity * (conversion <= 0 ? 1 : conversion),
          variantId: refund.original.variantId,
          batchId: refund.original.batchId,
          referenceId: returnId,
          referenceType: 'order',
          userId: user.id,
          note: 'Refund ${original.orderNumber}',
        );
        await _stock.restoreSerials(
          refund.serials.map((serial) => serial.id).toList(growable: false),
        );
      }
      await _db.salesDao.insertOrderItems(itemRows);

      if (total > 0) {
        await _db.salesDao.insertOrderPayments([
          OrderPaymentsCompanion.insert(
            id: _uuid.v7(),
            tenantId: tenant.id,
            orderId: returnId,
            paymentMethodId: refundMethod.id,
            amount: total,
            reference: Value(_clean(reference)),
            status: const Value('completed'),
            paidAt: now,
            userId: Value(user.id),
            createdAt: now,
            updatedAt: now,
          ),
        ]);
      }
      if (refundMethod.methodType == 'loyalty' && total > 0) {
        if (original.customerId == null) {
          throw const CheckoutIssue(
            'A loyalty refund needs the customer on the original sale.',
          );
        }
        if (loyaltyPointValue <= 0) {
          throw const CheckoutIssue('Loyalty points are not configured.');
        }
        await _adjustPoints(original.customerId!, total / loyaltyPointValue);
      }

      return CheckoutResult(
        orderId: returnId,
        orderNumber: returnNumber,
        total: total,
        amountPaid: total,
        balanceDue: 0,
        changeDue: 0,
      );
    });
  }

  // ----------------------------------------------------------------- helpers

  Future<void> _insertCartItems({
    required String orderId,
    required String tenantId,
    required String branchId,
    required CartPricing pricing,
    required bool deductStock,
    required bool allowNegativeStock,
    required String userId,
    required bool reserveSerials,
  }) async {
    final now = DateTime.now().toUtc();
    for (final priced in pricing.lines) {
      final line = priced.line;
      final product = await _freshProduct(line);
      if (product.hasSerials && reserveSerials) {
        final whole = line.quantity == line.quantity.roundToDouble();
        if (!whole || line.serials.length != line.quantity.round()) {
          throw CheckoutIssue(
            'Scan ${line.quantity.round()} serial number(s) for '
            '${product.name}.',
          );
        }
      }
      StockDeduction deduction = StockDeduction.none;
      if (deductStock) {
        deduction = await _stock.deductForSale(
          tenantId: tenantId,
          branchId: branchId,
          product: product,
          baseQuantity: line.baseQuantity,
          variantId: line.variant?.id,
          batchId: line.batchId,
          referenceId: orderId,
          referenceType: 'order',
          userId: userId,
          allowNegative: allowNegativeStock,
        );
      }
      final itemId = _uuid.v7();
      await _db.salesDao.insertOrderItems([
        OrderItemsCompanion.insert(
          id: itemId,
          tenantId: tenantId,
          orderId: orderId,
          productId: product.id,
          variantId: Value(line.variant?.id),
          batchId: Value(line.batchId ?? deduction.batchId),
          description: line.displayName,
          unitName: Value(line.unitName),
          quantity: line.quantity,
          unitPrice: line.unitPrice,
          discount: Value(priced.discount),
          taxRuleId: Value(line.taxRule.id),
          taxRatePercent: Value(line.taxRule.ratePercent),
          taxInclusive: Value(line.taxRule.isInclusive),
          taxAmount: Value(priced.taxAmount),
          lineTotal: priced.lineTotal,
          customData: Value(jsonEncode(<String, dynamic>{
            ...line.toItemCustomData(),
            if (deduction.batchNumber != null)
              'batch_number': deduction.batchNumber,
            'product_name': product.name,
          })),
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      if (reserveSerials && line.serials.isNotEmpty) {
        await _stock.markSerialsSold(
          serialIds:
              line.serials.map((serial) => serial.id).toList(growable: false),
          orderItemId: itemId,
        );
      }
    }
  }

  Future<Product> _freshProduct(CartLine line) async {
    final product = await (_db.select(_db.products)
          ..where((p) => p.id.equals(line.product.id)))
        .getSingleOrNull();
    if (product == null || product.deletedAt != null) {
      throw CheckoutIssue('${line.product.name} is no longer available.');
    }
    if (!product.isActive) {
      throw CheckoutIssue('${product.name} has been switched off.');
    }
    return product;
  }

  /// Deducts stock for an order that was created before a deducting stage was
  /// reached. Runs exactly once thanks to the `stock_deducted` flag stored in
  /// the order's custom data.
  Future<void> deductStockForOrder({
    required String orderId,
    required String tenantId,
    required String branchId,
    required String userId,
    required bool allowNegativeStock,
  }) async {
    final order = await _db.salesDao.getOrder(orderId);
    if (order == null) return;
    final data = _decode(order.customData);
    if (data['stock_deducted'] == true) return;
    final items = await _db.salesDao.getOrderItems(orderId);
    for (final item in items) {
      final product = await (_db.select(_db.products)
            ..where((p) => p.id.equals(item.productId)))
          .getSingleOrNull();
      if (product == null || product.deletedAt != null) {
        throw CheckoutIssue('${item.description} is no longer in the catalog.');
      }
      final itemData = _decode(item.customData);
      final conversion = _double(itemData['unit_conversion'], 1);
      await _stock.deductForSale(
        tenantId: tenantId,
        branchId: branchId,
        product: product,
        baseQuantity: item.quantity * (conversion <= 0 ? 1 : conversion),
        variantId: item.variantId,
        batchId: item.batchId,
        referenceId: orderId,
        referenceType: 'order',
        userId: userId,
        allowNegative: allowNegativeStock,
      );
    }
    data['stock_deducted'] = true;
    await _db.salesDao.updateOrder(
      orderId,
      OrdersCompanion(
        customData: Value(jsonEncode(data)),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  Future<_AppliedTenders> _applyTenders({
    required List<Tender> tenders,
    required int due,
    required String? customerId,
    required double loyaltyPointValue,
    required String? excludeOrderId,
  }) async {
    if (due <= 0) return const _AppliedTenders();
    final customer = customerId == null
        ? null
        : await _db.catalogDao.getCustomer(customerId);
    if (customerId != null && customer == null) {
      throw const CheckoutIssue('That customer no longer exists.');
    }
    var remaining = due;
    var change = 0;
    var points = 0.0;
    var credit = 0;
    final applied = <_AppliedTender>[];

    for (final tender in tenders.where((tender) => !tender.isCredit)) {
      if (tender.amount <= 0) continue;
      if (tender.method.requiresReference &&
          (tender.reference == null || tender.reference!.trim().isEmpty)) {
        throw CheckoutIssue('Enter the ${tender.method.name} reference.');
      }
      final take = math.min(tender.amount, remaining);
      if (take <= 0) continue;
      if (tender.isLoyalty) {
        if (customer == null) {
          throw const CheckoutIssue('Choose a customer to redeem points.');
        }
        if (loyaltyPointValue <= 0) {
          throw const CheckoutIssue('Loyalty points are not configured.');
        }
        points += take / loyaltyPointValue;
      }
      if (tender.isCash && tender.amount > take) {
        change += tender.amount - take;
      }
      applied.add(_AppliedTender(
        method: tender.method,
        amount: take,
        reference: _clean(tender.reference),
        status: 'completed',
      ));
      remaining -= take;
    }

    for (final tender in tenders.where((tender) => tender.isCredit)) {
      if (tender.amount <= 0) continue;
      if (customer == null) {
        throw const CheckoutIssue('Choose a customer for a credit sale.');
      }
      final take = math.min(tender.amount, remaining);
      if (take <= 0) continue;
      if (customer.creditLimit <= 0) {
        throw const CheckoutIssue(
          'That customer has no credit limit. Set one in Customers.',
        );
      }
      var outstanding = await _db.salesDao.outstandingCredit(customer.id);
      if (excludeOrderId != null) {
        final existing = await _db.salesDao.getOrder(excludeOrderId);
        if (existing != null) outstanding -= existing.balanceDue;
      }
      if (outstanding + credit + take > customer.creditLimit) {
        final available = math.max(0, customer.creditLimit - outstanding - credit);
        throw CheckoutIssue(
          'Credit limit exceeded. ${formatUgx(available)} is available.',
        );
      }
      credit += take;
      applied.add(_AppliedTender(
        method: tender.method,
        amount: take,
        reference: _clean(tender.reference),
        status: 'pending',
      ));
      remaining -= take;
    }

    if (points > 0) {
      if (customer == null || points > customer.loyaltyPoints + 0.000001) {
        throw CheckoutIssue(
          'The customer only has ${formatPoints(customer?.loyaltyPoints ?? 0)} '
          'points.',
        );
      }
    }
    if (remaining > 0) {
      throw CheckoutIssue(
        'Collect ${formatUgx(remaining)} more to complete this sale.',
      );
    }
    return _AppliedTenders(
      payments: applied,
      amountPaid: applied
          .where((payment) => payment.status == 'completed')
          .fold<int>(0, (sum, payment) => sum + payment.amount),
      change: change,
      pointsUsed: points,
    );
  }

  Future<void> _insertPayments(
    String orderId,
    String tenantId,
    String userId,
    _AppliedTenders applied,
    DateTime now,
  ) async {
    if (applied.payments.isEmpty) return;
    await _db.salesDao.insertOrderPayments([
      for (final payment in applied.payments)
        OrderPaymentsCompanion.insert(
          id: _uuid.v7(),
          tenantId: tenantId,
          orderId: orderId,
          paymentMethodId: payment.method.id,
          amount: payment.amount,
          reference: Value(payment.reference),
          status: Value(payment.status),
          paidAt: now,
          userId: Value(userId),
          createdAt: now,
          updatedAt: now,
        ),
    ]);
  }

  Future<void> _redeemLoyalty(double points, String? customerId) async {
    if (points <= 0 || customerId == null) return;
    await _adjustPoints(customerId, -points);
  }

  Future<void> _adjustPoints(String customerId, double delta) async {
    final customer = await _db.catalogDao.getCustomer(customerId);
    if (customer == null) return;
    final next = customer.loyaltyPoints + delta;
    if (next < -0.000001) {
      throw const CheckoutIssue('The customer does not have enough points.');
    }
    await (_db.update(_db.customers)..where((c) => c.id.equals(customerId)))
        .write(CustomersCompanion(
      loyaltyPoints: Value(math.max(0, next)),
      updatedAt: Value(DateTime.now().toUtc()),
    ));
  }

  Future<void> _discardHeldOrder(String orderId, DateTime now) async {
    await _db.salesDao.updateOrder(
      orderId,
      OrdersCompanion(
        deletedAt: Value(now),
        cancelledAt: Value(now),
        notes: const Value('Resumed at the counter'),
        updatedAt: Value(now),
      ),
    );
  }

  Map<String, bool> _triggers(WorkflowStage stage) {
    final raw = _decode(stage.triggers);
    return {
      for (final entry in raw.entries)
        if (entry.value is bool) entry.key: entry.value as bool,
    };
  }

  static Map<String, dynamic> _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } on FormatException {
      // A malformed blob is treated as empty rather than crashing a sale.
    }
    return <String, dynamic>{};
  }

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static double _double(Object? value, double fallback) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }
}

class _AppliedTender {
  const _AppliedTender({
    required this.method,
    required this.amount,
    required this.status,
    this.reference,
  });

  final PaymentMethod method;
  final int amount;
  final String? reference;
  final String status;
}

class _AppliedTenders {
  const _AppliedTenders({
    this.payments = const <_AppliedTender>[],
    this.amountPaid = 0,
    this.change = 0,
    this.pointsUsed = 0,
  });

  final List<_AppliedTender> payments;
  final int amountPaid;
  final int change;
  final double pointsUsed;

  int balanceDue(int total) => math.max(0, total - amountPaid);
}

class _RefundPrepared {
  const _RefundPrepared({
    required this.original,
    required this.product,
    required this.quantity,
    required this.discount,
    required this.tax,
    required this.lineTotal,
    required this.serials,
  });

  final OrderItem original;
  final Product product;
  final double quantity;
  final int discount;
  final int tax;
  final int lineTotal;
  final List<ProductSerial> serials;
}
