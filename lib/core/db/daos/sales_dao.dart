import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';

/// Read and write access for orders, payments and register shifts.
///
/// Every method here is safe to call inside a larger transaction: callers that
/// need an order, its lines, its payments and the stock effect to land together
/// open the transaction in the service layer.
class SalesDao extends DatabaseAccessor<AppDatabase> {
  SalesDao(super.db);

  static const Uuid _uuid = Uuid();

  // ------------------------------------------------------------------ orders

  Stream<List<PosOrder>> watchOrders({
    String? branchId,
    String? orderType,
    DateTime? from,
    DateTime? to,
    int limit = 200,
  }) {
    final query = select(orders)
      ..where((o) => o.deletedAt.isNull());
    if (branchId != null) {
      query.where((o) => o.branchId.equals(branchId));
    }
    if (orderType != null) {
      query.where((o) => o.orderType.equals(orderType));
    }
    if (from != null) {
      query.where((o) => o.placedAt.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      query.where((o) => o.placedAt.isSmallerOrEqualValue(to));
    }
    query.orderBy([(o) => OrderingTerm.desc(o.placedAt)]);
    query.limit(limit);
    return query.watch();
  }

  /// Orders that belong on the pipeline board: real sales that are neither
  /// held, cancelled, nor finished.
  Stream<List<PosOrder>> watchPipelineOrders({String? branchId}) {
    final query = select(orders)
      ..where((o) =>
          o.deletedAt.isNull() &
          o.orderType.equals('sale') &
          o.cancelledAt.isNull() &
          o.completedAt.isNull() &
          o.stageId.isNotNull());
    if (branchId != null) {
      query.where((o) => o.branchId.equals(branchId));
    }
    query.orderBy([(o) => OrderingTerm.asc(o.placedAt)]);
    return query.watch();
  }

  /// Parked baskets. A held sale deliberately carries no stage, so it never
  /// appears on the pipeline board and never deducts stock.
  Stream<List<PosOrder>> watchHeldOrders({String? branchId}) {
    final query = select(orders)
      ..where((o) =>
          o.deletedAt.isNull() &
          o.orderType.equals('sale') &
          o.stageId.isNull() &
          o.cancelledAt.isNull() &
          o.completedAt.isNull());
    if (branchId != null) {
      query.where((o) => o.branchId.equals(branchId));
    }
    query.orderBy([(o) => OrderingTerm.desc(o.updatedAt)]);
    return query.watch();
  }

  Stream<List<PosOrder>> watchCustomerOrders(String customerId, {int limit = 50}) {
    return (select(orders)
          ..where((o) =>
              o.customerId.equals(customerId) &
              o.orderType.equals('sale') &
              o.deletedAt.isNull() &
              o.cancelledAt.isNull())
          ..orderBy([(o) => OrderingTerm.desc(o.placedAt)])
          ..limit(limit))
        .watch();
  }

  Future<PosOrder?> getOrder(String id) {
    return (select(orders)..where((o) => o.id.equals(id))).getSingleOrNull();
  }

  Future<List<PosOrder>> getOrders({
    String? branchId,
    String? orderType,
    String? customerId,
    DateTime? from,
    DateTime? to,
    int limit = 500,
  }) {
    final query = select(orders)..where((o) => o.deletedAt.isNull());
    if (branchId != null) query.where((o) => o.branchId.equals(branchId));
    if (orderType != null) query.where((o) => o.orderType.equals(orderType));
    if (customerId != null) {
      query.where((o) => o.customerId.equals(customerId));
    }
    if (from != null) {
      query.where((o) => o.placedAt.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      query.where((o) => o.placedAt.isSmallerOrEqualValue(to));
    }
    query.orderBy([(o) => OrderingTerm.desc(o.placedAt)]);
    query.limit(limit);
    return query.get();
  }

  Future<String> insertOrder(OrdersCompanion order) async {
    await into(orders).insert(order);
    return order.id.value;
  }

  Future<void> updateOrder(String id, OrdersCompanion changes) async {
    await (update(orders)..where((o) => o.id.equals(id))).write(changes);
  }

  Future<List<OrderItem>> getOrderItems(String orderId) {
    return (select(orderItems)
          ..where((i) => i.orderId.equals(orderId) & i.deletedAt.isNull())
          ..orderBy([(i) => OrderingTerm.asc(i.createdAt)]))
        .get();
  }

  Stream<List<OrderItem>> watchOrderItems(String orderId) {
    return (select(orderItems)
          ..where((i) => i.orderId.equals(orderId) & i.deletedAt.isNull())
          ..orderBy([(i) => OrderingTerm.asc(i.createdAt)]))
        .watch();
  }

  Future<List<OrderPayment>> getOrderPayments(String orderId) {
    return (select(orderPayments)
          ..where((p) => p.orderId.equals(orderId) & p.deletedAt.isNull())
          ..orderBy([(p) => OrderingTerm.asc(p.paidAt)]))
        .get();
  }

  Stream<List<OrderPayment>> watchOrderPayments(String orderId) {
    return (select(orderPayments)
          ..where((p) => p.orderId.equals(orderId) & p.deletedAt.isNull())
          ..orderBy([(p) => OrderingTerm.asc(p.paidAt)]))
        .watch();
  }

  Future<void> insertOrderItems(List<OrderItemsCompanion> rows) async {
    if (rows.isEmpty) return;
    await batch((batch) => batch.insertAll(orderItems, rows));
  }

  Future<void> insertOrderPayments(List<OrderPaymentsCompanion> rows) async {
    if (rows.isEmpty) return;
    await batch((batch) => batch.insertAll(orderPayments, rows));
  }

  Future<void> replaceOrderItems(
    String orderId,
    List<OrderItemsCompanion> rows,
  ) async {
    final now = DateTime.now().toUtc();
    await (update(orderItems)
          ..where((i) => i.orderId.equals(orderId) & i.deletedAt.isNull()))
        .write(OrderItemsCompanion(
      deletedAt: Value(now),
      updatedAt: Value(now),
    ));
    await insertOrderItems(rows);
  }

  /// Outstanding credit across a customer's unpaid sales. Used to enforce the
  /// customer's credit limit before a credit tender is accepted.
  Future<int> outstandingCredit(String customerId) async {
    final rows = await customSelect(
      'SELECT COALESCE(SUM(balance_due), 0) AS due FROM orders '
      'WHERE customer_id = ? AND order_type = ? AND cancelled_at IS NULL '
      'AND deleted_at IS NULL AND balance_due > 0',
      variables: [
        Variable<String>(customerId),
        const Variable<String>('sale'),
      ],
    ).get();
    return (rows.first.data['due'] as num?)?.round() ?? 0;
  }

  /// The most recent completed sale for a customer, used to prefill loyalty and
  /// to show a quick history on the POS customer card.
  Future<PosOrder?> lastSaleForCustomer(String customerId) {
    return (select(orders)
          ..where((o) =>
              o.customerId.equals(customerId) &
              o.orderType.equals('sale') &
              o.cancelledAt.isNull() &
              o.deletedAt.isNull())
          ..orderBy([(o) => OrderingTerm.desc(o.placedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  // ------------------------------------------------------------------ shifts

  Future<RegisterShift?> openShiftFor(String userId, String branchId) {
    return (select(registerShifts)
          ..where((s) =>
              s.userId.equals(userId) &
              s.branchId.equals(branchId) &
              s.status.equals('open') &
              s.deletedAt.isNull())
          ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<RegisterShift?> getShift(String id) {
    return (select(registerShifts)
          ..where((s) => s.id.equals(id) & s.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Stream<List<RegisterShift>> watchShifts({String? branchId, int limit = 100}) {
    final query = select(registerShifts)
      ..where((s) => s.deletedAt.isNull());
    if (branchId != null) {
      query.where((s) => s.branchId.equals(branchId));
    }
    query.orderBy([(s) => OrderingTerm.desc(s.openedAt)]);
    query.limit(limit);
    return query.watch();
  }

  Future<String> openShift({
    required String tenantId,
    required String branchId,
    required String registerName,
    required String userId,
    required int openingFloat,
    String? notes,
  }) async {
    if (openingFloat < 0) {
      throw ArgumentError('The opening float cannot be negative.');
    }
    final existing = await openShiftFor(userId, branchId);
    if (existing != null) {
      throw StateError('You already have an open shift on $registerName.');
    }
    final now = DateTime.now().toUtc();
    final id = _uuid.v7();
    await into(registerShifts).insert(
      RegisterShiftsCompanion.insert(
        id: id,
        tenantId: tenantId,
        branchId: branchId,
        registerName: Value(registerName.trim().isEmpty ? 'Main' : registerName.trim()),
        userId: userId,
        openingFloat: Value(openingFloat),
        status: const Value('open'),
        openedAt: now,
        notes: Value(notes?.trim().isEmpty ?? true ? null : notes!.trim()),
        createdAt: now,
        updatedAt: now,
      ),
    );
    return id;
  }

  Future<void> closeShift({
    required String id,
    required int closingCash,
    required int expectedCash,
    String? notes,
  }) async {
    if (closingCash < 0) {
      throw ArgumentError('The counted cash cannot be negative.');
    }
    final now = DateTime.now().toUtc();
    await (update(registerShifts)..where((s) => s.id.equals(id))).write(
      RegisterShiftsCompanion(
        closingCash: Value(closingCash),
        expectedCash: Value(expectedCash),
        variance: Value(closingCash - expectedCash),
        status: const Value('closed'),
        closedAt: Value(now),
        notes: Value(notes?.trim().isEmpty ?? true ? null : notes!.trim()),
        updatedAt: Value(now),
      ),
    );
  }

  /// Live cash position for the open shift. Completed cash tenders on sales add
  /// to the drawer; completed cash refunds on returns take cash out.
  Future<int> cashTaken(String shiftId) async {
    final rows = await customSelect(
      'SELECT COALESCE(SUM('
      'CASE WHEN o.order_type = ? THEN -p.amount ELSE p.amount END'
      '), 0) AS cash '
      'FROM order_payments p '
      'JOIN orders o ON o.id = p.order_id '
      'JOIN payment_methods pm ON pm.id = p.payment_method_id '
      'WHERE o.shift_id = ? AND p.status = ? AND p.deleted_at IS NULL '
      'AND o.deleted_at IS NULL AND pm.method_type = ?',
      variables: [
        const Variable<String>('return'),
        Variable<String>(shiftId),
        const Variable<String>('completed'),
        const Variable<String>('cash'),
      ],
    ).get();
    return (rows.first.data['cash'] as num?)?.round() ?? 0;
  }

  Future<ShiftTotals> shiftTotals(String shiftId) async {
    final sales = await customSelect(
      'SELECT COUNT(*) AS orders, '
      'COALESCE(SUM(total), 0) AS total, '
      'COALESCE(SUM(discount_total), 0) AS discounts, '
      'COALESCE(SUM(tax_total), 0) AS tax, '
      'COALESCE(SUM(amount_paid), 0) AS paid, '
      'COALESCE(SUM(balance_due), 0) AS due '
      'FROM orders WHERE shift_id = ? AND order_type = ? '
      'AND cancelled_at IS NULL AND deleted_at IS NULL',
      variables: [Variable<String>(shiftId), const Variable<String>('sale')],
    ).get();
    final returns = await customSelect(
      'SELECT COUNT(*) AS orders, COALESCE(SUM(total), 0) AS total '
      'FROM orders WHERE shift_id = ? AND order_type = ? '
      'AND cancelled_at IS NULL AND deleted_at IS NULL',
      variables: [
        Variable<String>(shiftId),
        const Variable<String>('return'),
      ],
    ).get();
    final tenders = await customSelect(
      'SELECT pm.method_type AS method_type, pm.name AS method_name, '
      'COALESCE(SUM(CASE WHEN o.order_type = ? THEN -p.amount ELSE p.amount END), 0)'
      ' AS amount FROM order_payments p '
      'JOIN orders o ON o.id = p.order_id '
      'JOIN payment_methods pm ON pm.id = p.payment_method_id '
      'WHERE o.shift_id = ? AND p.status = ? AND p.deleted_at IS NULL '
      'AND o.deleted_at IS NULL '
      'GROUP BY pm.method_type, pm.name ORDER BY pm.name',
      variables: [
        const Variable<String>('return'),
        Variable<String>(shiftId),
        const Variable<String>('completed'),
      ],
    ).get();

    final saleRow = sales.first.data;
    final returnRow = returns.first.data;
    return ShiftTotals(
      saleCount: (saleRow['orders'] as int?) ?? 0,
      saleTotal: (saleRow['total'] as num?)?.round() ?? 0,
      discountTotal: (saleRow['discounts'] as num?)?.round() ?? 0,
      taxTotal: (saleRow['tax'] as num?)?.round() ?? 0,
      amountPaid: (saleRow['paid'] as num?)?.round() ?? 0,
      balanceDue: (saleRow['due'] as num?)?.round() ?? 0,
      returnCount: (returnRow['orders'] as int?) ?? 0,
      returnTotal: (returnRow['total'] as num?)?.round() ?? 0,
      tenders: [
        for (final row in tenders)
          ShiftTender(
            methodType: row.data['method_type'] as String? ?? 'other',
            methodName: row.data['method_name'] as String? ?? 'Other',
            amount: (row.data['amount'] as num?)?.round() ?? 0,
          ),
      ],
    );
  }
}

class ShiftTender {
  const ShiftTender({
    required this.methodType,
    required this.methodName,
    required this.amount,
  });

  final String methodType;
  final String methodName;
  final int amount;
}

class ShiftTotals {
  const ShiftTotals({
    required this.saleCount,
    required this.saleTotal,
    required this.discountTotal,
    required this.taxTotal,
    required this.amountPaid,
    required this.balanceDue,
    required this.returnCount,
    required this.returnTotal,
    required this.tenders,
  });

  final int saleCount;
  final int saleTotal;
  final int discountTotal;
  final int taxTotal;
  final int amountPaid;
  final int balanceDue;
  final int returnCount;
  final int returnTotal;
  final List<ShiftTender> tenders;

  static const ShiftTotals empty = ShiftTotals(
    saleCount: 0,
    saleTotal: 0,
    discountTotal: 0,
    taxTotal: 0,
    amountPaid: 0,
    balanceDue: 0,
    returnCount: 0,
    returnTotal: 0,
    tenders: <ShiftTender>[],
  );
}
