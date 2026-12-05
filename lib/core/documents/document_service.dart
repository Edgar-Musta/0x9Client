import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:intl/intl.dart';

import '../../shared/format/money.dart';
import '../db/app_database.dart';
import '../text/humanize.dart';
import 'document_context.dart';

class DocumentIssue implements Exception {
  const DocumentIssue(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Turns orders and products into the resolved token map the renderers read.
///
/// The document layout itself always comes from `document_templates`, which the
/// tenant edits. If a tenant has not configured the template a caller asks for,
/// the service says so instead of silently printing a built-in layout.
class DocumentService {
  DocumentService(this._db);

  final AppDatabase _db;

  Future<DocumentContext> forOrder({
    required String orderId,
    required String kind,
    String? templateId,
    Map<String, String> extraTokens = const <String, String>{},
  }) async {
    final order = await _db.salesDao.getOrder(orderId);
    if (order == null) throw const DocumentIssue('That order no longer exists.');
    final template = await _template(
      tenantId: order.tenantId,
      kind: kind,
      templateId: templateId,
    );
    final tenant = await _db.tenancyDao.getTenant();
    final branch = await (_db.select(_db.branches)
          ..where((b) => b.id.equals(order.branchId)))
        .getSingleOrNull();
    final user = order.userId == null
        ? null
        : await _db.tenancyDao.getUser(order.userId!);
    final customer = order.customerId == null
        ? null
        : await _db.catalogDao.getCustomer(order.customerId!);
    final shift = order.shiftId == null
        ? null
        : await _db.salesDao.getShift(order.shiftId!);
    final stage = order.stageId == null
        ? null
        : await (_db.select(_db.workflowStages)
              ..where((s) => s.id.equals(order.stageId!)))
            .getSingleOrNull();
    final items = await _db.salesDao.getOrderItems(orderId);
    final paymentRows = await _db.salesDao.getOrderPayments(orderId);
    final methods = await (_db.select(_db.paymentMethods)
          ..where((m) => m.deletedAt.isNull()))
        .get();
    final methodNames = {
      for (final method in methods) method.id: method.name,
    };

    final localDate = order.placedAt.toLocal();
    final tokens = <String, String>{
      'tenant.name': tenant?.name ?? '',
      'tenant.address': tenant?.address ?? '',
      'tenant.tin': tenant?.tin ?? '',
      'tenant.phone': tenant?.phone ?? '',
      'tenant.email': tenant?.email ?? '',
      'branch.name': branch?.name ?? '',
      'branch.address': branch?.address ?? '',
      'branch.phone': branch?.phone ?? '',
      'document.title':
          extraTokens['document.title'] ?? template.name,
      'document.type': template.kind,
      'order.number': order.orderNumber,
      'order.date': DateFormat('d MMM yyyy').format(localDate),
      'order.time': DateFormat('HH:mm').format(localDate),
      'order.datetime':
          DateFormat('d MMM yyyy HH:mm').format(localDate),
      'order.type': humanizeToken(order.orderType),
      'order.stage': stage?.name ?? '',
      'order.notes': order.notes ?? '',
      'order.unit_space': order.unitSpace ?? '',
      'staff.name': user?.name ?? '',
      'customer.name': customer?.name ?? '',
      'customer.phone': customer?.phone ?? '',
      'customer.email': customer?.email ?? '',
      'customer.address': customer?.address ?? '',
      'customer.tax_id': customer?.taxId ?? '',
      'shift.name': shift?.registerName ?? '',
      'currency': order.currency,
      'totals.subtotal': formatUgx(order.subtotal),
      'totals.discount': formatUgx(order.discountTotal),
      'totals.tax': formatUgx(order.taxTotal),
      'totals.total': formatUgx(order.total),
      'totals.paid': formatUgx(order.amountPaid),
      'totals.balance': formatUgx(order.balanceDue),
      'totals.change': formatUgx(order.changeDue),
      'efris.qr_code': extraTokens['efris.qr_code'] ??
          [tenant?.tin ?? '', order.orderNumber]
              .where((part) => part.isNotEmpty)
              .join('|'),
      ...extraTokens,
    };

    final customData = _decode(order.customData);
    for (final entry in customData.entries) {
      if (entry.value is Map || entry.value is List) continue;
      final value = entry.value?.toString() ?? '';
      tokens['order.${entry.key}'] = value;
      tokens['custom.${entry.key}'] = value;
    }

    final payments = [
      for (final payment in paymentRows)
        DocumentPaymentLine(
          methodName: methodNames[payment.paymentMethodId] ??
              humanizeToken(payment.paymentMethodId),
          amount: payment.amount,
          status: payment.status,
          reference: payment.reference,
        ),
    ];
    tokens['payments.summary'] = payments
        .map((payment) =>
            '${payment.methodName} ${formatUgx(payment.amount)}')
        .join(', ');

    return DocumentContext(
      kind: template.kind,
      paperSize: template.paperSize,
      templateName: template.name,
      blocks: blocksOf(template.layout),
      tokens: tokens,
      items: [
        for (final item in items)
          DocumentItem(
            name: item.description,
            quantity: item.quantity,
            unitName: item.unitName,
            unitPrice: item.unitPrice,
            discount: item.discount,
            taxAmount: item.taxAmount,
            lineTotal: item.lineTotal,
          ),
      ],
      payments: payments,
      totals: DocumentTotals(
        subtotal: order.subtotal,
        discount: order.discountTotal,
        tax: order.taxTotal,
        total: order.total,
        paid: order.amountPaid,
        balance: order.balanceDue,
        change: order.changeDue,
      ),
      currency: order.currency,
      barcodeValue: order.orderNumber,
      qrValue: tokens['efris.qr_code'] ?? order.orderNumber,
    );
  }

  Future<DocumentContext> forProductLabel({
    required Product product,
    required String tenantId,
    required String branchId,
    String? templateId,
    String? tierId,
    String? serialNumber,
    int? priceOverride,
  }) async {
    final template = await _template(
      tenantId: tenantId,
      kind: 'barcode_label',
      templateId: templateId,
    );
    final tenant = await _db.tenancyDao.getTenant();
    final branch = await (_db.select(_db.branches)
          ..where((b) => b.id.equals(branchId)))
        .getSingleOrNull();
    var price = priceOverride;
    if (price == null) {
      final prices = await _db.catalogDao.getPrices(product.id);
      ProductPrice? tierPrice;
      if (tierId != null) {
        for (final row in prices) {
          if (row.priceTierId == tierId) {
            tierPrice = row;
            break;
          }
        }
      }
      price = tierPrice?.price ?? product.defaultPrice;
    }
    final resolvedPrice = price;
    final barcode = (product.barcode == null || product.barcode!.trim().isEmpty)
        ? product.sku
        : product.barcode!;
    final tokens = <String, String>{
      'tenant.name': tenant?.name ?? '',
      'tenant.address': tenant?.address ?? '',
      'branch.name': branch?.name ?? '',
      'document.title': template.name,
      'product.name': product.name,
      'product.sku': product.sku,
      'product.barcode': barcode,
      'product.price': formatUgx(resolvedPrice),
      'product.unit': product.baseUnit,
      'product.serial': serialNumber ?? '',
      'currency': tenant?.currency ?? 'UGX',
    };
    return DocumentContext(
      kind: template.kind,
      paperSize: template.paperSize,
      templateName: template.name,
      blocks: blocksOf(template.layout),
      tokens: tokens,
      items: const <DocumentItem>[],
      payments: const <DocumentPaymentLine>[],
      totals: DocumentTotals.zero,
      currency: tenant?.currency ?? 'UGX',
      barcodeValue: barcode,
      qrValue: barcode,
    );
  }

  Future<DocumentTemplate> _template({
    required String tenantId,
    required String kind,
    String? templateId,
  }) async {
    if (templateId != null) {
      final byId = await _db.metaDao.getTemplate(templateId);
      if (byId == null) {
        throw const DocumentIssue('That document template no longer exists.');
      }
      return byId;
    }
    final preferred = await (_db.select(_db.documentTemplates)
          ..where((t) =>
              t.tenantId.equals(tenantId) &
              t.kind.equals(kind) &
              t.isDefault.equals(true) &
              t.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (preferred != null) return preferred;
    final fallback = await (_db.select(_db.documentTemplates)
          ..where((t) =>
              t.tenantId.equals(tenantId) &
              t.kind.equals(kind) &
              t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)])
          ..limit(1))
        .getSingleOrNull();
    if (fallback != null) return fallback;
    throw DocumentIssue(
      'No "${humanizeToken(kind)}" template is set up yet. '
      'Open Settings → Documents to add one.',
    );
  }

  static Map<String, dynamic> _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } on FormatException {
      // Treated as empty.
    }
    return <String, dynamic>{};
  }
}
