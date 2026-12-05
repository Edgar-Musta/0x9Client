import 'dart:convert';

import 'package:drift/drift.dart';

import '../../shared/format/money.dart';
import '../db/app_database.dart';
import '../security/local_credentials.dart';
import 'checkout_service.dart';
import 'stock_service.dart';

class PipelineMoveResult {
  const PipelineMoveResult({
    required this.orderId,
    required this.stageKey,
    this.printTicket = false,
    this.notifyKitchen = false,
    this.completed = false,
    this.cancelled = false,
  });

  final String orderId;
  final String stageKey;
  final bool printTicket;
  final bool notifyKitchen;
  final bool completed;
  final bool cancelled;
}

/// Moves orders between the tenant-defined workflow stages and applies the
/// per-stage triggers configured by the Meta-Engine.
///
/// None of the trigger names below are business vocabulary: they are generic
/// capabilities the blueprint attaches to a stage, so a restaurant's "Ready"
/// and a repair shop's "Repaired" behave identically.
class PipelineService {
  PipelineService(this._db)
      : _stock = StockService(_db),
        _checkout = CheckoutService(_db);

  final AppDatabase _db;
  final StockService _stock;
  final CheckoutService _checkout;

  Future<PipelineMoveResult> move({
    required String orderId,
    required WorkflowStage target,
    required AppUser user,
    required String tenantId,
    required bool allowNegativeStock,
    String? managerPin,
  }) {
    return _db.transaction(() async {
      final order = await _db.salesDao.getOrder(orderId);
      if (order == null || order.deletedAt != null) {
        throw const CheckoutIssue('That order no longer exists.');
      }
      if (order.orderType != 'sale') {
        throw const CheckoutIssue('Only a sale can move through the workflow.');
      }
      if (order.cancelledAt != null) {
        throw const CheckoutIssue('That order was already cancelled.');
      }
      final triggers = _triggers(target);
      if (triggers['require_manager_pin'] == true) {
        final pin = managerPin?.trim() ?? '';
        if (pin.isEmpty) {
          throw const CheckoutIssue('A manager PIN is required for this step.');
        }
        if (!await verifyManagerPin(pin)) {
          throw const CheckoutIssue('The manager PIN is incorrect.');
        }
      }

      if (order.completedAt != null && !target.isTerminalPaid) {
        throw const CheckoutIssue('That order is already closed.');
      }

      final data = _decode(order.customData);
      final payments = await _db.salesDao.getOrderPayments(orderId);
      final covered = payments.fold<int>(0, (sum, p) => sum + p.amount);

      if (target.isTerminalPaid) {
        if (covered < order.total) {
          throw CheckoutIssue(
            'Collect ${formatUgx(order.total - covered)} before closing this '
            'order.',
          );
        }
        await _db.salesDao.updateOrder(
          orderId,
          OrdersCompanion(
            stageId: Value(target.id),
            stageKey: Value(target.stageKey),
            completedAt: Value(DateTime.now().toUtc()),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
        return PipelineMoveResult(
          orderId: orderId,
          stageKey: target.stageKey,
          completed: true,
        );
      }

      if (triggers['is_terminal'] == true) {
        final completedPayments =
            payments.where((payment) => payment.status == 'completed').toList();
        if (completedPayments.isNotEmpty) {
          throw const CheckoutIssue(
            'This order has payments. Refund it from Sales instead of '
            'cancelling it.',
          );
        }
        final now = DateTime.now().toUtc();
        if (data['stock_deducted'] == true) {
          await _restoreOrderStock(order, user.id);
        }
        await _restoreOrderSerials(orderId);
        if (payments.isNotEmpty) {
          await (_db.update(_db.orderPayments)
                ..where((p) => p.orderId.equals(orderId)))
              .write(OrderPaymentsCompanion(
            status: const Value('reversed'),
            updatedAt: Value(now),
          ));
        }
        data['cancelled_by'] = user.name;
        data['cancelled_at'] = now.toIso8601String();
        await _db.salesDao.updateOrder(
          orderId,
          OrdersCompanion(
            stageId: Value(target.id),
            stageKey: Value(target.stageKey),
            cancelledAt: Value(now),
            balanceDue: const Value(0),
            customData: Value(jsonEncode(data)),
            updatedAt: Value(now),
          ),
        );
        return PipelineMoveResult(
          orderId: orderId,
          stageKey: target.stageKey,
          cancelled: true,
        );
      }

      if (triggers['deduct_stock_on_enter'] == true) {
        await _checkout.deductStockForOrder(
          orderId: orderId,
          tenantId: tenantId,
          branchId: order.branchId,
          userId: user.id,
          allowNegativeStock: allowNegativeStock,
        );
        data['stock_deducted'] = true;
      }
      if (triggers['notify_kitchen'] == true) {
        data['kitchen_notified'] = true;
        data['kitchen_notified_at'] = DateTime.now().toUtc().toIso8601String();
      }
      data['last_stage_by'] = user.name;

      await _db.salesDao.updateOrder(
        orderId,
        OrdersCompanion(
          stageId: Value(target.id),
          stageKey: Value(target.stageKey),
          customData: Value(jsonEncode(data)),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      return PipelineMoveResult(
        orderId: orderId,
        stageKey: target.stageKey,
        printTicket: triggers['print_ticket_on_enter'] == true,
        notifyKitchen: triggers['notify_kitchen'] == true,
      );
    });
  }

  /// Verifies a PIN against every active owner/manager credential.
  Future<bool> verifyManagerPin(String pin) async {
    final managers = await (_db.select(_db.users)
          ..where((u) =>
              u.deletedAt.isNull() &
              u.isActive.equals(true) &
              u.role.isIn(const ['owner', 'manager']) &
              u.pinHash.isNotNull()))
        .get();
    for (final manager in managers) {
      final hash = manager.pinHash;
      if (hash == null || hash.isEmpty) continue;
      if (await LocalCredentials.verifySecret(pin, hash)) return true;
    }
    return false;
  }

  Future<void> _restoreOrderStock(PosOrder order, String userId) async {
    final items = await _db.salesDao.getOrderItems(order.id);
    for (final item in items) {
      final product = await (_db.select(_db.products)
            ..where((p) => p.id.equals(item.productId)))
          .getSingleOrNull();
      if (product == null) continue;
      final data = _decode(item.customData);
      final conversion = _double(data['unit_conversion'], 1);
      await _stock.restoreForReturn(
        tenantId: order.tenantId,
        branchId: order.branchId,
        product: product,
        baseQuantity: item.quantity * (conversion <= 0 ? 1 : conversion),
        variantId: item.variantId,
        batchId: item.batchId,
        referenceId: order.id,
        referenceType: 'order',
        userId: userId,
        note: 'Order ${order.orderNumber} cancelled',
      );
    }
  }

  Future<void> _restoreOrderSerials(String orderId) async {
    final items = await _db.salesDao.getOrderItems(orderId);
    final ids = <String>[];
    for (final item in items) {
      final data = _decode(item.customData);
      final raw = data['serial_ids'];
      if (raw is List) {
        ids.addAll(raw.whereType<String>());
      }
    }
    await _stock.restoreSerials(ids);
  }

  static Map<String, bool> _triggers(WorkflowStage stage) {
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
      // Fall through to an empty configuration.
    }
    return <String, dynamic>{};
  }

  static double _double(Object? value, double fallback) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }
}
